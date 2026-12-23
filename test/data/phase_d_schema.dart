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

// Version 103, Phase D second part: what takes a current file back to
// version 102.

/// Takes a current file back to version 102.
///
/// - D2 (DB-1, DB-28–30, D14): the triggers that keep each hand repayment's
///   money allocation in step, the allocations themselves (version 102
///   never wrote one), the debts' stated balances as observations and
///   their reconciliation items, and the loans' opening entries in the
///   journal (an older version knows no such source). `loan_payments` and
///   `debts.balance_minor` were never changed, so version 102 reads what
///   it always read.
final v103Downgrades = <String>[
  'DROP TRIGGER IF EXISTS loan_payments_allocation_insert',
  'DROP TRIGGER IF EXISTS loan_payments_allocation_update',
  'DROP TRIGGER IF EXISTS loan_payments_allocation_delete',
  'DROP TRIGGER IF EXISTS money_allocations_transaction_gone',
  'DROP TRIGGER IF EXISTS balance_observations_transaction_gone',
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
