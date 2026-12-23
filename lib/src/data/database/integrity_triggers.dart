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
];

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
];

/// Makes the triggers of [integrityTriggerStatements]. Safe to run again.
Future<void> createIntegrityTriggers(AppDatabase db) async {
  for (final s in integrityTriggerStatements) {
    await db.customStatement(s);
  }
}

/// Rows stored before version 100 that break one of its rules, by rule:
/// kept as they are, never rewritten, for a data check to show. Read only.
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
  };
  return {
    for (final MapEntry(:key, :value) in found.entries)
      if (value.isNotEmpty) key: value,
  };
}
