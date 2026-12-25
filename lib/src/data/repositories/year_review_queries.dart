import 'package:drift/drift.dart';

import '../../domain/time/calendar.dart';
import '../../domain/wrapped/year_review.dart';
import '../database/app_database.dart';
import 'invoices_repository.dart';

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
        paidOn: paidOn(i.id, i.saleId, i.totals.toPayMinor),
      ),
  ];
}

/// The calendar years, in the person's time zone, that have any
/// transaction in [db].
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
