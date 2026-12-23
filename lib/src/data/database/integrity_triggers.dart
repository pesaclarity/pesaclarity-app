import 'app_database.dart';

/// Version 100: rules the database itself keeps for the money tables
/// (DB review T1), which until then only Dart code kept.
///
/// Each is a trigger on new writes rather than a CHECK, a foreign key or a
/// unique index, so no table is rebuilt and no stored row is changed or
/// refused on upgrade: a file whose rows already break a rule keeps them as
/// they are ([integrityViolations] lists them), and only a write that
/// would break it again is refused. An update that leaves the column as it
/// was is never refused.
const integrityTriggerStatements = [
  // A journal entry is reversed at most once: a second reversal would
  // cancel it twice.
  'CREATE TRIGGER IF NOT EXISTS journal_entries_reversed_once '
      'BEFORE INSERT ON journal_entries WHEN NEW.reverses IS NOT NULL AND '
      'EXISTS (SELECT 1 FROM journal_entries WHERE reverses = NEW.reverses) '
      "BEGIN SELECT RAISE(ABORT, 'journal: this entry is already "
      "reversed'); END",
  'CREATE TRIGGER IF NOT EXISTS journal_entries_reversed_once_update '
      'BEFORE UPDATE OF reverses ON journal_entries WHEN NEW.reverses IS NOT '
      'NULL AND NEW.reverses IS NOT OLD.reverses AND EXISTS (SELECT 1 FROM '
      'journal_entries WHERE reverses = NEW.reverses AND id <> NEW.id) '
      "BEGIN SELECT RAISE(ABORT, 'journal: this entry is already "
      "reversed'); END",
  // Decision 0018: entries are never edited; a change posts a reversal.
  'CREATE TRIGGER IF NOT EXISTS postings_never_edited '
      'BEFORE UPDATE ON postings '
      "BEGIN SELECT RAISE(ABORT, 'journal: a posting is never edited; "
      "post a reversal'); END",
  // An amount is never negative: the direction says which way it moved.
  'CREATE TRIGGER IF NOT EXISTS transactions_amount_not_negative '
      'BEFORE INSERT ON transactions WHEN NEW.amount_minor < 0 '
      "BEGIN SELECT RAISE(ABORT, 'transactions: an amount is never "
      "negative'); END",
  'CREATE TRIGGER IF NOT EXISTS transactions_amount_not_negative_update '
      'BEFORE UPDATE OF amount_minor ON transactions WHEN NEW.amount_minor '
      '< 0 AND NEW.amount_minor IS NOT OLD.amount_minor '
      "BEGIN SELECT RAISE(ABORT, 'transactions: an amount is never "
      "negative'); END",
  // Money lent names a loan that exists.
  'CREATE TRIGGER IF NOT EXISTS transactions_lent_loan_exists '
      'BEFORE INSERT ON transactions WHEN NEW.lent_loan_id IS NOT NULL AND '
      'NOT EXISTS (SELECT 1 FROM lent_loans WHERE id = NEW.lent_loan_id) '
      "BEGIN SELECT RAISE(ABORT, 'transactions: no such lent loan'); END",
  'CREATE TRIGGER IF NOT EXISTS transactions_lent_loan_exists_update '
      'BEFORE UPDATE OF lent_loan_id ON transactions WHEN NEW.lent_loan_id '
      'IS NOT NULL AND NEW.lent_loan_id IS NOT OLD.lent_loan_id AND NOT '
      'EXISTS (SELECT 1 FROM lent_loans WHERE id = NEW.lent_loan_id) '
      "BEGIN SELECT RAISE(ABORT, 'transactions: no such lent loan'); END",
  // One row is the other side of an own transfer for one row only.
  'CREATE TRIGGER IF NOT EXISTS transactions_one_partner '
      'BEFORE INSERT ON transactions WHEN NEW.transfer_pair_id IS NOT NULL '
      'AND EXISTS (SELECT 1 FROM transactions WHERE transfer_pair_id = '
      "NEW.transfer_pair_id) BEGIN SELECT RAISE(ABORT, 'transactions: "
      "that transaction is already the other side of a transfer'); END",
  'CREATE TRIGGER IF NOT EXISTS transactions_one_partner_update '
      'BEFORE UPDATE OF transfer_pair_id ON transactions WHEN '
      'NEW.transfer_pair_id IS NOT NULL AND NEW.transfer_pair_id IS NOT '
      'OLD.transfer_pair_id AND EXISTS (SELECT 1 FROM transactions WHERE '
      'transfer_pair_id = NEW.transfer_pair_id AND id <> NEW.id) '
      "BEGIN SELECT RAISE(ABORT, 'transactions: that transaction is "
      "already the other side of a transfer'); END",
  // One transaction settles one quick record.
  'CREATE TRIGGER IF NOT EXISTS quick_records_one_per_transaction '
      'BEFORE INSERT ON quick_records WHEN NEW.transaction_id IS NOT NULL '
      'AND EXISTS (SELECT 1 FROM quick_records WHERE transaction_id = '
      "NEW.transaction_id) BEGIN SELECT RAISE(ABORT, 'quick_records: that "
      "transaction already settles a record'); END",
  'CREATE TRIGGER IF NOT EXISTS quick_records_one_per_transaction_update '
      'BEFORE UPDATE OF transaction_id ON quick_records WHEN '
      'NEW.transaction_id IS NOT NULL AND NEW.transaction_id IS NOT '
      'OLD.transaction_id AND EXISTS (SELECT 1 FROM quick_records WHERE '
      'transaction_id = NEW.transaction_id AND id <> NEW.id) '
      "BEGIN SELECT RAISE(ABORT, 'quick_records: that transaction already "
      "settles a record'); END",
  // A month is frozen with one Uncategorised row (P7): UNIQUE(month,
  // category_id) lets any number of NULL categories through.
  'CREATE TRIGGER IF NOT EXISTS budget_snapshots_one_uncategorised '
      'BEFORE INSERT ON budget_snapshots WHEN NEW.category_id IS NULL AND '
      'EXISTS (SELECT 1 FROM budget_snapshots WHERE month = NEW.month AND '
      "category_id IS NULL) BEGIN SELECT RAISE(ABORT, 'budget_snapshots: "
      "this month already has its Uncategorised row'); END",
  'CREATE TRIGGER IF NOT EXISTS budget_snapshots_one_uncategorised_update '
      'BEFORE UPDATE OF month, category_id ON budget_snapshots WHEN '
      'NEW.category_id IS NULL AND (NEW.month IS NOT OLD.month OR '
      'OLD.category_id IS NOT NULL) AND EXISTS (SELECT 1 FROM '
      'budget_snapshots WHERE month = NEW.month AND category_id IS NULL AND '
      "id <> NEW.id) BEGIN SELECT RAISE(ABORT, 'budget_snapshots: this "
      "month already has its Uncategorised row'); END",
  // A bill is marked paid once per due date (P8); an undone mark does not
  // count.
  'CREATE TRIGGER IF NOT EXISTS plan_payments_one_live_per_due '
      'BEFORE INSERT ON plan_payments WHEN NEW.undone_at IS NULL AND EXISTS '
      '(SELECT 1 FROM plan_payments WHERE recurring_id = NEW.recurring_id '
      'AND due_on = NEW.due_on AND undone_at IS NULL) BEGIN SELECT '
      "RAISE(ABORT, 'plan_payments: already marked paid for this due "
      "date'); END",
  'CREATE TRIGGER IF NOT EXISTS plan_payments_one_live_per_due_update '
      'BEFORE UPDATE OF recurring_id, due_on, undone_at ON plan_payments '
      'WHEN NEW.undone_at IS NULL AND (NEW.recurring_id IS NOT '
      'OLD.recurring_id OR NEW.due_on IS NOT OLD.due_on OR OLD.undone_at IS '
      'NOT NULL) AND EXISTS (SELECT 1 FROM plan_payments WHERE recurring_id '
      '= NEW.recurring_id AND due_on = NEW.due_on AND undone_at IS NULL AND '
      "id <> NEW.id) BEGIN SELECT RAISE(ABORT, 'plan_payments: already "
      "marked paid for this due date'); END",
  // A transaction is matched to one live plan payment (P8): the bill and
  // the transaction never both count, nor one transaction for two bills.
  'CREATE TRIGGER IF NOT EXISTS plan_payments_one_per_transaction '
      'BEFORE INSERT ON plan_payments WHEN NEW.matched_transaction_id IS NOT '
      'NULL AND NEW.undone_at IS NULL AND EXISTS (SELECT 1 FROM '
      'plan_payments WHERE matched_transaction_id = '
      'NEW.matched_transaction_id AND undone_at IS NULL) BEGIN SELECT '
      "RAISE(ABORT, 'plan_payments: that transaction is already matched to "
      "a payment'); END",
  'CREATE TRIGGER IF NOT EXISTS plan_payments_one_per_transaction_update '
      'BEFORE UPDATE OF matched_transaction_id, undone_at ON plan_payments '
      'WHEN NEW.matched_transaction_id IS NOT NULL AND NEW.undone_at IS NULL '
      'AND (NEW.matched_transaction_id IS NOT OLD.matched_transaction_id OR '
      'OLD.undone_at IS NOT NULL) AND EXISTS (SELECT 1 FROM plan_payments '
      'WHERE matched_transaction_id = NEW.matched_transaction_id AND '
      'undone_at IS NULL AND id <> NEW.id) BEGIN SELECT RAISE(ABORT, '
      "'plan_payments: that transaction is already matched to a payment'); "
      'END',
  // A payment is matched to a transaction that exists when it is matched.
  // One whose transaction is deleted later stays as it is and reads as
  // waiting (PlanPaymentsRepository).
  'CREATE TRIGGER IF NOT EXISTS plan_payments_match_exists '
      "BEFORE INSERT ON plan_payments WHEN NEW.status = 'matched' AND NOT "
      'EXISTS (SELECT 1 FROM transactions WHERE id = '
      'NEW.matched_transaction_id) BEGIN SELECT RAISE(ABORT, '
      "'plan_payments: no such transaction to match'); END",
  'CREATE TRIGGER IF NOT EXISTS plan_payments_match_exists_update '
      'BEFORE UPDATE OF status, matched_transaction_id ON plan_payments '
      "WHEN NEW.status = 'matched' AND (NEW.status IS NOT OLD.status OR "
      'NEW.matched_transaction_id IS NOT OLD.matched_transaction_id) AND '
      'NOT EXISTS (SELECT 1 FROM transactions WHERE id = '
      'NEW.matched_transaction_id) BEGIN SELECT RAISE(ABORT, '
      "'plan_payments: no such transaction to match'); END",
];

/// Indexes behind the rules: plain, never unique, so a file holding
/// duplicates from before still opens.
const integrityIndexStatements = [
  'CREATE INDEX IF NOT EXISTS plan_payments_live_due ON plan_payments '
      '(recurring_id, due_on) WHERE undone_at IS NULL',
  'CREATE INDEX IF NOT EXISTS plan_payments_matched ON plan_payments '
      '(matched_transaction_id) WHERE matched_transaction_id IS NOT NULL',
];

/// The names of [integrityIndexStatements], for downgrades in tests.
const integrityIndexes = ['plan_payments_live_due', 'plan_payments_matched'];

/// Moves the quick record settled by a copy (?2) to the row kept (?1), only
/// when the row kept settles none: one payment settles one record. A record
/// left behind waits again once the copy goes (its link is set to null).
const moveQuickRecordSql =
    'UPDATE quick_records SET transaction_id = ?1 '
    'WHERE transaction_id = ?2 AND id = (SELECT MIN(id) FROM quick_records '
    'WHERE transaction_id = ?2) AND NOT EXISTS (SELECT 1 FROM quick_records '
    'WHERE transaction_id = ?1)';

/// The triggers' names, for upgrade checks and downgrades in tests.
const integrityTriggers = [
  'journal_entries_reversed_once',
  'journal_entries_reversed_once_update',
  'postings_never_edited',
  'transactions_amount_not_negative',
  'transactions_amount_not_negative_update',
  'transactions_lent_loan_exists',
  'transactions_lent_loan_exists_update',
  'transactions_one_partner',
  'transactions_one_partner_update',
  'quick_records_one_per_transaction',
  'quick_records_one_per_transaction_update',
  'budget_snapshots_one_uncategorised',
  'budget_snapshots_one_uncategorised_update',
  'plan_payments_one_live_per_due',
  'plan_payments_one_live_per_due_update',
  'plan_payments_one_per_transaction',
  'plan_payments_one_per_transaction_update',
  'plan_payments_match_exists',
  'plan_payments_match_exists_update',
];

/// Makes the triggers of [integrityTriggerStatements] and the indexes of
/// [integrityIndexStatements]. Safe to run again.
Future<void> createIntegrityTriggers(AppDatabase db) async {
  for (final s in [
    ...integrityIndexStatements,
    ...integrityTriggerStatements,
  ]) {
    await db.customStatement(s);
  }
}

/// Rows that break one of version 100's rules, by rule: stored before the
/// rule, kept as they are, never rewritten, for a data check to show. Read
/// only.
Future<Map<String, List<int>>> integrityViolations(AppDatabase db) async {
  Future<List<int>> ids(String sql) async => [
    for (final row in await db.customSelect(sql).get()) row.read<int>('id'),
  ];
  final found = {
    'journal_entries_reversed_once': await ids(
      'SELECT id FROM journal_entries WHERE reverses IN (SELECT reverses '
      'FROM journal_entries WHERE reverses IS NOT NULL GROUP BY reverses '
      'HAVING COUNT(*) > 1) ORDER BY id',
    ),
    'transactions_amount_not_negative': await ids(
      'SELECT id FROM transactions WHERE amount_minor < 0 ORDER BY id',
    ),
    'transactions_lent_loan_exists': await ids(
      'SELECT id FROM transactions WHERE lent_loan_id IS NOT NULL AND '
      'lent_loan_id NOT IN (SELECT id FROM lent_loans) ORDER BY id',
    ),
    'transactions_one_partner': await ids(
      'SELECT id FROM transactions WHERE transfer_pair_id IN (SELECT '
      'transfer_pair_id FROM transactions WHERE transfer_pair_id IS NOT '
      'NULL GROUP BY transfer_pair_id HAVING COUNT(*) > 1) ORDER BY id',
    ),
    'quick_records_one_per_transaction': await ids(
      'SELECT id FROM quick_records WHERE transaction_id IN (SELECT '
      'transaction_id FROM quick_records WHERE transaction_id IS NOT NULL '
      'GROUP BY transaction_id HAVING COUNT(*) > 1) ORDER BY id',
    ),
    'budget_snapshots_one_uncategorised': await ids(
      'SELECT id FROM budget_snapshots WHERE category_id IS NULL AND month '
      'IN (SELECT month FROM budget_snapshots WHERE category_id IS NULL '
      'GROUP BY month HAVING COUNT(*) > 1) ORDER BY id',
    ),
    'plan_payments_one_live_per_due': await ids(
      'SELECT p.id FROM plan_payments p WHERE p.undone_at IS NULL AND '
      'EXISTS (SELECT 1 FROM plan_payments o WHERE o.recurring_id = '
      'p.recurring_id AND o.due_on = p.due_on AND o.undone_at IS NULL AND '
      'o.id <> p.id) ORDER BY p.id',
    ),
    'plan_payments_one_per_transaction': await ids(
      'SELECT p.id FROM plan_payments p WHERE p.undone_at IS NULL AND '
      'p.matched_transaction_id IS NOT NULL AND EXISTS (SELECT 1 FROM '
      'plan_payments o WHERE o.matched_transaction_id = '
      'p.matched_transaction_id AND o.undone_at IS NULL AND o.id <> p.id) '
      'ORDER BY p.id',
    ),
    // Matched to a transaction that is gone: read as waiting, never
    // rewritten.
    'plan_payments_match_exists': await ids(
      "SELECT id FROM plan_payments WHERE status = 'matched' AND NOT EXISTS "
      '(SELECT 1 FROM transactions t WHERE t.id = '
      'plan_payments.matched_transaction_id) ORDER BY id',
    ),
  };
  return {
    for (final MapEntry(:key, :value) in found.entries)
      if (value.isNotEmpty) key: value,
  };
}
