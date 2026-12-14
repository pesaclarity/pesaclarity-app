import '../database/app_database.dart';

/// Guards for consulting billing (doc 15 §F) the database keeps itself:
/// a rate an entry was priced with is never edited in place (add a new
/// effective-dated rate instead), and a billed entry is never billed on a
/// second invoice. Safe to run again.
Future<void> createBillingTriggers(AppDatabase db) async {
  final triggers = {
    'billing_rates_used_update':
        'BEFORE UPDATE OF amount_minor, currency, unit, minutes_per_day, '
        'effective_from ON billing_rates WHEN EXISTS (SELECT 1 FROM '
        'hour_entries h WHERE h.rate_id = OLD.id) BEGIN SELECT '
        "RAISE(ABORT, 'rate in use: add a new effective-dated rate'); END",
    'hour_entries_billed_once':
        'BEFORE UPDATE OF invoice_id ON hour_entries WHEN '
        'OLD.invoice_id IS NOT NULL AND NEW.invoice_id IS NOT NULL AND '
        'NEW.invoice_id <> OLD.invoice_id BEGIN SELECT '
        "RAISE(ABORT, 'entry already billed'); END",
    'hour_entries_settled_not_billed':
        'BEFORE UPDATE OF invoice_id ON hour_entries WHEN '
        'NEW.invoice_id IS NOT NULL AND EXISTS (SELECT 1 FROM '
        'client_receipt_entries r WHERE r.hour_entry_id = NEW.id) BEGIN '
        "SELECT RAISE(ABORT, 'entry paid outside an invoice'); END",
  };
  final tables = {
    for (final r
        in await db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get())
      r.read<String>('name'),
  };
  final columns = {
    for (final r
        in await db.customSelect('PRAGMA table_info(hour_entries)').get())
      r.read<String>('name'),
  };
  if (!tables.contains('billing_rates') || !columns.contains('rate_id')) {
    return;
  }
  for (final MapEntry(key: name, value: body) in triggers.entries) {
    if (name == 'hour_entries_settled_not_billed' &&
        !tables.contains('client_receipt_entries')) {
      continue;
    }
    await db.customStatement('CREATE TRIGGER IF NOT EXISTS $name $body');
  }
}
