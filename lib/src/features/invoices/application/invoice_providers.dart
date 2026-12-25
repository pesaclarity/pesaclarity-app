import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/providers/provider_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/currency/currency_service.dart'
    show currencyConverterProvider;
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/documents_repository.dart';
import '../../../data/repositories/hours_repository.dart';
import '../../../data/repositories/invoices_repository.dart';
import '../../../data/repositories/tax_repository.dart';
import '../../../data/repositories/transaction_claims.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/documents/invoice.dart';
import '../../../domain/documents/invoice_payment.dart';
import '../../../domain/enums.dart';
import '../../../domain/hours/hours.dart';
import '../../../domain/sales/sale_parts.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../documents/application/document_providers.dart';
import '../../sales/application/sales_providers.dart';
import '../../spaces/application/spaces_providers.dart';

/// An invoice with what has been paid on it.
class InvoiceView {
  const InvoiceView(
    this.invoice, {
    required this.paidMinor,
    required this.status,
    this.attached = 0,
    this.payments = const [],
  });

  final StoredInvoice invoice;
  final int paidMinor;
  final InvoiceStatus status;

  /// The payments recorded on it, oldest first.
  final List<InvoicePayment> payments;

  /// The day it was paid in full; null while open or with no payment
  /// recorded.
  CalendarDate? get paidOn =>
      status == InvoiceStatus.paid ? payments.lastOrNull?.paidOn : null;

  /// Its withholding certificate's status; null when nothing is withheld.
  CertificateStatus? get certificate => invoice.totals.withheldMinor <= 0
      ? null
      : invoice.certificateOn == null
      ? CertificateStatus.waiting
      : CertificateStatus.received;

  /// How many documents go with it.
  final int attached;

  int get leftMinor {
    final left = invoice.totals.toPayMinor - paidMinor;
    return left < 0 ? 0 : left;
  }
}

/// Every invoice, newest first, with its status today.
final invoicesProvider = FutureProvider<List<InvoiceView>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(invoicesRepositoryProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final paid = await repo.paidBySale();
  final throughSales = await repo.paidThroughSales();
  final attached = await ref
      .watch(documentsRepositoryProvider)
      .attachmentCounts();
  final payments = <int, List<InvoicePayment>>{};
  for (final p in await repo.payments()) {
    payments.putIfAbsent(p.invoiceId, () => []).add(p);
  }
  return [
    for (final i in await repo.all())
      () {
        // What the client pays is the invoice less what they withhold; the
        // withheld share is paid as tax, so it counts as paid here too.
        final onSale = paid[i.saleId] ?? 0;
        final own = payments[i.id] ?? const <InvoicePayment>[];
        // A payment whose money a Customer paid took counts through the
        // invoice's credit sale; with no sale it counts here (DB-5, D3:
        // read from the claim, not the retired on_sale flag). Reversed
        // payments are not in [payments] (DB-6).
        final apart = own
            .where(
              (p) =>
                  i.saleId == null ||
                  p.transactionId == null ||
                  !throughSales.contains(p.transactionId),
            )
            .fold(0, (sum, p) => sum + p.appliedMinor);
        final paidMinor = onSale >= i.totals.totalMinor
            ? i.totals.toPayMinor
            : onSale + apart;
        return InvoiceView(
          i,
          paidMinor: paidMinor,
          payments: own,
          attached: attached[i.id] ?? 0,
          status: invoiceStatus(
            toPayMinor: i.totals.toPayMinor,
            paidMinor: paidMinor,
            dueOn: i.dueOn,
            today: today,
          ),
        );
      }(),
  ];
});

/// What clients owe on open invoices: in the base currency, with
/// invoices in another counted at today's rate, and each other currency
/// in its own.
class OwedTotals {
  const OwedTotals({
    required this.waitingMinor,
    required this.overdueMinor,
    this.foreign = const {},
  });

  /// In the base currency, other currencies converted.
  final int waitingMinor;
  final int overdueMinor;

  /// Each other currency's waiting and overdue, in its own minor units.
  final Map<String, ({int waiting, int overdue})> foreign;

  /// Whether the base totals hold a converted amount, so are approximate.
  bool get approx => foreign.isNotEmpty;
}

/// The [OwedTotals] of [views] in [base]; [toBase] converts an amount at
/// today's rate, or gives null with no rate (it then counts only in its
/// own currency).
OwedTotals owedTotals(
  Iterable<InvoiceView> views, {
  required String base,
  required int? Function(int minor, String currency) toBase,
}) {
  var waiting = 0;
  var overdue = 0;
  final foreign = <String, ({int waiting, int overdue})>{};
  for (final v in views) {
    if (v.status == InvoiceStatus.paid) continue;
    final cur = v.invoice.currency;
    final late = v.status == InvoiceStatus.overdue;
    if (cur != base) {
      final had = foreign[cur] ?? (waiting: 0, overdue: 0);
      foreign[cur] = (
        waiting: had.waiting + v.leftMinor,
        overdue: had.overdue + (late ? v.leftMinor : 0),
      );
    }
    final inBase = cur == base ? v.leftMinor : toBase(v.leftMinor, cur);
    if (inBase == null) continue;
    waiting += inBase;
    if (late) overdue += inBase;
  }
  return OwedTotals(
    waitingMinor: waiting,
    overdueMinor: overdue,
    foreign: foreign,
  );
}

/// What clients owe on open invoices, other currencies at today's rate.
final owedTotalsProvider = Provider<OwedTotals?>((ref) {
  final views = ref.watch(invoicesProvider).value;
  if (views == null) return null;
  final converter = ref.watch(currencyConverterProvider);
  final now = ref.watch(clockProvider)();
  return owedTotals(
    views,
    base: BaseCurrency.code,
    toBase: (minor, cur) => converter.convert(minor, cur, now)?.baseMinor,
  );
});

/// How each client handles withholding tax: the one source of truth for
/// withholding clients (D-5), read by invoices and by Tax.
///
/// The older `tax.withholdingClients` list is folded in on read: a name it
/// holds that this map does not know becomes [Withholding.deducts] and is
/// written here. Idempotent, and the older key is left as it was, so no
/// choice is lost; a client later set to none stays none.
class ClientWithholdingController
    extends AsyncNotifier<Map<String, Withholding>> {
  static const settingsKey = 'invoices.clientWithholding';
  static const legacyKey = 'tax.withholdingClients';

  @override
  Future<Map<String, Withholding>> build() async {
    final repo = ref.watch(appSettingsRepositoryProvider);
    final json = await repo.readJson(settingsKey);
    final map = {
      for (final MapEntry(:key, :value) in (json ?? const {}).entries)
        key: ?Withholding.values.where((w) => w.name == value).firstOrNull,
    };
    final names = (await repo.readJson(legacyKey))?['names'];
    var added = false;
    if (names is List) {
      for (final n in names) {
        final key = '$n'.trim().toLowerCase();
        if (key.isNotEmpty && !map.containsKey(key)) {
          map[key] = Withholding.deducts;
          added = true;
        }
      }
    }
    if (added) {
      await repo.writeJson(settingsKey, {
        for (final MapEntry(:key, :value) in map.entries) key: value.name,
      });
    }
    return map;
  }

  Future<void> remember(String client, Withholding w) async {
    final next = {...await future, client.trim().toLowerCase(): w};
    await ref.read(appSettingsRepositoryProvider).writeJson(settingsKey, {
      for (final MapEntry(:key, :value) in next.entries) key: value.name,
    });
    state = AsyncData(next);
  }
}

final clientWithholdingProvider =
    AsyncNotifierProvider<
      ClientWithholdingController,
      Map<String, Withholding>
    >(ClientWithholdingController.new);

/// Makes invoices and settles them when a payment message matches.
class InvoicesController {
  InvoicesController(this._ref);

  final Ref _ref;
  Future<void> _matching = Future.value();

  /// Keeps [draft] as the next numbered invoice, with a credit sale for
  /// what the client owes, and returns its id.
  Future<int> create(
    InvoiceDraft draft, {
    List<PickedDocument> attachments = const [],
  }) async {
    final settings = await _ref.read(documentSettingsProvider.future);
    final space = _ref.read(activeSpaceProvider).name;
    final number = settings.invoiceLabel(space, settings.nextInvoice);
    final now = _ref.read(clockProvider)();
    final repo = _ref.read(invoicesRepositoryProvider);
    final id = await repo.create(draft, number: number, at: now);
    await _ref
        .read(documentSettingsProvider.notifier)
        .save(settings.copyWith(nextInvoice: settings.nextInvoice + 1));
    // A credit sale counts in the base currency; an invoice in another
    // currency waits for its payment instead.
    if (draft.currency == null || draft.currency == BaseCurrency.code) {
      final sale = await _ref
          .read(salesControllerProvider)
          .sell(
            [SalePart(SalePaymentMethod.credit, draft.totals.totalMinor)],
            note: 'Invoice $number',
            credit: CreditTerms(customer: draft.client, dueDate: draft.dueOn),
          );
      await repo.setSale(id, sale.saleId);
    }
    final files = _ref.read(documentsRepositoryProvider);
    for (final a in attachments) {
      await files.attach(
        id,
        name: a.name,
        mimeType: a.mimeType,
        bytes: a.bytes,
        at: now,
      );
    }
    return id;
  }

  /// The hours [invoice] billed, in order.
  Future<List<HourEntry>> hoursOf(StoredInvoice invoice) async {
    final all = await _ref
        .read(hoursRepositoryProvider)
        .between(CalendarDate(1970, 1, 1), CalendarDate(2200, 1, 1));
    return [
      for (final e in all)
        if (e.invoiceId == invoice.id) e,
    ];
  }

  /// The documents attached to [invoice], in order.
  Future<List<StoredFile>> attachmentsOf(StoredInvoice invoice) =>
      _ref.read(documentsRepositoryProvider).attachments(invoice.id);

  /// Settles open invoices from payment messages: money in that is exactly
  /// what is left to pay, from a sender whose name matches the client.
  Future<int> matchPayments() {
    final run = _matching.then((_) => _match());
    _matching = run.then<Object?>((_) => null, onError: (_) => null);
    return run;
  }

  Future<int> _match() async {
    // Consulting invoices are settled only in consulting, where each
    // payment is the person's (DB-5).
    final open = [
      for (final v in await _ref.read(invoicesProvider.future))
        if (!v.invoice.consulting &&
            v.status != InvoiceStatus.paid &&
            v.paidMinor == 0)
          v,
    ];
    if (open.isEmpty) return 0;
    final from = open
        .map((v) => v.invoice.issuedOn)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final entries = await _ref
        .read(transactionsRepositoryProvider)
        .ledgerEntries(
          from: from.startInstant,
          to: _ref.read(clockProvider)().add(const Duration(days: 1)),
        );
    final types = {
      for (final a in await _ref.read(accountsRepositoryProvider).openings())
        a.id: a.type,
    };
    final linked = await linkedMoneyIn(_ref);
    final used = <int>{};
    var settled = 0;
    for (final v in open.reversed) {
      final i = v.invoice;
      final match = entries
          .where(
            (e) =>
                e.isInflow &&
                !linked.contains(e.id) &&
                !used.contains(e.id) &&
                (types[e.accountId] == AccountType.mpesa ||
                    types[e.accountId] == AccountType.bank) &&
                !e.occurredAt.isBefore(i.issuedOn.startInstant) &&
                e.amountMinor == i.totals.toPayMinor &&
                sameClient(e.payeeName ?? e.counterpartyName, i.client),
          )
          .firstOrNull;
      if (match == null) continue;
      used.add(match.id);
      // Only an invoice with a credit sale is paid through that sale; one
      // without counts its own payment, so it is not settled again by the
      // next receipt of the same amount (DB-5).
      final onSale = i.saleId != null;
      if (onSale) {
        await _ref
            .read(salesControllerProvider)
            .customerPaidBy(match, i.client);
      }
      await _ref.read(invoicesRepositoryProvider).addPayments([
        InvoicePayment(
          invoiceId: i.id,
          transactionId: match.id,
          paidOn: CalendarDate.local(match.occurredAt),
          appliedMinor: i.totals.toPayMinor,
          onSale: onSale,
          breakdown: FxBreakdown.of(
            invoiceCurrency: i.currency,
            receivedCurrency: i.currency,
            invoicedMinor: i.totals.toPayMinor,
            arrivedMinor: match.amountMinor,
            receivedMinor: match.amountMinor,
          ),
        ),
      ], at: _ref.read(clockProvider)());
      if (i.totals.withheldMinor > 0) {
        await _ref
            .read(taxRepositoryProvider)
            .withhold(
              person: i.client,
              amountMinor: i.totals.withheldMinor,
              at: match.occurredAt,
              lentLoanId: i.saleId == null
                  ? null
                  : await _ref
                        .read(invoicesRepositoryProvider)
                        .creditLoanOf(i.saleId!),
            );
      }
      settled++;
    }
    return settled;
  }
}

/// The money in already taken for a sale, a record, an invoice or a
/// client's credit (DB-3).
Future<Set<int>> linkedMoneyIn(Ref ref) async => {
  ...(await transactionClaims(ref.read(appDatabaseProvider))).keys,
  for (final p in await ref.read(invoicesRepositoryProvider).payments())
    ?p.transactionId,
};

final invoicesControllerProvider = Provider<InvoicesController>(
  InvoicesController.new,
);

/// Settles invoices as payment messages come in, while a business is open.
/// A job (`LedgerJobs`): it runs when the app opens the space, after
/// messages are read and after each change to the ledger, never while a
/// screen reads (DB-17).
Future<void> matchInvoicePayments(ProviderReader read) async {
  if (read(activeSpaceProvider).kind != SpaceKind.business) return;
  await read(invoicesControllerProvider).matchPayments();
}
