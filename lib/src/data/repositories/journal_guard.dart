import '../database/app_database.dart';

/// The journal's duplicate-posting guard (doc 15 §A.6, approved
/// 2026-12-15): no two live entries share source kind, source id, memo
/// and a posting currency. Live means neither a reversal nor reversed.
///
/// SQLite cannot say this with a partial unique index: an entry is
/// reversed by a later row (`reverses`), not by a column on itself, and
/// the currency sits on its postings. So it is a trigger on postings,
/// which run after their entry is written, with two plain indexes to keep
/// it cheap. Entries without a memo are not checked, as NULLs are never
/// equal in a unique index. A reversal written before its replacement
/// (as every repost does) frees the key first.
const journalGuardTrigger = 'journal_live_duplicate_guard';

/// Makes the guard and its indexes. Safe to run again.
Future<void> createJournalGuard(AppDatabase db) async {
  for (final s in [
    'CREATE INDEX IF NOT EXISTS journal_entries_source '
        'ON journal_entries (source_kind, source_id, memo)',
    'CREATE INDEX IF NOT EXISTS journal_entries_reverses '
        'ON journal_entries (reverses)',
    'CREATE TRIGGER IF NOT EXISTS $journalGuardTrigger '
        'BEFORE INSERT ON postings WHEN EXISTS (SELECT 1 FROM '
        'journal_entries n JOIN journal_entries o ON o.source_kind = '
        'n.source_kind AND o.source_id = n.source_id AND o.memo = n.memo '
        'AND o.id <> n.id JOIN postings op ON op.entry_id = o.id AND '
        'op.currency = NEW.currency WHERE n.id = NEW.entry_id AND '
        'n.reverses IS NULL AND n.memo IS NOT NULL AND o.reverses IS NULL '
        'AND NOT EXISTS (SELECT 1 FROM journal_entries r WHERE r.reverses '
        '= o.id)) BEGIN SELECT RAISE(ABORT, '
        "'journal: a live entry with this source, currency and memo exists'"
        '); END',
  ]) {
    await db.customStatement(s);
  }
}

/// Ids of live entries that already break the guard's key, in pairs
/// flattened and sorted. Read only.
Future<List<int>> journalGuardConflicts(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT DISTINCT a.id AS a, b.id AS b FROM journal_entries a '
        'JOIN journal_entries b ON b.source_kind = a.source_kind AND '
        'b.source_id = a.source_id AND b.memo = a.memo AND b.id > a.id '
        'JOIN postings pa ON pa.entry_id = a.id JOIN postings pb ON '
        'pb.entry_id = b.id AND pb.currency = pa.currency '
        'WHERE a.memo IS NOT NULL AND a.reverses IS NULL AND '
        'b.reverses IS NULL AND NOT EXISTS (SELECT 1 FROM journal_entries r '
        'WHERE r.reverses IN (a.id, b.id))',
      )
      .get();
  return {
    for (final r in rows) ...[r.read<int>('a'), r.read<int>('b')],
  }.toList()..sort();
}
