import '../database/app_database.dart';
import '../database/integrity_triggers.dart' show claimTables;

/// What each transaction in [db] is already claimed for, in its own
/// currency, by every record that can take money from it: sale payments,
/// quick records, live consulting payments (the cash part; a reversed
/// payment and its reversal drop out), receipts kept as a client's credit
/// and receipts outside an invoice. [only] narrows it to one transaction.
///
/// Since version 103 (D3, DB-3) a claim is read from its live money
/// allocation, the one claim table. A claim the table could not take (a
/// second claim on money already claimed, or one in another currency,
/// written before version 103 or beside it) still counts from its own row,
/// as it always did, so no figure moves; a client's credit counts from
/// its row.
Future<Map<int, int>> transactionClaims(AppDatabase db, {int? only}) async {
  final out = <int, int>{};
  void add(int? id, int minor) {
    if (id == null || (only != null && id != only)) return;
    out[id] = (out[id] ?? 0) + minor;
  }

  final narrow = only == null ? '' : ' AND transaction_id = $only';
  final allocated = <String, Set<int>>{};
  for (final r
      in await db
          .customSelect(
            'SELECT transaction_id AS t, target_kind AS k, target_id AS i, '
            'amount_minor AS a FROM money_allocations WHERE undone_at IS NULL '
            "AND transaction_id IS NOT NULL AND target_kind IN ('sale_payment', "
            "'quick_record', 'invoice_payment', 'client_receipt_entry')$narrow",
          )
          .get()) {
    allocated.putIfAbsent(r.read<String>('k'), () => {}).add(r.read<int>('i'));
    add(r.read<int>('t'), r.read<int>('a'));
  }
  bool has(String kind, int? id) => allocated[kind]?.contains(id) ?? false;

  final sales = db.select(db.salePayments)
    ..where((p) => p.transactionId.isNotNull());
  if (only != null) sales.where((p) => p.transactionId.equals(only));
  for (final p in await sales.get()) {
    if (!has('sale_payment', p.id)) add(p.transactionId, p.amountMinor);
  }
  final records = db.select(db.quickRecords)
    ..where((r) => r.transactionId.isNotNull());
  if (only != null) records.where((r) => r.transactionId.equals(only));
  for (final r in await records.get()) {
    if (!has('quick_record', r.id)) add(r.transactionId, r.amountMinor);
  }
  final payments = await db.select(db.invoicePayments).get();
  final reversed = {for (final p in payments) ?p.reversesId};
  for (final p in payments) {
    if (p.reversesId != null || reversed.contains(p.id)) continue;
    if ((p.kind ?? 'payment') != 'payment') continue;
    if (!has('invoice_payment', p.id)) add(p.transactionId, p.receivedMinor);
  }
  final credits = await db.select(db.clientCredits).get();
  final undone = {for (final c in credits) ?c.reversesId};
  for (final c in credits) {
    if (c.reversesId != null || undone.contains(c.id)) continue;
    if (c.amountMinor > 0) add(c.transactionId, c.amountMinor);
  }
  // A receipt claims on its first time entry (claimTables).
  assert(claimTables.last.kind == 'client_receipt_entry');
  for (final r
      in await db
          .customSelect(
            'SELECT c.id AS id, c.transaction_id AS t, c.amount_minor AS a, '
            '(SELECT MIN(e.hour_entry_id) FROM client_receipt_entries e WHERE '
            'e.receipt_id = c.id) AS entry FROM client_receipts c WHERE '
            'c.transaction_id IS NOT NULL'
            '${only == null ? '' : ' AND c.transaction_id = $only'}',
          )
          .get()) {
    if (!has('client_receipt_entry', r.readNullable<int>('entry'))) {
      add(r.read<int>('t'), r.read<int>('a'));
    }
  }
  return out;
}
