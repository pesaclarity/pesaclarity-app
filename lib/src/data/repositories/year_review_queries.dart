import 'package:drift/drift.dart';

import '../../core/money/exchange_rates.dart';
import '../../domain/ledger/ledger_entry.dart';
import '../../domain/ledger/ledger_queries.dart';
import '../../domain/time/calendar.dart';
import '../../domain/wrapped/year_review.dart';
import '../database/app_database.dart';
import 'accounts_repository.dart';
import 'fuliza_tracking.dart';
import 'invoices_repository.dart';
import 'journal_repository.dart';
import 'transactions_repository.dart';

/// A space's records and its shared query layer, read for "Your year".
typedef SpaceLedger = ({
  LedgerQueries queries,

  /// Every record, whole, as the journal reads them, oldest first.
  List<LedgerEntry> history,

  /// The records of `[from, to)`, split payments by their parts.
  List<LedgerEntry> parts,
});

/// [db]'s space read for "Your year" when it is not the open space: its
/// journal brought up to date and read once ([JournalRepository.snapshot]),
/// every record and the records from [from] to [to] split into parts, so
/// its figures come from the same query layer as the open space's
/// (`readLedgerQueries`). [converter] converts other currencies.
Future<SpaceLedger> readSpaceLedger(
  AppDatabase db, {
  required CurrencyConverter converter,
  required DateTime from,
  required DateTime to,
}) async {
  final snapshot = await JournalRepository(db).snapshot(converter: converter);
  final tracking = await readFulizaTracking(db);
  final transactions = DriftTransactionsRepository(db, converter: converter);
  final history = await transactions.ledgerEntries(
    from: DateTime.utc(1970),
    to: DateTime.utc(9999),
  );
  final queries = LedgerQueries(
    LedgerSnapshot(
      generation: 0,
      journal: snapshot.balances.withFuliza(shown: tracking.shown),
      books: snapshot.live,
      openItems: [
        for (final i in snapshot.openItems)
          (accountId: i.accountId, at: i.at, currency: i.currency),
      ],
    ),
    history: history,
    accounts: await DriftAccountsRepository(
      db,
      converter: converter,
    ).openings(),
    converter: converter,
  );
  return (
    queries: queries,
    history: history,
    parts: await transactions.categoryEntries(from: from, to: to),
  );
}

/// The sales recorded in [db] from [from] to [to].
Future<int> salesBetween(
  AppDatabase db, {
  required CalendarDate from,
  required CalendarDate to,
}) async {
  final count = db.sales.id.count();
  final row =
      await (db.selectOnly(db.sales)
            ..addColumns([count])
            ..where(
              db.sales.soldAt.isBiggerOrEqualValue(from.startInstant) &
                  db.sales.soldAt.isSmallerThanValue(to.startInstant),
            ))
          .getSingle();
  return row.read(count) ?? 0;
}

/// The invoices in [db] issued from [from], each with the day it was paid
/// in full: the sale's day for what was paid on the spot, the payment's day
/// for what was paid on credit later.
Future<List<WrapInvoice>> wrapInvoices(
  AppDatabase db, {
  required CalendarDate from,
}) async {
  final invoices = [
    for (final i in await DriftInvoicesRepository(db).all())
      if (!i.issuedOn.isBefore(from)) i,
  ];
  final saleIds = {for (final i in invoices) ?i.saleId};
  final sales = {
    for (final s in await (db.select(
      db.sales,
    )..where((s) => s.id.isIn(saleIds))).get())
      s.id: s,
  };
  final payments = await (db.select(
    db.salePayments,
  )..where((p) => p.saleId.isIn(saleIds))).get();
  final loans = {for (final p in payments) ?p.lentLoanId};
  // Paid later: by hand, and by money in linked to the credit. A hand
  // record linked to its money in is that money's note, counted once
  // (DB-1).
  final later = <(int, DateTime, int)>[
    for (final l in await (db.select(
      db.loanPayments,
    )..where((p) => p.lentLoanId.isIn(loans) & p.transactionId.isNull())).get())
      (l.lentLoanId!, l.paidOn, l.amountMinor),
    for (final t
        in await (db.select(db.transactions)..where(
              (t) =>
                  t.lentLoanId.isIn(loans) &
                  t.direction.equalsValue(TransactionDirection.inflow),
            ))
            .get())
      (t.lentLoanId!, t.occurredAt, t.amountMinor),
  ];
  final paidBySale = <int, List<(DateTime, int)>>{};
  for (final p in payments) {
    final list = paidBySale.putIfAbsent(p.saleId, () => []);
    if (p.lentLoanId == null) {
      list.add((sales[p.saleId]!.soldAt, p.amountMinor));
      continue;
    }
    for (final (loan, at, minor) in later) {
      if (loan == p.lentLoanId) list.add((at, minor));
    }
  }
  // Payments recorded on the invoice itself (consulting, or a payment not
  // through its sale), live only: a reversed one and its reversal drop out
  // (DB-6).
  final paidOnInvoice = <int, List<(DateTime, int)>>{};
  final invoiceRepo = DriftInvoicesRepository(db);
  final throughSales = await invoiceRepo.paidThroughSales();
  for (final p in await invoiceRepo.payments()) {
    final i = invoices.where((i) => i.id == p.invoiceId).firstOrNull;
    // Money a Customer paid took counts through the sale (D3, in place of
    // the retired on_sale flag).
    if (i == null ||
        (i.saleId != null && throughSales.contains(p.transactionId))) {
      continue;
    }
    paidOnInvoice.putIfAbsent(i.id, () => []).add((
      p.paidOn.startInstant,
      p.appliedMinor,
    ));
  }
  CalendarDate? paidOn(int id, int? saleId, int total) {
    final list = [...?paidBySale[saleId], ...?paidOnInvoice[id]]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    var sum = 0;
    for (final (at, minor) in list) {
      sum += minor;
      if (sum >= total) return CalendarDate.local(at);
    }
    return null;
  }

  return [
    for (final i in invoices)
      (
        issuedOn: i.issuedOn,
        dueOn: i.dueOn,
        amountMinor: i.totals.toPayMinor,
        currency: i.currency,
        client: i.client,
        paidOn: paidOn(i.id, i.saleId, i.totals.toPayMinor),
      ),
  ];
}

/// The calendar years, in the person's time zone, that have any
/// transaction in [db]. A space that cannot be read throws: it is never
/// taken for one with no years.
Future<Set<int>> yearsWithTransactions(AppDatabase db) async {
  final offset = UserTimeZone.currentOffset.inSeconds;
  final rows = await db
      .customSelect(
        "SELECT DISTINCT CAST(strftime('%Y', occurred_at + ?, 'unixepoch') "
        'AS INTEGER) AS y FROM transactions',
        variables: [Variable.withInt(offset)],
        readsFrom: {db.transactions},
      )
      .get();
  return {for (final r in rows) ?r.readNullable<int>('y')};
}

/// The categories' keys in [db], by id.
Future<Map<int, String>> categoryKeys(AppDatabase db) async => {
  for (final c in await db.select(db.categories).get()) c.id: ?c.key,
};
