// Version 102, Phase D (doc 20 §5, §6): what takes a current file back to
// version 101, for the upgrade tests (old_schema.dart). Each group of the
// step adds what it made; nothing older is touched.
import 'package:pesaclarity/src/data/database/integrity_triggers.dart'
    show checkpointTriggers, evidenceTriggers, version103Triggers;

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

// Version 103, Phase D second part: what takes a current file back to
// version 102.

/// Takes a current file back to version 102.
///
/// - D8 (DB-37, E5): the accounts' observations copied from the
///   checkpoint columns, and their triggers; the columns were never
///   changed.
/// - D1 (DB-41, A13, C1): `evidence`, made by version 103, and the
///   triggers that keep it in step. The five tables it folds were never
///   changed, so version 102 reads what it always read.
/// - D3 (DB-3, DB-5–7): the claims' triggers, and with them every
///   allocation (above). Each claim's own row was always written, and an
///   invoice payment set to `payment` from no kind reads the same in
///   version 102 (null was read as a payment).
/// - D2 (DB-1, DB-28–30, D14): the triggers that keep each hand repayment's
///   money allocation in step, the allocations themselves (version 102
///   never wrote one), the debts' stated balances as observations and
///   their reconciliation items, and the loans' opening entries in the
///   journal (an older version knows no such source). `loan_payments` and
///   `debts.balance_minor` were never changed, so version 102 reads what
///   it always read.
final v103Downgrades = <String>[
  for (final t in version103Triggers) 'DROP TRIGGER IF EXISTS $t',
  for (final t in evidenceTriggers) 'DROP TRIGGER IF EXISTS $t',
  for (final t in checkpointTriggers) 'DROP TRIGGER IF EXISTS $t',
  'UPDATE reconciliation_items SET to_observation_id = NULL WHERE '
      'to_observation_id IN (SELECT id FROM balance_observations WHERE '
      'account_id IS NOT NULL)',
  'DELETE FROM balance_observations WHERE account_id IS NOT NULL',
  'DROP TABLE IF EXISTS evidence',
  'DELETE FROM money_allocations',
  "DELETE FROM reconciliation_items WHERE subject_kind = 'debt'",
  'DELETE FROM balance_observations WHERE debt_id IS NOT NULL',
  'DELETE FROM postings WHERE entry_id IN (SELECT id FROM journal_entries '
      "WHERE source_kind = 'loanOpening' OR reverses IN (SELECT id FROM "
      "journal_entries WHERE source_kind = 'loanOpening'))",
  'DELETE FROM journal_entries WHERE reverses IN (SELECT id FROM '
      "journal_entries WHERE source_kind = 'loanOpening')",
  "DELETE FROM journal_entries WHERE source_kind = 'loanOpening'",
];
