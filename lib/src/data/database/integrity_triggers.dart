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

/// Rows that break one of version 100's or 101's rules, by rule: stored
/// before the rule, kept as they are, never rewritten, for a data check to
/// show. Read only. (A journal entry is never edited, so no stored row can
/// break that rule.)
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
    // Version 101's rules.
    for (final table in ['invoice_payments', 'client_credits'])
      '${table}_one_live_reversal': await ids(
        'SELECT r.id FROM $table r WHERE r.reverses_id IS NOT NULL AND NOT '
        'EXISTS (SELECT 1 FROM $table x WHERE x.reverses_id = r.id) AND '
        'EXISTS (SELECT 1 FROM $table o WHERE o.reverses_id = r.reverses_id '
        'AND o.id <> r.id AND NOT EXISTS (SELECT 1 FROM $table y WHERE '
        'y.reverses_id = o.id)) ORDER BY r.id',
      ),
    'transactions_pair_symmetric': await ids(
      'SELECT a.id FROM transactions a LEFT JOIN transactions b ON b.id = '
      'a.transfer_pair_id WHERE a.transfer_pair_id IS NOT NULL AND (b.id IS '
      'NULL OR b.id = a.id OR b.transfer_pair_id IS NOT a.id) ORDER BY a.id',
    ),
    'loan_payments_transaction_on_loan': await ids(
      'SELECT lp.id FROM loan_payments lp WHERE lp.transaction_id IS NOT '
      'NULL AND NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = '
      "lp.transaction_id AND ${_onLoan('t', 'lp')}) ORDER BY lp.id",
    ),
    'quick_records_lent_loan_exists': await ids(
      'SELECT q.id FROM quick_records q WHERE q.lent_loan_id IS NOT NULL '
      'AND NOT EXISTS (SELECT 1 FROM lent_loans l WHERE l.id = '
      'q.lent_loan_id) ORDER BY q.id',
    ),
    'loan_payments_one_per_transaction': await ids(
      'SELECT id FROM loan_payments WHERE transaction_id IN (SELECT '
      'transaction_id FROM loan_payments WHERE transaction_id IS NOT NULL '
      'GROUP BY transaction_id HAVING COUNT(*) > 1) ORDER BY id',
    ),
  };
  return {
    for (final MapEntry(:key, :value) in found.entries)
      if (value.isNotEmpty) key: value,
  };
}

/// Whether transaction `t` carries a payment on the loan of hand record
/// `lp`: money out on the same debt, or money in on the same loan the
/// person lent.
/// Never null, so `NOT` of it is never null either.
String _onLoan(String t, String lp) =>
    '(($lp.debt_id IS NOT NULL AND $t.debt_id IS $lp.debt_id AND '
    "$t.direction = 'outflow') OR ($lp.lent_loan_id IS NOT NULL AND "
    "$t.lent_loan_id IS $lp.lent_loan_id AND $t.direction = 'inflow'))";

/// Whether transaction `t` and hand record `lp` are the same payment by the
/// rule the Debts register has merged them by (D9): the same loan, the same
/// amount, on the same local day.
String _sameDay(String t, String lp) =>
    '${_onLoan(t, lp)} AND $t.amount_minor = $lp.amount_minor AND '
    "date($t.occurred_at, 'unixepoch', 'localtime') = "
    "date($lp.paid_on, 'unixepoch', 'localtime')";

/// No hand record is linked to transaction `t` yet.
String _free(String t) =>
    'NOT EXISTS (SELECT 1 FROM loan_payments x WHERE x.transaction_id = '
    '$t.id)';

/// Version 101 (DB-1, DB-2): links each hand repayment kept so far to the
/// transaction that carried it, only where exactly one transaction could be
/// its and that transaction could be no other hand record's. Ambiguous ones
/// stay apart, for the person to link ([handRepaymentLinkSuggestions]).
final backfillHandRepaymentLinksSql =
    'UPDATE loan_payments SET transaction_id = (SELECT t.id FROM '
    'transactions t WHERE ${_sameDay('t', 'loan_payments')}) '
    'WHERE transaction_id IS NULL AND (SELECT COUNT(*) FROM transactions t '
    "WHERE ${_sameDay('t', 'loan_payments')}) = 1 AND NOT EXISTS (SELECT 1 "
    'FROM transactions t JOIN loan_payments o ON o.id <> loan_payments.id '
    "AND o.transaction_id IS NULL AND ${_sameDay('t', 'o')} WHERE "
    "${_sameDay('t', 'loan_payments')}) AND NOT EXISTS (SELECT 1 FROM "
    'transactions t JOIN loan_payments o ON o.transaction_id = t.id WHERE '
    "${_sameDay('t', 'loan_payments')})";

/// The interest part typed on a linked hand record of a debt, moved to its
/// transaction when that has none, so the person's split is counted once.
/// [where] narrows the transactions.
String _moveInterest(String where) =>
    'UPDATE transactions SET interest_part_minor = (SELECT '
    'lp.interest_part_minor FROM loan_payments lp WHERE lp.transaction_id = '
    'transactions.id) WHERE $where AND interest_part_minor IS NULL AND '
    'EXISTS (SELECT 1 FROM loan_payments lp WHERE lp.transaction_id = '
    'transactions.id AND lp.debt_id IS NOT NULL AND lp.interest_part_minor '
    'BETWEEN 1 AND transactions.amount_minor)';

/// [_moveInterest] for every linked transaction, after the backfill.
final moveHandInterestToLinkedSql = _moveInterest('1');

/// Links hand record `lp` (in a trigger, `NEW`) to the one free
/// transaction that is the same payment, unless another free hand record
/// could be its too.
String _linkHand(String lp) =>
    'UPDATE loan_payments SET transaction_id = (SELECT t.id FROM '
    "transactions t WHERE ${_sameDay('t', lp)} AND ${_free('t')}) WHERE "
    'id = $lp.id AND transaction_id IS NULL AND (SELECT COUNT(*) FROM '
    "transactions t WHERE ${_sameDay('t', lp)} AND ${_free('t')}) = 1 AND "
    'NOT EXISTS (SELECT 1 FROM transactions t JOIN loan_payments o ON o.id '
    "<> $lp.id AND o.transaction_id IS NULL AND ${_sameDay('t', 'o')} "
    "WHERE ${_sameDay('t', lp)} AND ${_free('t')});";

/// Links transaction `t` (in a trigger, `NEW`) to the one free hand record
/// that is the same payment, unless another free transaction could be its
/// too.
String _linkTransaction(String t) =>
    'UPDATE loan_payments SET transaction_id = $t.id WHERE transaction_id '
    "IS NULL AND ${_sameDay(t, 'loan_payments')} AND ${_free(t)} AND "
    '(SELECT COUNT(*) FROM loan_payments o WHERE o.transaction_id IS NULL '
    "AND ${_sameDay(t, 'o')}) = 1 AND NOT EXISTS (SELECT 1 FROM "
    "transactions o WHERE o.id <> $t.id AND ${_sameDay('o', 'loan_payments')} "
    "AND ${_free('o')});";

/// Version 101: more rules the money tables keep themselves (DB-10, DB-36,
/// DB-1, DB-2), and the rules of the tables version 101 adds. As with
/// [integrityTriggerStatements], each acts on new writes only: a row
/// stored before that breaks one stays as it is and is listed by
/// [integrityViolations].
final version101TriggerStatements = [
  // Decision 0018: a journal entry is never edited; a change posts a
  // reversal. Only the money account an entry belongs to is filled in
  // later (`JournalRepository.tagAccounts`).
  'CREATE TRIGGER IF NOT EXISTS journal_entries_never_edited '
      'BEFORE UPDATE OF id, occurred_at, source_kind, source_id, memo, '
      'reason, reverses, recorded_at ON journal_entries WHEN NEW.id IS NOT '
      'OLD.id OR NEW.occurred_at IS NOT OLD.occurred_at OR NEW.source_kind '
      'IS NOT OLD.source_kind OR NEW.source_id IS NOT OLD.source_id OR '
      'NEW.memo IS NOT OLD.memo OR NEW.reason IS NOT OLD.reason OR '
      'NEW.reverses IS NOT OLD.reverses OR NEW.recorded_at IS NOT '
      "OLD.recorded_at BEGIN SELECT RAISE(ABORT, 'journal: an entry is "
      "never edited; post a reversal'); END",
  // A payment or credit is undone by one live reversal (DB-6, DB-11): a
  // second would take it off twice. A reversal that was itself reversed
  // no longer counts.
  for (final table in ['invoice_payments', 'client_credits']) ...[
    'CREATE TRIGGER IF NOT EXISTS ${table}_one_live_reversal '
        'BEFORE INSERT ON $table WHEN NEW.reverses_id IS NOT NULL AND EXISTS '
        '(SELECT 1 FROM $table r WHERE r.reverses_id = NEW.reverses_id AND '
        'NOT EXISTS (SELECT 1 FROM $table x WHERE x.reverses_id = r.id)) '
        "BEGIN SELECT RAISE(ABORT, '$table: already reversed'); END",
    'CREATE TRIGGER IF NOT EXISTS ${table}_one_live_reversal_update '
        'BEFORE UPDATE OF reverses_id ON $table WHEN NEW.reverses_id IS NOT '
        'NULL AND NEW.reverses_id IS NOT OLD.reverses_id AND EXISTS (SELECT '
        '1 FROM $table r WHERE r.reverses_id = NEW.reverses_id AND r.id <> '
        'NEW.id AND NOT EXISTS (SELECT 1 FROM $table x WHERE x.reverses_id = '
        "r.id)) BEGIN SELECT RAISE(ABORT, '$table: already reversed'); END",
  ],
  // An own transfer pairs two transactions with each other (DB-10): A is
  // paired with B only while B is paired with nothing or with A, and never
  // with itself. Pairing writes one side, then the other.
  // A row copied in (a restore, a rebuild) may name a partner that comes
  // after it; the partner then has to point back when it comes.
  'CREATE TRIGGER IF NOT EXISTS transactions_pair_symmetric '
      'BEFORE INSERT ON transactions WHEN NEW.transfer_pair_id IS NOT NULL '
      'AND (NEW.transfer_pair_id IS NEW.id OR EXISTS (SELECT 1 FROM '
      'transactions p WHERE p.id = NEW.transfer_pair_id AND '
      'p.transfer_pair_id IS NOT NULL AND p.transfer_pair_id IS NOT '
      "NEW.id)) BEGIN SELECT RAISE(ABORT, 'transactions: a transfer pairs "
      "two transactions with each other'); END",
  'CREATE TRIGGER IF NOT EXISTS transactions_pair_symmetric_update '
      'BEFORE UPDATE OF transfer_pair_id ON transactions WHEN '
      'NEW.transfer_pair_id IS NOT NULL AND NEW.transfer_pair_id IS NOT '
      'OLD.transfer_pair_id AND (NEW.transfer_pair_id = NEW.id OR NOT '
      'EXISTS (SELECT 1 FROM transactions p WHERE p.id = '
      'NEW.transfer_pair_id AND (p.transfer_pair_id IS NULL OR '
      'p.transfer_pair_id = NEW.id))) BEGIN SELECT RAISE(ABORT, '
      "'transactions: a transfer pairs two transactions with each other'); "
      'END',
  // A hand repayment names a transaction that exists and carries a
  // payment on the same loan (the foreign key, kept by trigger so no
  // table is rebuilt), and one transaction one hand record at most.
  'CREATE TRIGGER IF NOT EXISTS loan_payments_transaction_on_loan '
      'BEFORE INSERT ON loan_payments WHEN NEW.transaction_id IS NOT NULL '
      'AND NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = '
      "NEW.transaction_id AND ${_onLoan('t', 'NEW')}) BEGIN SELECT "
      "RAISE(ABORT, 'loan_payments: no such payment on this loan'); END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_transaction_on_loan_update '
      'BEFORE UPDATE OF transaction_id, debt_id, lent_loan_id ON '
      'loan_payments WHEN NEW.transaction_id IS NOT NULL AND '
      '(NEW.transaction_id IS NOT OLD.transaction_id OR NEW.debt_id IS NOT '
      'OLD.debt_id OR NEW.lent_loan_id IS NOT OLD.lent_loan_id) AND NOT '
      'EXISTS (SELECT 1 FROM transactions t WHERE t.id = NEW.transaction_id '
      "AND ${_onLoan('t', 'NEW')}) BEGIN SELECT RAISE(ABORT, "
      "'loan_payments: no such payment on this loan'); END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_one_per_transaction '
      'BEFORE INSERT ON loan_payments WHEN NEW.transaction_id IS NOT NULL '
      'AND EXISTS (SELECT 1 FROM loan_payments WHERE transaction_id = '
      "NEW.transaction_id) BEGIN SELECT RAISE(ABORT, 'loan_payments: that "
      "transaction is already linked to a payment'); END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_one_per_transaction_update '
      'BEFORE UPDATE OF transaction_id ON loan_payments WHEN '
      'NEW.transaction_id IS NOT NULL AND NEW.transaction_id IS NOT '
      'OLD.transaction_id AND EXISTS (SELECT 1 FROM loan_payments WHERE '
      'transaction_id = NEW.transaction_id AND id <> NEW.id) BEGIN SELECT '
      "RAISE(ABORT, 'loan_payments: that transaction is already linked to "
      "a payment'); END",
  // A link follows its transaction: gone, or no longer on that loan, and
  // the hand record counts on its own again. Then the transaction takes
  // the one free hand record that is the same payment (D9: the same loan,
  // amount and local day), with the interest part typed on it.
  // A Got paid names a loan that exists (DB-33; the foreign key, kept by
  // trigger so no table is rebuilt), and lets go of it when it goes.
  'CREATE TRIGGER IF NOT EXISTS quick_records_lent_loan_exists '
      'BEFORE INSERT ON quick_records WHEN NEW.lent_loan_id IS NOT NULL AND '
      'NOT EXISTS (SELECT 1 FROM lent_loans l WHERE l.id = NEW.lent_loan_id) '
      "BEGIN SELECT RAISE(ABORT, 'quick_records: no such loan'); END",
  'CREATE TRIGGER IF NOT EXISTS quick_records_lent_loan_exists_update '
      'BEFORE UPDATE OF lent_loan_id ON quick_records WHEN NEW.lent_loan_id '
      'IS NOT NULL AND NOT EXISTS (SELECT 1 FROM lent_loans l WHERE l.id = '
      "NEW.lent_loan_id) BEGIN SELECT RAISE(ABORT, 'quick_records: no such "
      "loan'); END",
  'CREATE TRIGGER IF NOT EXISTS quick_records_lent_loan_gone '
      'AFTER DELETE ON lent_loans BEGIN UPDATE quick_records SET '
      'lent_loan_id = NULL WHERE lent_loan_id = OLD.id; END',
  'CREATE TRIGGER IF NOT EXISTS loan_payments_link_transaction_gone '
      'AFTER DELETE ON transactions BEGIN UPDATE loan_payments SET '
      'transaction_id = NULL WHERE transaction_id = OLD.id; END',
  'CREATE TRIGGER IF NOT EXISTS loan_payments_link_transaction_insert '
      'AFTER INSERT ON transactions WHEN (NEW.debt_id IS NOT NULL AND '
      "NEW.direction = 'outflow') OR (NEW.lent_loan_id IS NOT NULL AND "
      "NEW.direction = 'inflow') BEGIN ${_linkTransaction('NEW')} "
      "${_moveInterest('id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_link_transaction_update '
      'AFTER UPDATE OF debt_id, lent_loan_id, direction, amount_minor, '
      'occurred_at ON transactions BEGIN UPDATE loan_payments SET '
      'transaction_id = NULL WHERE transaction_id = NEW.id AND NOT '
      "${_onLoan('NEW', 'loan_payments')}; ${_linkTransaction('NEW')} "
      "${_moveInterest('id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_link_hand_insert '
      'AFTER INSERT ON loan_payments WHEN NEW.transaction_id IS NULL BEGIN '
      "${_linkHand('NEW')} ${_moveInterest('id = (SELECT transaction_id '
      'FROM loan_payments WHERE id = NEW.id)')}; END",
  // Money allocations (doc 20 §5): an allocation is never edited, only
  // undone once; a transaction's live allocations stay within it and in
  // its currency.
  'CREATE TRIGGER IF NOT EXISTS money_allocations_never_edited '
      'BEFORE UPDATE ON money_allocations WHEN NEW.id IS NOT OLD.id OR '
      'NEW.event_key IS NOT OLD.event_key OR NEW.transaction_id IS NOT '
      'OLD.transaction_id OR NEW.target_kind IS NOT OLD.target_kind OR '
      'NEW.target_id IS NOT OLD.target_id OR NEW.amount_minor IS NOT '
      'OLD.amount_minor OR NEW.currency IS NOT OLD.currency OR '
      'NEW.request_id IS NOT OLD.request_id OR NEW.created_at IS NOT '
      'OLD.created_at OR (OLD.undone_at IS NOT NULL AND NEW.undone_at IS '
      "NOT OLD.undone_at) BEGIN SELECT RAISE(ABORT, 'money_allocations: an "
      "allocation is never edited; undo it and allocate again'); END",
  'CREATE TRIGGER IF NOT EXISTS money_allocations_within_transaction '
      'BEFORE INSERT ON money_allocations WHEN NEW.transaction_id IS NOT '
      'NULL AND (NOT EXISTS (SELECT 1 FROM transactions t WHERE t.id = '
      'NEW.transaction_id AND t.currency = NEW.currency) OR (NEW.undone_at '
      'IS NULL AND (SELECT COALESCE(SUM(a.amount_minor), 0) FROM '
      'money_allocations a WHERE a.transaction_id = NEW.transaction_id AND '
      'a.undone_at IS NULL) + NEW.amount_minor > (SELECT t.amount_minor '
      'FROM transactions t WHERE t.id = NEW.transaction_id))) BEGIN SELECT '
      "RAISE(ABORT, 'money_allocations: more than the transaction, or in "
      "another currency'); END",
  // Money in transit leaves in an outflow and is settled by an inflow.
  'CREATE TRIGGER IF NOT EXISTS pending_settlements_outflow '
      'BEFORE INSERT ON pending_settlements WHEN NOT EXISTS (SELECT 1 FROM '
      'transactions t WHERE t.id = NEW.outflow_id AND t.direction = '
      "'outflow') BEGIN SELECT RAISE(ABORT, 'pending_settlements: no such "
      "outflow'); END",
  for (final when in ['INSERT', 'UPDATE OF settled_by_id'])
    'CREATE TRIGGER IF NOT EXISTS pending_settlements_settled_by_inflow'
        '${when == 'INSERT' ? '' : '_update'} BEFORE $when ON '
        'pending_settlements WHEN NEW.settled_by_id IS NOT NULL AND NOT '
        'EXISTS (SELECT 1 FROM transactions t WHERE t.id = NEW.settled_by_id '
        "AND t.direction = 'inflow') BEGIN SELECT RAISE(ABORT, "
        "'pending_settlements: settled by no such inflow'); END",
];

/// Indexes of version 101. The unique one is on a table version 101
/// creates empty, so no stored row can break it.
const version101IndexStatements = [
  'CREATE INDEX IF NOT EXISTS loan_payments_transaction ON loan_payments '
      '(transaction_id) WHERE transaction_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS invoice_payments_reverses_live ON '
      'invoice_payments (reverses_id) WHERE reverses_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS client_credits_reverses ON client_credits '
      '(reverses_id) WHERE reverses_id IS NOT NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS money_allocations_live_target ON '
      'money_allocations (event_key, target_kind, target_id) WHERE '
      'undone_at IS NULL',
];

/// The names of [version101IndexStatements], for downgrades in tests.
const version101Indexes = [
  'loan_payments_transaction',
  'invoice_payments_reverses_live',
  'client_credits_reverses',
  'money_allocations_live_target',
];

/// The names of [version101TriggerStatements].
const version101Triggers = [
  'journal_entries_never_edited',
  'invoice_payments_one_live_reversal',
  'invoice_payments_one_live_reversal_update',
  'client_credits_one_live_reversal',
  'client_credits_one_live_reversal_update',
  'transactions_pair_symmetric',
  'transactions_pair_symmetric_update',
  'loan_payments_transaction_on_loan',
  'loan_payments_transaction_on_loan_update',
  'loan_payments_one_per_transaction',
  'loan_payments_one_per_transaction_update',
  'quick_records_lent_loan_exists',
  'quick_records_lent_loan_exists_update',
  'quick_records_lent_loan_gone',
  'loan_payments_link_transaction_gone',
  'loan_payments_link_transaction_insert',
  'loan_payments_link_transaction_update',
  'loan_payments_link_hand_insert',
  'money_allocations_never_edited',
  'money_allocations_within_transaction',
  'pending_settlements_outflow',
  'pending_settlements_settled_by_inflow',
  'pending_settlements_settled_by_inflow_update',
];

/// Makes the triggers of [version101TriggerStatements] and the indexes of
/// [version101IndexStatements]. Safe to run again.
Future<void> createVersion101Triggers(AppDatabase db) async {
  for (final s in [
    ...version101IndexStatements,
    ...version101TriggerStatements,
  ]) {
    await db.customStatement(s);
  }
}

// ---------------------------------------------------------------------------
// Version 103, Phase D2 (DB-1, DB-28–30, doc 20 §5): each loan repayment
// recorded by hand is a money allocation, kept in step with `loan_payments`
// by the database itself so every write path (the app, a restore, a shared
// change) keeps both. `loan_payments` stays as it is and is still written.

/// Now, as the database stores times (whole seconds since 1970, UTC).
const _now = "CAST(strftime('%s', 'now') AS INTEGER)";

/// Allocates each hand record that [where] picks (`lp`) and that has no live
/// allocation: to the transaction that carried it when linked
/// (`transaction:<id>`, in that transaction's currency, only while it fits
/// within the transaction's live allocations), else to money from outside
/// the app (`outside:loan_payment:<id>`, in its loan's currency). Safe to
/// run again: a record already allocated is skipped.
String allocateLoanPaymentsSql(String where) =>
    'INSERT INTO money_allocations (event_key, transaction_id, target_kind, '
    'target_id, amount_minor, currency, request_id, created_at) SELECT CASE '
    "WHEN t.id IS NOT NULL THEN 'transaction:' || t.id ELSE "
    "'outside:loan_payment:' || lp.id END, t.id, 'loan_payment', lp.id, "
    "lp.amount_minor, COALESCE(t.currency, d.currency, l.currency, 'KES'), "
    'NULL, $_now FROM loan_payments lp LEFT JOIN transactions t ON t.id = '
    'lp.transaction_id LEFT JOIN debts d ON d.id = lp.debt_id LEFT JOIN '
    'lent_loans l ON l.id = lp.lent_loan_id WHERE ($where) AND '
    'lp.amount_minor > 0 AND NOT EXISTS (SELECT 1 FROM money_allocations a '
    "WHERE a.target_kind = 'loan_payment' AND a.target_id = lp.id AND "
    'a.undone_at IS NULL) AND (t.id IS NULL OR (SELECT '
    'COALESCE(SUM(a.amount_minor), 0) FROM money_allocations a WHERE '
    'a.transaction_id = t.id AND a.undone_at IS NULL) + lp.amount_minor <= '
    't.amount_minor) ORDER BY lp.id';

/// Undoes the live allocation of hand record [id] (an SQL expression).
String _undoLoanPayment(String id) =>
    'UPDATE money_allocations SET undone_at = $_now WHERE target_kind = '
    "'loan_payment' AND target_id = $id AND undone_at IS NULL;";

final version103TriggerStatements = [
  'CREATE TRIGGER IF NOT EXISTS loan_payments_allocation_insert AFTER '
      'INSERT ON loan_payments BEGIN '
      "${allocateLoanPaymentsSql('lp.id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_allocation_update AFTER '
      'UPDATE OF transaction_id, amount_minor, debt_id, lent_loan_id ON '
      'loan_payments WHEN NEW.transaction_id IS NOT OLD.transaction_id OR '
      'NEW.amount_minor IS NOT OLD.amount_minor OR NEW.debt_id IS NOT '
      'OLD.debt_id OR NEW.lent_loan_id IS NOT OLD.lent_loan_id BEGIN '
      "${_undoLoanPayment('NEW.id')} "
      "${allocateLoanPaymentsSql('lp.id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS loan_payments_allocation_delete AFTER '
      'DELETE ON loan_payments BEGIN ${_undoLoanPayment('OLD.id')} END',
  // An allocation outlives the transaction it named, undone: its copy keeps
  // what was allocated (by its event key) without the key to a transaction
  // that is gone, which the database would refuse.
  'CREATE TRIGGER IF NOT EXISTS money_allocations_transaction_gone BEFORE '
      'DELETE ON transactions WHEN EXISTS (SELECT 1 FROM money_allocations '
      'WHERE transaction_id = OLD.id) BEGIN INSERT INTO money_allocations '
      '(event_key, transaction_id, target_kind, target_id, amount_minor, '
      'currency, request_id, created_at, undone_at) SELECT event_key, NULL, '
      'target_kind, target_id, amount_minor, currency, NULL, created_at, '
      'COALESCE(undone_at, $_now) FROM money_allocations WHERE '
      'transaction_id = OLD.id ORDER BY id; DELETE FROM money_allocations '
      'WHERE transaction_id = OLD.id; END',
  // A balance printed on a message goes with its message, as the message's
  // own columns do: the observation is evidence of that message only. An
  // item that ended at it keeps its amount and lets go of it.
  'CREATE TRIGGER IF NOT EXISTS balance_observations_transaction_gone '
      'BEFORE DELETE ON transactions WHEN EXISTS (SELECT 1 FROM '
      'balance_observations WHERE transaction_id = OLD.id) BEGIN UPDATE '
      'reconciliation_items SET to_observation_id = NULL WHERE '
      'to_observation_id IN (SELECT id FROM balance_observations WHERE '
      'transaction_id = OLD.id); DELETE FROM balance_observations WHERE '
      'transaction_id = OLD.id; END',
];

/// A record that claims money from a transaction (D3, DB-3, DB-5–7): its
/// table, the allocation's target kind and id, the amount it claims and
/// the currency it claims in (null: the transaction's own), and when it is
/// live. Each claims through one live money allocation.
typedef ClaimTable = ({
  String table,
  String kind,
  String target,
  String amount,
  String? currency,
  String live,
});

/// The claims version 103 allocates, in the order the step takes them.
/// A receipt outside an invoice claims on its first time entry, the only
/// kind of target the allocations know for it; with no entry yet it is
/// not allocated (and counts from its own row).
const claimTables = <ClaimTable>[
  (
    table: 'sale_payments',
    kind: 'sale_payment',
    target: 'c.id',
    amount: 'c.amount_minor',
    currency: null,
    live: '1',
  ),
  (
    table: 'quick_records',
    kind: 'quick_record',
    target: 'c.id',
    amount: 'c.amount_minor',
    currency: 'c.currency',
    live: '1',
  ),
  (
    table: 'invoice_payments',
    kind: 'invoice_payment',
    target: 'c.id',
    amount: 'c.received_minor',
    currency: 'c.received_currency',
    live:
        "COALESCE(c.kind, 'payment') = 'payment' AND c.reverses_id IS NULL "
        'AND NOT EXISTS (SELECT 1 FROM invoice_payments x WHERE '
        'x.reverses_id = c.id)',
  ),
  (
    table: 'client_receipts',
    kind: 'client_receipt_entry',
    target:
        '(SELECT MIN(e.hour_entry_id) FROM client_receipt_entries e WHERE '
        'e.receipt_id = c.id)',
    amount: 'c.amount_minor',
    currency: 'c.currency',
    live: '1',
  ),
];

/// Allocates the live claims of [claim] that [where] picks, on their
/// transaction: once each, in the transaction's currency, and only within
/// what the transaction holds. A claim that does not fit (a second claim
/// on money already claimed, or another currency) is left as it is: it
/// still counts from its own row (`transactionClaims`) and nothing is
/// refused.
String allocateClaimSql(ClaimTable claim, String where) {
  final currency = claim.currency;
  return 'INSERT INTO money_allocations (event_key, transaction_id, '
      'target_kind, target_id, amount_minor, currency, request_id, '
      "created_at) SELECT 'transaction:' || t.id, t.id, '${claim.kind}', "
      '${claim.target}, ${claim.amount}, t.currency, NULL, $_now FROM '
      '${claim.table} c JOIN transactions t ON t.id = c.transaction_id '
      'WHERE ($where) AND (${claim.live}) AND ${claim.amount} > 0 AND '
      '${claim.target} IS NOT NULL AND '
      '${currency == null ? '1' : '$currency = t.currency'} AND NOT EXISTS '
      '(SELECT 1 FROM money_allocations a WHERE a.target_kind = '
      "'${claim.kind}' AND a.target_id = ${claim.target} AND a.undone_at IS "
      'NULL) AND (SELECT COALESCE(SUM(a.amount_minor), 0) FROM '
      'money_allocations a WHERE a.transaction_id = t.id AND a.undone_at IS '
      'NULL) + ${claim.amount} <= t.amount_minor';
}

String _undoClaim(String kind, String target) =>
    'UPDATE money_allocations SET undone_at = $_now WHERE target_kind = '
    "'$kind' AND target_id $target AND undone_at IS NULL;";

final _claimTriggerStatements = [
  for (final c in claimTables.take(2)) ...[
    'CREATE TRIGGER IF NOT EXISTS ${c.table}_allocation_insert AFTER INSERT '
        'ON ${c.table} WHEN NEW.transaction_id IS NOT NULL BEGIN '
        "${allocateClaimSql(c, 'c.id = NEW.id')}; END",
    'CREATE TRIGGER IF NOT EXISTS ${c.table}_allocation_update AFTER UPDATE '
        'ON ${c.table} WHEN NEW.transaction_id IS NOT OLD.transaction_id OR '
        'NEW.amount_minor IS NOT OLD.amount_minor'
        '${c.currency == null ? '' : ' OR NEW.currency IS NOT OLD.currency'}'
        " BEGIN ${_undoClaim(c.kind, '= NEW.id')} "
        "${allocateClaimSql(c, 'c.id = NEW.id')}; END",
    'CREATE TRIGGER IF NOT EXISTS ${c.table}_allocation_delete AFTER DELETE '
        "ON ${c.table} BEGIN ${_undoClaim(c.kind, '= OLD.id')} END",
  ],
  // An invoice payment: a reversal undoes what it reverses; taking the
  // reversal away gives it back.
  'CREATE TRIGGER IF NOT EXISTS invoice_payments_allocation_insert AFTER '
      'INSERT ON invoice_payments BEGIN '
      "${_undoClaim('invoice_payment', '= NEW.reverses_id')} "
      "${allocateClaimSql(claimTables[2], 'c.id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS invoice_payments_allocation_update AFTER '
      'UPDATE ON invoice_payments WHEN NEW.transaction_id IS NOT '
      'OLD.transaction_id OR NEW.received_minor IS NOT OLD.received_minor OR '
      'NEW.received_currency IS NOT OLD.received_currency OR NEW.kind IS NOT '
      'OLD.kind OR NEW.reverses_id IS NOT OLD.reverses_id BEGIN '
      "${_undoClaim('invoice_payment', 'IN (NEW.id, NEW.reverses_id)')} "
      "${allocateClaimSql(claimTables[2], 'c.id IN (NEW.id, OLD.reverses_id)')}; END",
  'CREATE TRIGGER IF NOT EXISTS invoice_payments_allocation_delete AFTER '
      'DELETE ON invoice_payments BEGIN '
      "${_undoClaim('invoice_payment', '= OLD.id')} "
      "${allocateClaimSql(claimTables[2], 'c.id = OLD.reverses_id')}; END",
  // A receipt outside an invoice, still written beside its allocation.
  'CREATE TRIGGER IF NOT EXISTS client_receipts_allocation_update AFTER '
      'UPDATE ON client_receipts WHEN NEW.transaction_id IS NOT '
      'OLD.transaction_id OR NEW.amount_minor IS NOT OLD.amount_minor OR '
      'NEW.currency IS NOT OLD.currency BEGIN '
      "${_undoClaim('client_receipt_entry', 'IN (SELECT hour_entry_id FROM client_receipt_entries WHERE receipt_id = NEW.id)')} "
      "${allocateClaimSql(claimTables[3], 'c.id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS client_receipts_allocation_delete BEFORE '
      'DELETE ON client_receipts BEGIN '
      "${_undoClaim('client_receipt_entry', 'IN (SELECT hour_entry_id FROM client_receipt_entries WHERE receipt_id = OLD.id)')} "
      'END',
  'CREATE TRIGGER IF NOT EXISTS client_receipt_entries_allocation AFTER '
      'INSERT ON client_receipt_entries BEGIN '
      "${allocateClaimSql(claimTables[3], 'c.id = NEW.receipt_id')}; END",
  // `kind` is never empty (DB-6): a payment written without one is a
  // payment, and none is emptied.
  'CREATE TRIGGER IF NOT EXISTS invoice_payments_kind_set AFTER INSERT ON '
      'invoice_payments WHEN NEW.kind IS NULL BEGIN UPDATE invoice_payments '
      "SET kind = 'payment' WHERE id = NEW.id; END",
  'CREATE TRIGGER IF NOT EXISTS invoice_payments_kind_kept BEFORE UPDATE OF '
      'kind ON invoice_payments WHEN NEW.kind IS NULL BEGIN SELECT '
      "RAISE(ABORT, 'invoice_payments: kind is never empty'); END",
];

/// The names of [version103TriggerStatements].
const version103Triggers = [
  'loan_payments_allocation_insert',
  'loan_payments_allocation_update',
  'loan_payments_allocation_delete',
  'money_allocations_transaction_gone',
  'balance_observations_transaction_gone',
  // D3.
  'sale_payments_allocation_insert',
  'sale_payments_allocation_update',
  'sale_payments_allocation_delete',
  'quick_records_allocation_insert',
  'quick_records_allocation_update',
  'quick_records_allocation_delete',
  'invoice_payments_allocation_insert',
  'invoice_payments_allocation_update',
  'invoice_payments_allocation_delete',
  'client_receipts_allocation_update',
  'client_receipts_allocation_delete',
  'client_receipt_entries_allocation',
  'invoice_payments_kind_set',
  'invoice_payments_kind_kept',
];

/// Makes the triggers of [version103TriggerStatements]. Safe to run again.
Future<void> createVersion103Triggers(AppDatabase db) async {
  for (final s in [
    ...version103TriggerStatements,
    ..._claimTriggerStatements,
  ]) {
    await db.customStatement(s);
  }
}

// Version 103, D1 (DB-41, A13, C1): `evidence` kept in step with the five
// tables it folds, which stay and are still written.

/// One table folded into `evidence`: its name, the evidence kind, and the
/// evidence columns' values from a row of it (`NEW.`, `OLD.` or `r.`).
typedef _Folded = ({
  String table,
  String Function(String r) key,
  String Function(String r) values,
});

const _evidenceColumns =
    'kind, key, transaction_id, pair_transaction_id, account_id, '
    'message_hash, twin_message_hash, dedupe_key, receipt_no, amount_minor, '
    'direction, transaction_kind, occurred_at, space_id, snapshot_json, '
    'recorded_at';

final _folded = <_Folded>[
  (
    table: 'set_aside_messages',
    key: (r) => "'set_aside:' || ${r}message_hash",
    values: (r) =>
        "'set_aside', 'set_aside:' || ${r}message_hash, NULL, NULL, NULL, "
        '${r}message_hash, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '
        'NULL, NULL',
  ),
  (
    table: 'moved_transactions',
    key: (r) => "'moved:' || ${r}account_id || ':' || ${r}dedupe_key",
    values: (r) =>
        "'moved', 'moved:' || ${r}account_id || ':' || ${r}dedupe_key, NULL, "
        'NULL, ${r}account_id, NULL, NULL, ${r}dedupe_key, NULL, NULL, NULL, '
        'NULL, NULL, ${r}space_id, NULL, NULL',
  ),
  (
    table: 'tombstones',
    key: (r) => "'tombstone:' || ${r}transaction_id",
    values: (r) =>
        "'tombstone', 'tombstone:' || ${r}transaction_id, "
        '${r}transaction_id, NULL, ${r}account_id, ${r}message_hash, '
        '${r}twin_message_hash, NULL, ${r}receipt_no, ${r}amount_minor, '
        '${r}direction, ${r}kind, ${r}occurred_at, NULL, NULL, '
        '${r}deleted_at',
  ),
  (
    table: 'deleted_transactions',
    key: (r) => "'deleted:' || ${r}transaction_id",
    values: (r) =>
        "'deleted', 'deleted:' || ${r}transaction_id, ${r}transaction_id, "
        'NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, '
        '${r}occurred_at, NULL, ${r}snapshot, ${r}deleted_at',
  ),
  (
    table: 'declined_transfers',
    key: (r) => "'declined_pair:' || ${r}outflow_id || ':' || ${r}inflow_id",
    values: (r) =>
        "'declined_pair', 'declined_pair:' || ${r}outflow_id || ':' || "
        '${r}inflow_id, ${r}outflow_id, ${r}inflow_id, NULL, NULL, NULL, '
        'NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL',
  ),
];

/// Version 103's copy: every row of the folded tables into `evidence`,
/// once. Safe to run again.
final foldIntoEvidenceSql = [
  for (final f in _folded)
    'INSERT OR IGNORE INTO evidence ($_evidenceColumns) SELECT '
        '${f.values('r.')} FROM ${f.table} r',
];

final _evidenceTriggerStatements = [
  for (final f in _folded) ...[
    'CREATE TRIGGER IF NOT EXISTS ${f.table}_evidence_insert AFTER INSERT '
        'ON ${f.table} BEGIN INSERT OR REPLACE INTO evidence '
        '($_evidenceColumns) VALUES (${f.values('NEW.')}); END',
    'CREATE TRIGGER IF NOT EXISTS ${f.table}_evidence_update AFTER UPDATE '
        'ON ${f.table} BEGIN DELETE FROM evidence WHERE key = '
        "${f.key('OLD.')}; INSERT OR REPLACE INTO evidence "
        '($_evidenceColumns) VALUES (${f.values('NEW.')}); END',
    'CREATE TRIGGER IF NOT EXISTS ${f.table}_evidence_delete AFTER DELETE '
        'ON ${f.table} BEGIN DELETE FROM evidence WHERE key = '
        "${f.key('OLD.')}; END",
  ],
];

/// The names of the triggers that keep `evidence` in step.
final evidenceTriggers = [
  for (final f in _folded)
    for (final w in ['insert', 'update', 'delete']) '${f.table}_evidence_$w',
];

/// Makes the triggers that keep `evidence` in step. Safe to run again.
Future<void> createEvidenceTriggers(AppDatabase db) async {
  for (final s in _evidenceTriggerStatements) {
    await db.customStatement(s);
  }
}

// Version 103, D8 (DB-37, E5): each transaction's checkpoint balances as
// account observations, kept in step with the columns, which stay and are
// still what the journal and the balance check read.

/// The observations of transaction rows [where] picks (alias `t`): the
/// balance its message printed (`message`) and one read or typed while
/// checking it (`typed`), in the account's currency.
String observeCheckpointsSql(String where) =>
    'INSERT INTO balance_observations (account_id, at, balance_minor, '
    'currency, kind, transaction_id, recorded_at) SELECT t.account_id, '
    't.occurred_at, v.balance, COALESCE((SELECT a.currency FROM accounts a '
    'WHERE a.id = t.account_id), t.currency), v.kind, t.id, $_now FROM '
    "transactions t JOIN (SELECT id, 'message' AS kind, "
    'balance_after_minor AS balance FROM transactions WHERE '
    "balance_after_minor IS NOT NULL UNION ALL SELECT id, 'typed', "
    'claimed_balance_minor FROM transactions WHERE claimed_balance_minor IS '
    'NOT NULL) v ON v.id = t.id WHERE ($where) AND NOT EXISTS (SELECT 1 '
    'FROM balance_observations o WHERE o.transaction_id = t.id AND '
    'o.account_id IS NOT NULL AND o.kind = v.kind) ORDER BY t.id, v.kind';

String _forgetCheckpoints(String id) =>
    'UPDATE reconciliation_items SET to_observation_id = NULL WHERE '
    'to_observation_id IN (SELECT id FROM balance_observations WHERE '
    "transaction_id = $id AND account_id IS NOT NULL AND kind IN ('message', "
    "'typed')); DELETE FROM balance_observations WHERE transaction_id = $id "
    "AND account_id IS NOT NULL AND kind IN ('message', 'typed');";

final _checkpointTriggerStatements = [
  'CREATE TRIGGER IF NOT EXISTS transactions_checkpoint_observe AFTER '
      'INSERT ON transactions WHEN NEW.balance_after_minor IS NOT NULL OR '
      'NEW.claimed_balance_minor IS NOT NULL BEGIN '
      "${observeCheckpointsSql('t.id = NEW.id')}; END",
  'CREATE TRIGGER IF NOT EXISTS transactions_checkpoint_update AFTER UPDATE '
      'OF balance_after_minor, claimed_balance_minor, occurred_at, '
      'account_id ON transactions WHEN NEW.balance_after_minor IS NOT '
      'OLD.balance_after_minor OR NEW.claimed_balance_minor IS NOT '
      'OLD.claimed_balance_minor OR NEW.occurred_at IS NOT OLD.occurred_at '
      'OR NEW.account_id IS NOT OLD.account_id BEGIN '
      "${_forgetCheckpoints('NEW.id')} "
      "${observeCheckpointsSql('t.id = NEW.id')}; END",
];

/// The names of the checkpoint triggers.
const checkpointTriggers = [
  'transactions_checkpoint_observe',
  'transactions_checkpoint_update',
];

/// Makes the checkpoint triggers. Safe to run again.
Future<void> createCheckpointTriggers(AppDatabase db) async {
  for (final s in _checkpointTriggerStatements) {
    await db.customStatement(s);
  }
}
