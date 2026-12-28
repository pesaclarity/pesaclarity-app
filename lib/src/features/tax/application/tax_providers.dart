import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/clock.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/tax_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/books/book_account.dart';
import '../../../domain/books/books.dart';
import '../../../domain/books/business_report.dart' show bookAccountName;
import '../../../domain/consulting/billing/fx_choice.dart' show convertMinor;
import '../../../domain/documents/invoice.dart' show Withholding;
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/tax/kenyan_rules.dart';
import '../../../domain/tax/tax_estimate.dart';
import '../../../domain/tax/tax_pack.dart';
import '../../../domain/tax/withheld.dart';
import '../../../domain/time/calendar.dart';
import '../../books/application/books_providers.dart';
import '../../invoices/application/invoice_providers.dart';
import '../../payees/application/payee_providers.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../../spaces/application/spaces_providers.dart';

/// Where the tax pack sits in the app.
const taxPackAsset = 'assets/tax/tax_pack.json';

/// The tax pack shipped with this app version.
final taxPackProvider = FutureProvider<TaxPack>((ref) async {
  // Read fresh each time: the pack is small, and a cached load would be
  // shared across separate app containers.
  final text = await rootBundle.loadString(taxPackAsset, cache: false);
  return TaxPack.fromJson((jsonDecode(text) as Map).cast<String, Object?>());
});

/// How the open business files, and whether it is VAT registered.
class TaxSettingsController extends AsyncNotifier<TaxSettings> {
  static const settingsKey = 'tax.settings';

  @override
  Future<TaxSettings> build() async {
    final repo = ref.watch(appSettingsRepositoryProvider);
    final stored = TaxSettings.fromJson(await repo.readJson(settingsKey));
    // Read as the D-1 upgrade keeps it; [upgradeOnce], a job, writes it
    // (DB-17).
    return _upgraded(
          stored,
          ref.watch(activeSpaceProvider).kind,
          CalendarDate.local(ref.read(clockProvider)()),
        ) ??
        stored;
  }

  /// D-1 upgrade: a business space from before D-1 kept tax on, so it is
  /// on from [today]. Null when there is nothing to upgrade.
  static TaxSettings? _upgraded(
    TaxSettings stored,
    SpaceKind kind,
    CalendarDate today,
  ) => !stored.decided && kind == SpaceKind.business
      ? stored.copyWith(
          optedIn: true,
          optedInOn: () => stored.optedInOn ?? today.toString(),
          decided: true,
        )
      : null;

  /// Writes the D-1 upgrade once. Idempotent: the choice is then kept.
  /// A job (`LedgerJobs`), run when the app opens a space.
  static Future<void> upgradeOnce(
    AppSettingsRepository repo,
    SpaceKind kind,
    CalendarDate today,
  ) async {
    final stored = TaxSettings.fromJson(await repo.readJson(settingsKey));
    final kept = _upgraded(stored, kind, today);
    if (kept != null) await repo.writeJson(settingsKey, kept.toJson());
  }

  /// Marks a new space's Tax computation as chosen: off (D-1).
  static Future<void> startOff(AppSettingsRepository repo) async {
    final stored = TaxSettings.fromJson(await repo.readJson(settingsKey));
    if (stored.decided) return;
    await repo.writeJson(settingsKey, stored.copyWith(decided: true).toJson());
  }

  Future<void> save(TaxSettings next) async {
    // Let a first load (and its D-1 upgrade write) finish, so it cannot
    // land after this save and undo it.
    try {
      await future;
    } on Object {
      // A failed load does not stop the save.
    }
    await ref
        .read(appSettingsRepositoryProvider)
        .writeJson(settingsKey, next.toJson());
    state = AsyncData(next);
  }
}

final taxSettingsProvider =
    AsyncNotifierProvider<TaxSettingsController, TaxSettings>(
      TaxSettingsController.new,
    );

/// Whether tax shows in the active space at all ([taxApplies]): false
/// while the settings load, so nobody is nagged by mistake.
final taxAppliesProvider = Provider<bool>((ref) {
  final settings = ref.watch(taxSettingsProvider).value;
  return settings != null &&
      taxApplies(ref.watch(activeSpaceProvider).kind, settings);
});

/// Clients expected to keep back withholding tax, by name in lower case:
/// those whose remembered withholding is not none, read from the one
/// source of truth ([clientWithholdingProvider], D-5).
class WithholdingClientsController extends AsyncNotifier<Set<String>> {
  /// The older key, now folded into the invoices' map.
  static const settingsKey = ClientWithholdingController.legacyKey;

  @override
  Future<Set<String>> build() async => {
    for (final MapEntry(:key, :value) in (await ref.watch(
      clientWithholdingProvider.future,
    )).entries)
      if (value != Withholding.none) key,
  };

  Future<void> expect(String client, {required bool withholds}) async {
    final key = client.trim().toLowerCase();
    final known = (await ref.read(clientWithholdingProvider.future))[key];
    // Keeping "on top" when it still withholds; none when it does not.
    final next = withholds
        ? (known == null || known == Withholding.none
              ? Withholding.deducts
              : known)
        : Withholding.none;
    await ref.read(clientWithholdingProvider.notifier).remember(key, next);
    final current = {...?state.value};
    withholds ? current.add(key) : current.remove(key);
    state = AsyncData(current);
  }
}

final withholdingClientsProvider =
    AsyncNotifierProvider<WithholdingClientsController, Set<String>>(
      WithholdingClientsController.new,
    );

/// Money in, costs and tax paid in `[from, to)` from [books]. Tax paid is
/// kept apart from costs, and what clients withheld apart from KRA
/// payments.
TaxFigures taxFigures(
  Books books, {
  required DateTime from,
  required DateTime to,
  required String currency,
  Map<int, String> categoryNames = const {},
  Map<int, int> kesRates = const {},
  List<JournalEntry> ownCurrency = const [],
}) {
  // Income with a statutory rate counts at that rate from its own currency
  // ([ownCurrency]): the books hold it in the base at the day's rate, which
  // would bypass it (Phase 1, FX-5). Its other lines, a fee say, count as
  // the books hold them.
  final ownOf = <int, List<JournalEntry>>{};
  for (final e in ownCurrency) {
    if (e.source == JournalSource.transaction &&
        e.currency != currency &&
        kesRates.containsKey(e.sourceId)) {
      (ownOf[e.sourceId] ??= []).add(e);
    }
  }
  final atStatutory = <int>{};
  var income = 0;
  final needsRate = <String, int>{};
  var costs = 0;
  var paid = 0;
  final byCost = <BookAccount, int>{};
  for (final e in books.entries) {
    if (e.at.isBefore(from) || !e.at.isBefore(to)) continue;
    if (e.currency != currency) {
      // Income in another currency counts at its statutory rate (schema
      // 84), converted exactly; without one it needs a rate.
      final rate = e.source == JournalSource.transaction
          ? kesRates[e.sourceId]
          : null;
      for (final l in e.lines) {
        if (l.account.accountClass != BookAccountClass.income) continue;
        if (rate != null) {
          income -= convertMinor(l.amountMinor, e.currency, currency, rate);
        } else {
          needsRate[e.currency] = (needsRate[e.currency] ?? 0) - l.amountMinor;
        }
      }
      continue;
    }
    final statutory = e.source == JournalSource.transaction
        ? ownOf[e.sourceId]
        : null;
    if (statutory != null) atStatutory.add(e.sourceId);
    for (final l in e.lines) {
      switch (l.account.accountClass) {
        case BookAccountClass.income when statutory != null:
          break;
        case BookAccountClass.income:
          income -= l.amountMinor;
        // What clients withheld is apart ([withheldIn]), never paid.
        case BookAccountClass.expense when l.account == BookAccount.tax:
          if (e.source != JournalSource.withheld) paid += l.amountMinor;
        case BookAccountClass.expense:
          costs += l.amountMinor;
          byCost[l.account] = (byCost[l.account] ?? 0) + l.amountMinor;
        case _:
          break;
      }
    }
  }
  for (final id in atStatutory) {
    for (final e in ownOf[id]!) {
      if (e.at.isBefore(from) || !e.at.isBefore(to)) continue;
      for (final l in e.lines) {
        if (l.account.accountClass != BookAccountClass.income) continue;
        income -= convertMinor(
          l.amountMinor,
          e.currency,
          currency,
          kesRates[id]!,
        );
      }
    }
  }
  final largest = byCost.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return TaxFigures(
    incomeMinor: income,
    costsMinor: costs,
    paidToKraMinor: paid,
    withheldMinor: withheldIn(
      books.entries,
      from: from,
      to: to,
      currency: currency,
    ),
    costNames: [
      for (final c in largest.take(3)) bookAccountName(c.key, categoryNames),
    ],
    needsRateMinor: {
      for (final MapEntry(:key, :value) in needsRate.entries)
        if (value != 0) key: value,
    },
  );
}

/// Everything the Tax screen shows.
class TaxView {
  const TaxView({
    required this.pack,
    required this.settings,
    required this.kind,
    required this.today,
    required this.yearSalesMinor,
    required this.lastMonth,
    required this.thisMonth,
    required this.income,
    required this.withheld,
    this.services = false,
    this.months = const [],
    this.costsCount = 0,
    this.etimsCount = 0,
  });

  final TaxPack pack;

  /// Paid for services, so fees rather than sales.
  final bool services;

  /// The last months, oldest first: estimated against paid.
  final List<MonthTax> months;

  /// Business costs this year, and how many have an eTIMS invoice.
  final int costsCount;
  final int etimsCount;

  /// What the set-aside share of money in this year comes to; null when
  /// it is off.
  int? get setAsideMinor => switch (settings.setAside) {
    null => null,
    final rate => applyRate(income.figures.incomeMinor, rate),
  };

  /// The share to suggest for setting aside.
  BasisPoints get suggestedShare => suggestedSetAside(
    kind: kind,
    pack: pack,
    taxMinor: income.taxMinor,
    incomeMinor: income.figures.incomeMinor,
  );
  final TaxSettings settings;
  final TaxKind kind;
  final CalendarDate today;

  /// Sales over the last 12 months.
  final int yearSalesMinor;

  /// Turnover Tax for last month and this month so far.
  final TurnoverMonth lastMonth;
  final TurnoverMonth thisMonth;

  /// Income tax for the year so far.
  final IncomeTaxEstimate income;

  /// Everything clients withheld this year.
  final List<Withheld> withheld;

  /// Clients whose certificates are still to collect, in order.
  List<String> get certificatesToCollect => [
    ...{
      for (final w in withheld)
        if (w.certificate == null) w.person,
    },
  ];

  /// What may still be owed: the whole estimate's left to pay.
  int get owedMinor => switch (kind) {
    TaxKind.belowTurnover => 0,
    TaxKind.turnover => lastMonth.leftMinor + thisMonth.leftMinor,
    TaxKind.incomeTax => income.leftMinor,
  };
}

final taxViewProvider = FutureProvider<TaxView>((ref) async {
  final pack = await ref.watch(taxPackProvider.future);
  final settings = await ref.watch(taxSettingsProvider.future);
  final books = await ref.watch(booksProvider.future);
  final categories = await ref.watch(categoriesProvider.future);
  final names = {for (final c in categories) c.id: c.name};
  final setup = await ref.watch(businessSetupProvider.future);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final currency = BaseCurrency.code;
  final tomorrow = today.addDays(1).startInstant;
  final kesRates = await ref.watch(taxRepositoryProvider).taxKesRates();
  final ownCurrency = await ref
      .watch(journalRepositoryProvider)
      .ownCurrencyEntriesOf(JournalSource.transaction, kesRates.keys.toSet());

  TaxFigures figures(CalendarDate from, CalendarDate to) => taxFigures(
    books,
    from: from.startInstant,
    to: to.startInstant,
    currency: currency,
    categoryNames: names,
    kesRates: kesRates,
    ownCurrency: ownCurrency,
  );

  final year = figures(today.addDays(-365), today.addDays(1));
  final kind = taxKindFor(
    pack: pack,
    yearSalesMinor: year.incomeMinor,
    services: setup.sells == BusinessSells.services,
  );
  final month = today.yearMonth;
  final last = month.previous;
  final paidThisMonth = taxFigures(
    books,
    from: month.firstDay.startInstant,
    to: tomorrow,
    currency: currency,
  ).paidToKraMinor;
  // In the figures' currency, as [taxFigures] counts them.
  final withheld = [
    for (final w in await ref.watch(taxRepositoryProvider).withheld())
      if (w.at.year == today.year && w.currency == currency) w,
  ];
  // Month by month: Turnover Tax on each month's sales against what was
  // paid in the month after; income tax as it builds up through the year
  // against what was paid or withheld that month.
  final months = <MonthTax>[];
  for (var i = 5; i >= 0; i--) {
    final m = month.addMonths(-i);
    final f = figures(m.firstDay, m.next.firstDay);
    if (kind == TaxKind.turnover) {
      final paidAfter = i == 0
          ? null
          : figures(m.next.firstDay, m.next.next.firstDay).paidToKraMinor;
      months.add(
        MonthTax(
          month: m,
          estimatedMinor: applyRate(f.incomeMinor, pack.turnoverRate),
          paidMinor: paidAfter,
        ),
      );
    } else if (kind == TaxKind.incomeTax && m.year == today.year) {
      final start = CalendarDate(today.year, 1, 1);
      final through = pack.incomeTax(
        figures(start, m.next.firstDay).profitMinor,
        company: settings.company,
      );
      final before = m.month == 1
          ? 0
          : pack.incomeTax(
              figures(start, m.firstDay).profitMinor,
              company: settings.company,
            );
      months.add(
        MonthTax(
          month: m,
          estimatedMinor: through - before,
          paidMinor: f.paidToKraMinor + f.withheldMinor,
        ),
      );
    }
  }
  // Costs this year, and those with an eTIMS invoice.
  final etims = await ref.watch(taxRepositoryProvider).etimsCosts();
  final yearStart = CalendarDate(today.year, 1, 1).startInstant;
  final costIds = <int>{
    for (final e in books.entries)
      if (e.source == JournalSource.transaction &&
          !e.at.isBefore(yearStart) &&
          e.lines.any(
            (l) =>
                l.account.accountClass == BookAccountClass.expense &&
                l.account != BookAccount.tax &&
                l.account != BookAccount.fees &&
                l.amountMinor > 0,
          ))
        e.sourceId,
  };

  return TaxView(
    months: months,
    costsCount: costIds.length,
    etimsCount: costIds.where(etims.contains).length,
    pack: pack,
    settings: settings,
    kind: kind,
    today: today,
    yearSalesMinor: year.incomeMinor,
    lastMonth: turnoverMonth(
      pack,
      month: last,
      salesMinor: figures(last.firstDay, month.firstDay).incomeMinor,
      paidMinor: paidThisMonth,
    ),
    thisMonth: turnoverMonth(
      pack,
      month: month,
      salesMinor: figures(month.firstDay, today.addDays(1)).incomeMinor,
      paidMinor: 0,
    ),
    income: incomeTaxEstimate(
      pack,
      figures: figures(CalendarDate(today.year, 1, 1), today.addDays(1)),
      settings: settings,
      today: today,
    ),
    withheld: withheld,
    services: setup.sells == BusinessSells.services,
  );
});

/// Saves the certificate number for withheld record [id].
Future<void> saveCertificate(WidgetRef ref, int id, String? number) =>
    ref.read(taxRepositoryProvider).setCertificate(id, number);

/// The statutory rules in force today, each marked "verify with KRA"
/// (doc 15 §D).
final taxRulesProvider = FutureProvider<List<StatutoryRule>>((ref) async {
  final pack = await ref.watch(taxPackProvider.future);
  return kenyanRules(pack, CalendarDate.local(ref.watch(clockProvider)()));
});

/// Tax withheld on consulting invoices: KES, and other currencies that
/// still need a rate (never converted by guess).
final consultingWhtProvider =
    FutureProvider<({int kesMinor, Map<String, int> needsRate})>((ref) async {
      ref.watch(ledgerChangesProvider);
      final rows = await ref
          .watch(consultingBillingRepositoryProvider)
          .withholdings();
      return whtCreditsInKes([
        for (final r in rows)
          (amountMinor: r.amountMinor, currency: r.currency),
      ]);
    });
