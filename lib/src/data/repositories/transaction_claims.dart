import '../database/app_database.dart';

/// What each transaction in [db] is already claimed for, in its own
/// currency, by every record that can take money from it: sale payments,
/// quick records, live consulting payments (the cash part; a reversed
/// payment and its reversal drop out), receipts kept as a client's credit
/// and receipts outside an invoice. One transaction is claimed at most up
/// to its amount, wherever the claim is made (DB-3). [only] narrows it to
/// one transaction.
Future<Map<int, int>> transactionClaims(AppDatabase db, {int? only}) async {
  final out = <int, int>{};
  void add(int? id, int minor) {
    if (id == null || (only != null && id != only)) return;
    out[id] = (out[id] ?? 0) + minor;
  }

  final sales = db.select(db.salePayments)
    ..where((p) => p.transactionId.isNotNull());
  if (only != null) sales.where((p) => p.transactionId.equals(only));
  for (final p in await sales.get()) {
    add(p.transactionId, p.amountMinor);
  }
  final records = db.select(db.quickRecords)
    ..where((r) => r.transactionId.isNotNull());
  if (only != null) records.where((r) => r.transactionId.equals(only));
  for (final r in await records.get()) {
    add(r.transactionId, r.amountMinor);
  }
  final payments = await db.select(db.invoicePayments).get();
  final reversed = {for (final p in payments) ?p.reversesId};
  for (final p in payments) {
    if (p.reversesId != null || reversed.contains(p.id)) continue;
    if ((p.kind ?? 'payment') != 'payment') continue;
    add(p.transactionId, p.receivedMinor);
  }
  final credits = await db.select(db.clientCredits).get();
  final undone = {for (final c in credits) ?c.reversesId};
  for (final c in credits) {
    if (c.reversesId != null || undone.contains(c.id)) continue;
    if (c.amountMinor > 0) add(c.transactionId, c.amountMinor);
  }
  final receipts = db.select(db.clientReceipts)
    ..where((r) => r.transactionId.isNotNull());
  if (only != null) receipts.where((r) => r.transactionId.equals(only));
  for (final r in await receipts.get()) {
    add(r.transactionId, r.amountMinor);
  }
  return out;
}
