// End-to-end acceptance of the owner's October invoice (release gate §4):
// 176 hours over 22 billable days on three projects at EUR 60 a day,
// USD 263.35 of supplier costs reimbursed as EUR 249.39 at a rate the
// consultant typed, EUR 1,569.39 in all, KES 231,233.92 at the
// consultant's EUR/KES 147.34. Checked on real repositories: persistence
// after reopening the file, the exported package PDF, Books postings,
// a EUR and a KES settlement, the financial reports, and the consultant's
// rate winning over an online one. Every name is invented.
//
// With `--dart-define=WRITE_ACCEPTANCE=true` the sample package (PDF,
// JSON summary, reconciliation report) is written to
// docs/audit/acceptance/ (tool/acceptance_package.sh).
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/documents/document_settings.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_sender.dart';

/// The October figures as the owner gave them, in minor units.
abstract final class October {
  static const hours = 176;
  static const days = 22;
  static const dayRateEur = 6000;
  static const feesEur = 132000;
  static const suppliersUsd = 26335;
  static const reimbursedEur = 24939;
  static const totalEur = 156939;
  static const eurKes = '147.34';
  static const totalKes = 23123392;

  /// The USD→EUR basis the consultant typed for the reimbursement: the
  /// rate that turns USD 263.35 into exactly EUR 249.39.
  static const usdEur = '0.947';

  static const client = 'Northwind Sample GmbH';
  static const consultant = 'Sample Consulting Ltd';
  static const projects = [
    ('Data platform audit', 10),
    ('Reporting refresh', 8),
    ('Advisory', 4),
  ];
  static const suppliers = [
    ('Lakeside Cloud Ltd', 6, 11600),
    ('Meridian Docs Inc', 20, 14735),
  ];

  static final issueDay = CalendarDate(2026, 10, 31);

  /// October 2026's 22 weekdays.
  static List<CalendarDate> weekdays() => [
    for (var d = 1; d <= 31; d++)
      if (CalendarDate(2026, 10, d).weekday <= DateTime.friday)
        CalendarDate(2026, 10, d),
  ];
}

/// [usd] at the consultant's typed USD→EUR basis, in EUR cents.
int eurFromUsd(int usd) {
  final rate = RateChoice.entered(
    from: 'USD',
    to: 'EUR',
    text: October.usdEur,
    effectiveFrom: October.issueDay,
  );
  return convertMinor(usd, 'USD', 'EUR', rate.rateMicros);
}

/// What one seeded October holds.
typedef OctoberIds = ({
  int client,
  List<int> projects,
  List<int> expenses,
  int invoice,
});

/// Seeds October on [db] through the repository and issues it at the
/// consultant's rate. [online] is an online suggestion, offered only.
Future<OctoberIds> seedOctober(
  AppDatabase db,
  DateTime at, {
  bool issue = true,
}) async {
  final repo = ConsultingBillingRepository(db);
  final client = await repo.addClient(
    name: October.client,
    defaultCurrency: 'EUR',
    at: at,
  );
  await repo.addDayRate(
    clientId: client,
    amountMinor: October.dayRateEur,
    currency: 'EUR',
    effectiveFrom: CalendarDate(2026, 1, 1),
    at: at,
  );
  final projects = <int>[];
  for (final (name, _) in October.projects) {
    projects.add(
      await db
          .into(db.engagements)
          .insert(
            EngagementsCompanion.insert(
              client: October.client,
              name: name,
              currency: 'EUR',
              quoteMinor: 500000,
              createdAt: at,
              clientId: Value(client),
            ),
          ),
    );
  }
  final days = October.weekdays();
  var d = 0;
  for (final (i, (name, count)) in October.projects.indexed) {
    for (var k = 0; k < count; k++, d++) {
      await repo.logTime(
        clientId: client,
        date: days[d],
        minutes: 480,
        task: name,
        engagementId: projects[i],
        at: at,
      );
    }
  }
  final expenses = <int>[];
  for (final (supplier, day, usd) in October.suppliers) {
    final id = await repo.addExpense(
      clientId: client,
      supplier: supplier,
      spentOn: CalendarDate(2026, 10, day),
      amountMinor: usd,
      currency: 'USD',
      note: 'Reimbursed at USD/EUR ${October.usdEur} (typed)',
      at: at,
    );
    await repo.approveExpense(
      id,
      amountMinor: eurFromUsd(usd),
      currency: 'EUR',
    );
    await repo.setExpenseBasis(id, 'on_behalf');
    expenses.add(id);
  }
  final invoice = await repo.draftForPeriod(
    clientId: client,
    from: CalendarDate(2026, 10, 1),
    to: October.issueDay,
    requestId: 'october-2026',
    at: at,
    reference: 'KES',
  );
  if (issue) {
    await repo.confirmRates(
      invoice,
      fees: RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: October.eurKes,
        effectiveFrom: October.issueDay,
      ),
      at: at,
    );
    await repo.issue(invoice, on: October.issueDay);
  }
  return (
    client: client,
    projects: projects,
    expenses: expenses,
    invoice: invoice,
  );
}

/// The text drawn in [pdf]: every literal string of its (inflated)
/// content streams, in order.
String pdfText(List<int> pdf) {
  final raw = latin1.decode(pdf);
  final out = StringBuffer();
  final stream = RegExp(r'stream\r?\n');
  var at = 0;
  while (true) {
    final m = stream.firstMatch(raw.substring(at));
    if (m == null) break;
    final start = at + m.end;
    final end = raw.indexOf('endstream', start);
    if (end < 0) break;
    final bytes = pdf.sublist(start, end);
    String body;
    try {
      body = latin1.decode(zlib.decode(bytes));
    } on Object {
      body = latin1.decode(bytes);
    }
    for (final s in RegExp(r'\(((?:\\.|[^\\)])*)\)').allMatches(body)) {
      out
        ..write(
          s.group(1)!.replaceAllMapped(RegExp(r'\\(.)'), (x) => x.group(1)!),
        )
        ..write(' ');
    }
    out.writeln();
    at = end + 9;
  }
  return out.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  const write = bool.fromEnvironment('WRITE_ACCEPTANCE');

  final at = DateTime.utc(2026, 11, 2, 9);
  const fees = BookAccount.fixed(BookAccountKind.professionalFees);
  const recoverable = BookAccount.fixed(BookAccountKind.recoverableFromClients);
  const recovered = BookAccount.fixed(BookAccountKind.reimbursementsRecovered);
  const gain = BookAccount.fixed(BookAccountKind.realisedFxGain);
  const loss = BookAccount.fixed(BookAccountKind.realisedFxLoss);
  const toMatch = BookAccount.fixed(BookAccountKind.paymentsToMatch);

  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;

  Future<void> open([AppDatabase? on]) async {
    db = on ?? AppDatabase(NativeDatabase.memory());
    await db.becomeSpace(SpaceKind.business);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2));
  }

  Future<int> bank(String name, String currency) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: AccountType.bank,
          currency: Value(currency),
          openingDate: DateTime.utc(2026, 10),
        ),
      );

  Future<int> moneyIn(int account, int minor, String currency, int day) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 11, day, 8),
          amountMinor: minor,
          currency: Value(currency),
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
        ),
      );

  /// Stored balance of [a] in [currency], debit positive.
  Future<int> raw(BookAccount a, String currency) async {
    var sum = 0;
    for (final p in await db.select(db.postings).get()) {
      if (p.account == a.key && p.currency == currency) sum += p.amountMinor;
    }
    return sum;
  }

  Future<Map<String, int>> ledger() async {
    final out = <String, int>{};
    for (final p in await db.select(db.postings).get()) {
      final k = '${p.account} ${p.currency}';
      out[k] = (out[k] ?? 0) + p.amountMinor;
    }
    out.removeWhere((_, v) => v == 0);
    return out;
  }

  setUp(open);
  tearDown(() => db.close());

  test('the stated figures add up', () {
    expect(October.weekdays(), hasLength(October.days));
    expect(October.projects.fold(0, (s, p) => s + p.$2) * 8, October.hours);
    expect(October.days * October.dayRateEur, October.feesEur);
    expect(October.suppliers.fold(0, (s, x) => s + x.$3), October.suppliersUsd);
    expect(eurFromUsd(October.suppliersUsd), October.reimbursedEur);
    expect(
      October.suppliers.fold(0, (s, x) => s + eurFromUsd(x.$3)),
      October.reimbursedEur,
      reason: 'per supplier, rounded each: 109.85 + 139.54',
    );
    expect(October.feesEur + October.reimbursedEur, October.totalEur);
  });

  test(
    'issued: lines, three projects, KES reference, entries locked',
    () async {
      final ids = await seedOctober(db, at);
      final inv = await repo.invoice(ids.invoice);
      expect(inv.number, 'INV-2026-001');
      expect(inv.status, 'issued');
      expect(inv.currency, 'EUR');
      expect(inv.feesMinor, October.feesEur);
      expect(inv.costsMinor, October.reimbursedEur);
      expect(inv.fxRateMicros, 147340000);
      expect(inv.fxSource, 'manual');
      final fee = (await repo.linesOf(ids.invoice))
          .singleWhere((l) => l.kind == 'fees');
      expect(fee.minutes, October.hours * 60);
      expect(fee.rateMinor, October.dayRateEur);
      final r = await repo.referenceAmounts(ids.invoice);
      expect(r.fees, 19448880);
      expect(r.reimbursed, 3674512);
      expect(r.total, October.totalKes);
      final hours = await db.select(db.hourEntries).get();
      expect(hours.every((h) => h.invoiceId == ids.invoice), isTrue);
      expect({for (final h in hours) h.engagementId}, ids.projects.toSet());
      for (final (i, (_, count)) in October.projects.indexed) {
        expect(
          hours.where((h) => h.engagementId == ids.projects[i]).length,
          count,
        );
      }
      expect(
        (await repo.expensesOf(ids.invoice)).map((e) => e.reimbursedMinor),
        [10985, 13954],
      );
    },
  );

  test('persisted: the same after the file is closed and opened', () async {
    final dir = await Directory.systemTemp.createTemp('october');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/space.sqlite');
    await db.close();
    await open(AppDatabase(NativeDatabase(file)));
    final ids = await seedOctober(db, at);
    await repo.recordPayment(
      ids.invoice,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
    );
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    repo = ConsultingBillingRepository(db);
    final inv = await repo.invoice(ids.invoice);
    expect(
      (inv.number, inv.status, inv.feesMinor, inv.costsMinor),
      ('INV-2026-001', 'issued', October.feesEur, October.reimbursedEur),
    );
    expect((await repo.referenceAmounts(ids.invoice)).total, October.totalKes);
    expect((await repo.fxOf(ids.invoice))!.enteredRate, October.eurKes);
    final account = await repo.account(ids.invoice);
    expect(account.paidMinorOn(CalendarDate(2026, 11, 20)), 100000);
    expect(account.outstandingMinorOn(CalendarDate(2026, 11, 20)), 56939);
    expect(await db.select(db.hourEntries).get(), hasLength(October.days));
    expect((await repo.expensesOf(ids.invoice)).map((e) => e.basis), [
      'on_behalf',
      'on_behalf',
    ]);
  });

  test('package PDF: totals shown, no eTIMS or QR claim', () async {
    final ids = await seedOctober(db, at);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => at),
      ],
    );
    addTearDown(c.dispose);
    await c.read(documentSettingsProvider.future);
    await c
        .read(documentSettingsProvider.notifier)
        .save(const DocumentSettings(business: October.consultant));
    final view = (await c.read(invoicesProvider.future))
        .singleWhere((v) => v.invoice.id == ids.invoice);
    final file = await c.read(invoiceSenderProvider).packageFile(view);
    expect(String.fromCharCodes(file.bytes.take(4)), '%PDF');
    final text = pdfText(file.bytes);
    for (final s in [
      'INV-2026-001',
      October.consultant,
      October.client,
      'Professional fees 22 days 1,320.00',
      'Reimbursable expenses 249.39',
      'Total 1,569.39',
      'To pay EUR 1,569.39',
      'KES 194,488.80 fees + 36,745.12 reimbursements = 231,233.92',
      '1 EUR = 147.34 KES (manual, 2026-10-31)',
      'Data platform audit',
      'Reporting refresh',
      'Advisory',
      'Total · 22 days 176 1,320.00',
    ]) {
      expect(text, contains(s), reason: s);
    }
    expect(text, contains('This is not an eTIMS tax invoice.'));
    final claims = text
        .replaceAll('This is not an eTIMS tax invoice.', '')
        .toLowerCase();
    expect(claims, isNot(contains('etims')));
    expect(claims, isNot(contains('qr')));
    expect(latin1.decode(file.bytes), isNot(contains('/Subtype /Image')));
    if (write) {
      final out = Directory('docs/audit/acceptance')..createSync();
      File('${out.path}/october-invoice-package.pdf')
          .writeAsBytesSync(file.bytes);
    }
  });

  test('Books: issue at 147.34, reimbursement never revenue', () async {
    final ids = await seedOctober(db, at);
    await journal.sync();
    expect(await journal.unbalanced(), isEmpty);
    expect(await raw(BookAccount.owedToYou, 'EUR'), October.totalEur);
    expect(await raw(fees, 'EUR'), -October.feesEur);
    expect(await raw(recovered, 'EUR'), 0, reason: 'on behalf: not income');
    expect(await raw(recoverable, 'EUR'), -October.reimbursedEur);
    final memos = {
      for (final e in await db.select(db.journalEntries).get()) e.memo,
    };
    expect(
      memos,
      contains('consulting/${ids.invoice}/issue:${ids.invoice}/EUR'),
    );
    final before = await ledger();
    await journal.rebuild();
    expect(await ledger(), before, reason: 'posted once');
  });

  test('EUR payment in full: paid, no FX, nothing left over', () async {
    final ids = await seedOctober(db, at);
    final eur = await bank('Sample EUR account', 'EUR');
    final t = await moneyIn(eur, October.totalEur, 'EUR', 20);
    final day = CalendarDate(2026, 11, 20);
    await repo.recordPayment(
      ids.invoice,
      on: day,
      at: at,
      paidMinor: October.totalEur,
      transactionId: t,
    );
    await journal.sync();
    expect((await repo.account(ids.invoice)).statusOn(day), InvoiceStatus.paid);
    expect(await repo.realisedFx(ids.invoice), 0);
    expect(await journal.unbalanced(), isEmpty);
    expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
    expect(await raw(BookAccount.money(eur), 'EUR'), October.totalEur);
    expect(await raw(toMatch, 'EUR'), 0);
    expect(await raw(BookAccount.moneyInTransit, 'EUR'), 0);
    expect(await raw(gain, 'KES') + await raw(loss, 'KES'), 0);
  });

  test('KES payment: settled, realised FX loss against 147.34', () async {
    final ids = await seedOctober(db, at);
    final kes = await bank('Sample KES account', 'KES');
    // KES 230,000.00 arrives for the whole EUR 1,569.39.
    final t = await moneyIn(kes, 23000000, 'KES', 21);
    final day = CalendarDate(2026, 11, 21);
    await repo.recordPayment(
      ids.invoice,
      on: day,
      at: at,
      paidMinor: October.totalEur,
      transactionId: t,
      receivedMinor: 23000000,
      receivedCurrency: 'KES',
    );
    await journal.sync();
    expect((await repo.account(ids.invoice)).statusOn(day), InvoiceStatus.paid);
    // 231,233.92 booked − 230,000.00 received.
    expect(await repo.realisedFx(ids.invoice), -123392);
    expect(await journal.unbalanced(), isEmpty);
    expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
    expect(await raw(BookAccount.money(kes), 'KES'), 23000000);
    expect(await raw(loss, 'KES'), 123392);
    expect(await raw(gain, 'KES'), 0);
    for (final c in ['EUR', 'KES']) {
      expect(await raw(BookAccount.moneyInTransit, c), 0, reason: c);
      expect(await raw(toMatch, c), 0, reason: c);
    }
  });

  test('reports: P&L, balance summary and billing position', () async {
    final ids = await seedOctober(db, at);
    final kes = await bank('Sample KES account', 'KES');
    final t = await moneyIn(kes, 23000000, 'KES', 21);
    await repo.recordPayment(
      ids.invoice,
      on: CalendarDate(2026, 11, 21),
      at: at,
      paidMinor: October.totalEur,
      transactionId: t,
      receivedMinor: 23000000,
      receivedCurrency: 'KES',
    );
    final books = Books.of(
      const [],
      accounts: const [],
      categories: const {},
      journal: await journal.entries(),
    );
    final period = ReportPeriod(
      CalendarDate(2026, 10, 1),
      CalendarDate(2026, 12, 1),
      'Oct–Nov',
    );
    final eurPnl = profitAndLoss(
      books,
      period,
      categoryNames: const {},
      currency: 'EUR',
    );
    expect(
      [for (final l in eurPnl.income) (l.name, l.amountMinor)],
      [('Professional fees', October.feesEur)],
      reason: 'the reimbursement is not income',
    );
    final kesPnl = profitAndLoss(
      books,
      period,
      categoryNames: const {},
      currency: 'KES',
    );
    expect([
      for (final l in kesPnl.costs) (l.name, l.amountMinor),
    ], contains(('Realised FX loss', 123392)));
    final summary = balanceSummary(books, period, currency: 'EUR');
    expect(summary.owedToYouMinor, 0);
    final p = await repo.position(
      ids.client,
      'EUR',
      asOf: CalendarDate(2026, 11, 30),
    );
    expect(
      (p.earnedMinor, p.invoicedMinor, p.cashReceivedMinor, p.outstandingMinor),
      (October.feesEur, October.totalEur, October.totalEur, 0),
    );
    expect(p.fxDifferenceReferenceMinor, -123392);
    final asAtIssue = await repo.position(
      ids.client,
      'EUR',
      asOf: CalendarDate(2026, 11, 1),
    );
    expect(asAtIssue.outstandingMinor, October.totalEur);
  });

  test('on behalf: Recoverable from clients clears once settled', () async {
    // Each supplier was paid from a USD account; linking the payment to
    // its expense (linkExpensePayment, doc 18 §8) debits Recoverable from
    // clients in USD in place of a spending line; the issue moves it to
    // EUR at the invoice's rate, where the client's payment clears it.
    final usd = await bank('Sample USD account', 'USD');
    final ids = await seedOctober(db, at);
    for (final (i, (_, day, minor)) in October.suppliers.indexed) {
      final paid = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: usd,
              occurredAt: DateTime.utc(2026, 10, day, 8),
              amountMinor: minor,
              currency: const Value('USD'),
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
              // Paid at KES 129.00 per USD: one KES bought USD 0.007752.
              fxRateMicros: const Value(7752),
              fxRateCurrency: const Value('KES'),
            ),
          );
      await repo.linkExpensePayment(ids.expenses[i], transactionId: paid);
    }
    final eur = await bank('Sample EUR account', 'EUR');
    await repo.recordPayment(
      ids.invoice,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: October.totalEur,
      transactionId: await moneyIn(eur, October.totalEur, 'EUR', 20),
    );
    await journal.sync();
    expect(await raw(recoverable, 'EUR'), 0);
  });

  test('online rates are optional; the consultant rate wins', () async {
    final ids = await seedOctober(db, at, issue: false);
    final online = RateChoice(
      from: 'EUR',
      to: 'KES',
      rateMicros: 151200000,
      source: RateSource.online,
      effectiveFrom: CalendarDate(2026, 10, 30),
    );
    final options = await repo.rateOptions(
      ids.invoice,
      on: October.issueDay,
      online: online,
    );
    expect(options.online?.rateMicros, 151200000);
    await repo.confirmRates(
      ids.invoice,
      fees: RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: October.eurKes,
        effectiveFrom: October.issueDay,
      ),
      at: at,
    );
    await repo.issue(ids.invoice, on: October.issueDay);
    expect((await repo.invoice(ids.invoice)).fxRateMicros, 147340000);
    expect((await repo.referenceAmounts(ids.invoice)).total, October.totalKes);
    expect(
      repo.confirmRates(ids.invoice, fees: online, at: at),
      throwsStateError,
    );
  });

  test('summary and reconciliation report', () async {
    final ids = await seedOctober(db, at);
    final inv = await repo.invoice(ids.invoice);
    final ref = await repo.referenceAmounts(ids.invoice);
    final expenses = await repo.expensesOf(ids.invoice);
    final hours = await db.select(db.hourEntries).get();
    final summary = {
      'invoice': inv.number,
      'client': October.client,
      'period': '2026-10-01/2026-10-31',
      'issuedOn': '${October.issueDay}',
      'currency': inv.currency,
      'hours': hours.fold(0, (s, h) => s + h.minutes) ~/ 60,
      'billableDays': October.days,
      'dayRate': _m(October.dayRateEur),
      'projects': [
        for (final (i, (name, days)) in October.projects.indexed)
          {
            'name': name,
            'days': days,
            'hours':
                hours
                    .where((h) => h.engagementId == ids.projects[i])
                    .fold(0, (s, h) => s + h.minutes) ~/
                60,
            'fees': _m(days * October.dayRateEur),
          },
      ],
      'professionalFees': _m(inv.feesMinor),
      'supplierExpenses': [
        for (final e in expenses)
          {
            'supplier': e.supplier,
            'spent': '${e.currency} ${_m(e.amountMinor)}',
            'reimbursed': '${e.reimbursedCurrency} ${_m(e.reimbursedMinor!)}',
            'basis': e.basis,
          },
      ],
      'supplierExpensesUsd': _m(October.suppliersUsd),
      'reimbursementBasis':
          'USD/EUR ${October.usdEur}, typed by the consultant',
      'reimbursement': _m(inv.costsMinor),
      'total': _m(inv.feesMinor + inv.costsMinor),
      'reference': {
        'currency': 'KES',
        'rate': October.eurKes,
        'source': 'manual (consultant)',
        'fees': _m(ref.fees),
        'reimbursement': _m(ref.reimbursed),
        'total': _m(ref.total),
      },
      'etims': 'not attached; the PDF says it is not an eTIMS tax invoice',
    };
    expect(summary['total'], '1569.39');
    expect((summary['reference']! as Map)['total'], '231233.92');

    // The Books after issue, then after each way of being paid.
    await journal.sync();
    final issued = await ledger();
    final kesBank = await bank('Sample KES account', 'KES');
    final t = await moneyIn(kesBank, 23000000, 'KES', 21);
    await repo.recordPayment(
      ids.invoice,
      on: CalendarDate(2026, 11, 21),
      at: at,
      paidMinor: October.totalEur,
      transactionId: t,
      receivedMinor: 23000000,
      receivedCurrency: 'KES',
    );
    await journal.sync();
    final kesPaid = await ledger();
    final kesFx = await repo.realisedFx(ids.invoice);
    expect(await journal.unbalanced(), isEmpty);
    await db.close();
    await open();
    final again = await seedOctober(db, at);
    final eurBank = await bank('Sample EUR account', 'EUR');
    await repo.recordPayment(
      again.invoice,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: October.totalEur,
      transactionId: await moneyIn(eurBank, October.totalEur, 'EUR', 20),
    );
    await journal.sync();
    final eurPaid = await ledger();
    final eurFx = await repo.realisedFx(again.invoice);
    expect(await journal.unbalanced(), isEmpty);
    expect((kesFx, eurFx), (-123392, 0));

    String table(Map<String, int> m) => [
      '| Account | Currency | Balance (debit +) |',
      '|---|---|---:|',
      for (final MapEntry(:key, :value)
          in (m.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
        '| `${key.split(' ').first}` | ${key.split(' ').last} | ${_m(value)} |',
    ].join('\n');
    final report =
        '''
# October invoice — reconciliation report

Generated by `test/money_audit/consulting_october_acceptance_test.dart`
(`tool/acceptance_package.sh`). Synthetic names; the owner's figures.

## Invoice ${inv.number}

| Part | Computed | Stated | Match |
|---|---:|---:|---|
| Hours | ${summary['hours']} | ${October.hours} | ${summary['hours'] == October.hours ? 'yes' : 'NO'} |
| Billable days (8 h) | ${October.days} | 22 | yes |
| Professional fees, EUR (22 × 60.00) | ${_m(inv.feesMinor)} | 1320.00 | ${inv.feesMinor == October.feesEur ? 'yes' : 'NO'} |
| Supplier expenses, USD | ${_m(October.suppliersUsd)} | 263.35 | yes |
| Reimbursement, EUR (USD/EUR ${October.usdEur}, typed) | ${_m(inv.costsMinor)} | 249.39 | ${inv.costsMinor == October.reimbursedEur ? 'yes' : 'NO'} |
| Total, EUR | ${summary['total']} | 1569.39 | ${summary['total'] == '1569.39' ? 'yes' : 'NO'} |
| Fees reference, KES at ${October.eurKes} | ${_m(ref.fees)} | | |
| Reimbursement reference, KES | ${_m(ref.reimbursed)} | | |
| Total reference, KES | ${_m(ref.total)} | 231233.92 | ${ref.total == October.totalKes ? 'yes' : 'NO'} |

Per supplier, each rounded to the cent at ${October.usdEur}:
${[for (final e in expenses) '- ${e.supplier}: USD ${_m(e.amountMinor)} → EUR ${_m(e.reimbursedMinor!)} (${e.basis})'].join('\n')}

## Books after issue (space journal)

${table(issued)}

## Paid in EUR (EUR ${_m(October.totalEur)} on 20 Nov)

Realised FX: ${_m(eurFx)} KES.

${table(eurPaid)}

## Paid in KES (KES 230000.00 on 21 Nov for EUR ${_m(October.totalEur)})

Realised FX: ${_m(kesFx)} KES (booked ${_m(October.totalKes)} − received 230000.00).

${table(kesPaid)}

Every journal balances (`unbalanced()` empty), nothing is left in
money in transit or payments to match, and the reimbursement (paid on
the client's behalf) is never revenue.
''';
    if (write) {
      final out = Directory('docs/audit/acceptance')..createSync();
      File('${out.path}/october-invoice-summary.json').writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(summary)}\n',
      );
      File('${out.path}/october-reconciliation.md').writeAsStringSync(report);
    }
  });
}

String _m(int minor) {
  final s = minor.abs().toString().padLeft(3, '0');
  return '${minor < 0 ? '-' : ''}${s.substring(0, s.length - 2)}.'
      '${s.substring(s.length - 2)}';
}
