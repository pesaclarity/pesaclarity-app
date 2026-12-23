// Version 102, Phase D (doc 20 §5, §6): what takes a current file back to
// version 101, for the upgrade tests (old_schema.dart). Each group of the
// step adds what it made; nothing older is touched.

/// Takes a current file back to version 101.
///
/// - D6 (DB-31) adds rows only (journal entries in the open month), which
///   an older version reads as it reads any entry: nothing to undo.
/// - D4 (DB-42, DB-43, C7): the tables the settings' money facts moved
///   to. The settings themselves were never removed, and are still
///   written, so version 101 reads what it always read.
/// - D5 (DB-25): the savings pockets' reconciliation items. Version 101
///   made the table but never wrote to it.
final v102Downgrades = <String>[
  "DELETE FROM reconciliation_items WHERE subject_kind = 'savings_pocket'",
  'DROP INDEX IF EXISTS dated_rates_key',
  'DROP TABLE IF EXISTS dated_rates',
  'DROP TABLE IF EXISTS own_rates',
  'DROP TABLE IF EXISTS own_move_answers',
  'DROP TABLE IF EXISTS carried_arrears',
  'DROP TABLE IF EXISTS kept_aside_goals',
  'DROP TABLE IF EXISTS dismissed_matches',
];
