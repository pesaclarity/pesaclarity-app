import 'package:drift/drift.dart';

import '../../core/money/money.dart';
import '../../domain/books/adjustment_postings.dart' show LoanCorrection;
import '../../domain/books/book_account.dart';
import '../../domain/books/books.dart';
import '../../domain/spaces/space.dart';
import '../database/app_database.dart';
import 'app_settings_repository.dart';
import 'journal_repository.dart';

// Phase D, D2 (DB-1, DB-28–30, D14, doc 20 §5): each loan's sub-ledger in
// the journal. Borrowed and Owed to you stay one account each in the
// stored journal; a loan's sub-ledger, `Borrowed(debt)` or
// `OwedToYou(loan)`, is the lines on them of the entries that belong to
// that loan:
//
// - its transactions (`transactions.debt_id`, `transactions.lent_loan_id`);
// - its repayments recorded by hand, posted as money from outside the app
//   (`loan_payments`, through their `money_allocations`);
// - its dated interest adjustments (debts only);
// - its opening ([JournalSource.loanOpening]);
// - what the person said was repaid outside messages
//   ([JournalSource.loanCorrection]).
//
// Attribution by the entry's own source keeps every stored entry as it
// was posted: nothing is reposted for the sub-ledgers, and no closed month
// is written into.
//
// What a debt shows (owner decision, 24 Dec 2026): the lender's latest
// stated balance wherever there is one, as the register works it out (the
// stated balance less principal repaid since), exactly as before version
// 103; otherwise the sub-ledger, which then equals the register. A gap
// between the stated balance and the sub-ledger is an open reconciliation
// item, asked on the loan as "Repaid outside messages?": Yes posts a
// dated correction in the open period that brings the sub-ledger to the
// lender's figure; No keeps the lender's figure and shows the records
// beside it. No figure changes on the upgrade.

/// Debt types whose money the journal keeps elsewhere, so they keep the
/// register's figure: Fuliza (Fuliza owed on each M-Pesa account, D12) and
/// a business's suppliers (Owed to suppliers).
const loansWithoutSubLedger = {DebtType.fuliza, DebtType.supplier};

/// Where the app notes whether the open space is a Business (kept by
/// `BooksAdjustmentsJournal.noteActiveSpace`).
const activeBusinessKey = 'books.activeSpaceBusiness';

/// Whether the books on [db] are a Business's: the database is marked
/// Business, or the space open on it is one. A business keeps customers'
/// and suppliers' loans in its own entries (what was owed before the
/// records, credit sales), so its loans keep the register's figures.
Future<bool> booksAreBusiness(AppDatabase db) async {
  if (await db.spaceKind() == SpaceKind.business) return true;
  final noted = await DriftAppSettingsRepository(db)
      .readJson(activeBusinessKey);
  return noted?['business'] == true;
}

/// [ReconciliationItems.subjectKind] of a debt.
const debtSubject = 'debt';

/// One line of a loan's sub-ledger: what it added to what is owed (a debt)
/// or outstanding (money lent), signed, in the loan's currency.
typedef LoanLine = ({DateTime at, int amountMinor, JournalSource source});

/// Every loan's sub-ledger, read from the journal's live entries.
class LoanSubLedgers {
  const LoanSubLedgers({
    this.debts = const {},
    this.lent = const {},
    this.otherCurrency = const {},
  });

  /// Each debt with a sub-ledger, by id: credit to Borrowed positive.
  final Map<int, List<LoanLine>> debts;

  /// Each lent loan, by id: debit to Owed to you positive.
  final Map<int, List<LoanLine>> lent;

  /// Loans with lines in another currency than their own, left out of
  /// their figure: `debt:<id>` or `lent:<id>`.
  final Set<String> otherCurrency;

  static int _sum(Iterable<LoanLine> lines) =>
      lines.fold(0, (s, l) => s + l.amountMinor);

  /// Lines dated before [at], with the opening whenever it is dated: what
  /// the register calls the balance on [at] (repayments on that day count
  /// after it).
  static Iterable<LoanLine> _before(List<LoanLine> lines, DateTime at) => lines
      .where((l) => l.at.isBefore(at) || l.source == JournalSource.loanOpening);

  bool hasDebt(int id) => debts.containsKey(id);
  bool hasLent(int id) => lent.containsKey(id);

  /// What debt [id] owes now; below zero, overpaid.
  int owed(int id) => _sum(debts[id] ?? const []);

  /// What debt [id] owed on [at], before that day's repayments.
  int owedOn(int id, DateTime at) => _sum(_before(debts[id] ?? const [], at));

  /// What is still owed on lent loan [id].
  int outstanding(int id) => _sum(lent[id] ?? const []);

  /// What was still owed on lent loan [id] before [at].
  int outstandingBefore(int id, DateTime at) =>
      _sum((lent[id] ?? const []).where((l) => l.at.isBefore(at)));
}

/// The loans with a sub-ledger: in a Personal space's books, every debt but
/// those of [loansWithoutSubLedger], and every lent loan but a customer's
/// credit (named by a sale on credit or a Got paid). None in a Business.
Future<({Map<int, String> debts, Map<int, String> lent})> subLedgerLoans(
  AppDatabase db,
) async {
  if (await booksAreBusiness(db)) {
    return (debts: <int, String>{}, lent: <int, String>{});
  }
  final debts = <int, String>{};
  for (final r
      in await db
          .customSelect('SELECT id, type, currency FROM debts ORDER BY id')
          .get()) {
    final type = DebtType.values.asNameMap()[r.read<String>('type')];
    if (type == null || loansWithoutSubLedger.contains(type)) continue;
    debts[r.read<int>('id')] = r.read<String>('currency');
  }
  // A customer's credit (a sale on credit, a Got paid) is a business's,
  // whatever space the file says it is: it keeps the register's figure.
  return (
    debts: debts,
    lent: {
      for (final r
          in await db
              .customSelect(
                'SELECT l.id, l.currency FROM lent_loans l WHERE NOT EXISTS '
                '(SELECT 1 FROM sale_payments p WHERE p.lent_loan_id = l.id) '
                'AND NOT EXISTS (SELECT 1 FROM quick_records q WHERE '
                "q.lent_loan_id = l.id OR (q.kind = 'gotPaid' AND "
                'lower(trim(q.party)) = lower(trim(l.person)))) ORDER BY l.id',
              )
              .get())
        r.read<int>('id'): r.read<String>('currency'),
    },
  );
}

/// The transactions linked to a loan with a sub-ledger: the journal's
/// Borrowed before the records leaves them to their loan's opening.
Future<Set<int>> subLedgerTransactions(AppDatabase db) async {
  final loans = await subLedgerLoans(db);
  if (loans.debts.isEmpty) return const {};
  final ids = loans.debts.keys.join(', ');
  return {
    for (final r
        in await db
            .customSelect('SELECT id FROM transactions WHERE debt_id IN ($ids)')
            .get())
      r.read<int>('id'),
  };
}

/// Every loan's sub-ledger from the journal as stored now. [sync] brings
/// the journal up to date with the records first, the one write a journal
/// read makes (`JournalRepository.sync`). Null in a Business.
Future<LoanSubLedgers?> readLoanSubLedgers(
  AppDatabase db, {
  bool sync = true,
}) async {
  if (sync) await JournalRepository(db).sync();
  if (await booksAreBusiness(db)) return null;
  final loans = await subLedgerLoans(db);
  final txDebt = <int, int>{};
  final txLent = <int, int>{};
  for (final r
      in await db
          .customSelect(
            'SELECT id, debt_id, lent_loan_id FROM transactions WHERE '
            'debt_id IS NOT NULL OR lent_loan_id IS NOT NULL',
          )
          .get()) {
    final id = r.read<int>('id');
    if (r.readNullable<int>('debt_id') case final d?) txDebt[id] = d;
    if (r.readNullable<int>('lent_loan_id') case final l?) txLent[id] = l;
  }
  final handDebt = <int, int>{};
  final handLent = <int, int>{};
  for (final r
      in await db
          .customSelect('SELECT id, debt_id, lent_loan_id FROM loan_payments')
          .get()) {
    final id = r.read<int>('id');
    if (r.readNullable<int>('debt_id') case final d?) handDebt[id] = d;
    if (r.readNullable<int>('lent_loan_id') case final l?) handLent[id] = l;
  }
  final adjusted = {
    for (final r
        in await db
            .customSelect('SELECT id, debt_id FROM debt_interest_adjustments')
            .get())
      r.read<int>('id'): r.read<int>('debt_id'),
  };
  final corrected = {
    for (final r
        in await db
            .customSelect(
              'SELECT id, subject_id FROM reconciliation_items WHERE '
              'subject_kind = ?',
              variables: const [Variable(debtSubject)],
            )
            .get())
      r.read<int>('id'): r.read<int>('subject_id'),
  };
  final debts = <int, List<LoanLine>>{
    for (final id in loans.debts.keys) id: <LoanLine>[],
  };
  final lent = <int, List<LoanLine>>{
    for (final id in loans.lent.keys) id: <LoanLine>[],
  };
  final other = <String>{};
  final rows = await db
      .customSelect(
        'SELECT j.source_kind, j.source_id, j.memo, j.occurred_at, j.reason, '
        'p.account, p.amount_minor, p.currency FROM postings p JOIN '
        'journal_entries j ON j.id = p.entry_id WHERE p.account IN (?, ?) '
        'AND j.reverses IS NULL AND j.id NOT IN (SELECT reverses FROM '
        'journal_entries WHERE reverses IS NOT NULL) ORDER BY j.id, p.id',
        variables: [
          Variable(BookAccount.borrowed.key),
          Variable(BookAccount.owedToYou.key),
        ],
        readsFrom: {db.journalEntries, db.postings},
      )
      .get();
  for (final r in rows) {
    final source = JournalSource.values
        .asNameMap()[r.read<String>('source_kind')];
    if (source == null) continue;
    final sourceId = r.read<int>('source_id');
    final memo = r.readNullable<String>('memo');
    final borrowed = r.read<String>('account') == BookAccount.borrowed.key;
    final (int? debt, int? loan) = switch (source) {
      JournalSource.transaction => (txDebt[sourceId], txLent[sourceId]),
      JournalSource.handPayment => (handDebt[sourceId], handLent[sourceId]),
      JournalSource.interestAdjustment => (adjusted[sourceId], null),
      JournalSource.loanCorrection => (corrected[sourceId], null),
      JournalSource.loanOpening =>
        memo != null && memo.contains('/lent/')
            ? (null, sourceId)
            : (sourceId, null),
      _ => (null, null),
    };
    final at = journalLogicalAt(
      DateTime.fromMillisecondsSinceEpoch(
        r.read<int>('occurred_at') * 1000,
        isUtc: true,
      ),
      r.readNullable<String>('reason'),
    );
    final amount = r.read<int>('amount_minor');
    final currency = r.read<String>('currency');
    if (borrowed && debt != null && debts.containsKey(debt)) {
      if (currency != loans.debts[debt]) {
        other.add('debt:$debt');
        continue;
      }
      debts[debt]!.add((at: at, amountMinor: -amount, source: source));
    } else if (!borrowed && loan != null && lent.containsKey(loan)) {
      if (currency != loans.lent[loan]) {
        other.add('lent:$loan');
        continue;
      }
      lent[loan]!.add((at: at, amountMinor: amount, source: source));
    }
  }
  return LoanSubLedgers(debts: debts, lent: lent, otherCurrency: other);
}

/// A debt's stated balance, as a dated observation (D2, doc 20 §5):
/// evidence only, never a posting. Typed by the person from the lender's
/// statement (`lender`, Debts › Confirm balance), or printed on the
/// lender's repayment message [transactionId] (`message`). The same
/// balance seen again adds nothing.
Future<void> observeDebtBalance(
  AppDatabase db, {
  required int debtId,
  required int balanceMinor,
  required DateTime at,
  int? transactionId,
  DateTime? recordedAt,
}) async {
  final currency =
      await db
          .customSelect(
            'SELECT currency FROM debts WHERE id = ?',
            variables: [Variable(debtId)],
          )
          .map((r) => r.read<String>('currency'))
          .getSingleOrNull() ??
      BaseCurrency.code;
  final kind = transactionId == null ? 'lender' : 'message';
  final same = await db
      .customSelect(
        'SELECT 1 FROM balance_observations WHERE debt_id = ? AND at = ? '
        'AND kind = ? AND balance_minor = ? AND currency = ? AND '
        'transaction_id IS ?',
        variables: [
          Variable(debtId),
          Variable(at),
          Variable(kind),
          Variable(balanceMinor),
          Variable(currency),
          Variable(transactionId),
        ],
      )
      .get();
  if (same.isNotEmpty) return;
  await db
      .into(db.balanceObservations)
      .insert(
        BalanceObservationsCompanion.insert(
          debtId: Value(debtId),
          at: at,
          balanceMinor: balanceMinor,
          currency: currency,
          kind: kind,
          transactionId: Value(transactionId),
          recordedAt: recordedAt ?? DateTime.now(),
        ),
      );
}

/// Version 103's copy (D2): each debt's stated balance as an observation,
/// once: `message` when a repayment message on the debt printed it (the
/// balance as of one second after that message, as the app sets it),
/// else `lender`. Safe to run again.
const observeStatedDebtBalancesSql = [
  'INSERT INTO balance_observations (debt_id, at, balance_minor, currency, '
      'kind, transaction_id, recorded_at) SELECT d.id, d.balance_as_of, '
      "d.balance_minor, d.currency, 'message', (SELECT t.id FROM "
      'transactions t WHERE t.debt_id = d.id AND t.owed_after_minor = '
      'd.balance_minor AND t.occurred_at + 1 = d.balance_as_of ORDER BY t.id '
      'DESC LIMIT 1), d.balance_as_of FROM debts d WHERE d.balance_minor IS '
      'NOT NULL AND d.balance_as_of IS NOT NULL AND EXISTS (SELECT 1 FROM '
      'transactions t WHERE t.debt_id = d.id AND t.owed_after_minor = '
      'd.balance_minor AND t.occurred_at + 1 = d.balance_as_of) AND NOT '
      'EXISTS (SELECT 1 FROM balance_observations o WHERE o.debt_id = d.id '
      'AND o.at = d.balance_as_of AND o.balance_minor = d.balance_minor)',
  'INSERT INTO balance_observations (debt_id, at, balance_minor, currency, '
      'kind, recorded_at) SELECT d.id, d.balance_as_of, d.balance_minor, '
      "d.currency, 'lender', d.balance_as_of FROM debts d WHERE "
      'd.balance_minor IS NOT NULL AND d.balance_as_of IS NOT NULL AND NOT '
      'EXISTS (SELECT 1 FROM balance_observations o WHERE o.debt_id = d.id '
      'AND o.at = d.balance_as_of AND o.balance_minor = d.balance_minor)',
];

/// The start of the reason an open debt item gives, and of the reason a
/// debt item the books came to agree with is dismissed with.
const _debtGapReason = 'Lender says ';
const _debtAgreedReason = 'No longer a difference: the books now agree';

/// Keeps each debt's reconciliation item in step with its latest stated
/// balance and its sub-ledger (D2, doc 20 §8.3). The latest stated balance
/// stands, as the register reads it; where it differs from what the
/// journal holds for the debt on that day, one open item for the
/// difference, signed (above zero: the lender says more is owed). It is
/// never posted on its own: the journal stays as the records post it until
/// the person explains the difference (an interest adjustment, a missing
/// repayment, or Yes to "Repaid outside messages?", [answerDebtGap]).
/// Debts shows the lender's figure meanwhile. An open item the books come
/// to agree with, or that a later
/// stated balance replaces, is dismissed with a reason, never deleted; an
/// item the person resolved or dismissed is left as they left it. Writes
/// only what changed.
Future<void> keepDebtItems(AppDatabase db, LoanSubLedgers ledgers) async {
  final latest = <int, BalanceObservationRow>{};
  for (final o
      in await (db.select(db.balanceObservations)
            ..where(
              (o) =>
                  o.debtId.isNotNull() &
                  o.kind.isIn(const ['lender', 'message']),
            )
            ..orderBy([
              (o) => OrderingTerm.asc(o.at),
              (o) => OrderingTerm.asc(o.id),
            ]))
          .get()) {
    if (ledgers.hasDebt(o.debtId!)) latest[o.debtId!] = o;
  }
  final kept = <(int, int), ReconciliationItemRow>{
    for (final r in await (db.select(
      db.reconciliationItems,
    )..where((r) => r.subjectKind.equals(debtSubject))).get())
      (r.subjectId, r.toAt.millisecondsSinceEpoch ~/ 1000): r,
  };
  final now = DateTime.now();
  for (final o in latest.values) {
    final key = (o.debtId!, o.at.millisecondsSinceEpoch ~/ 1000);
    final books = ledgers.owedOn(o.debtId!, o.at);
    final gap = o.balanceMinor - books;
    final was = kept.remove(key);
    final reason =
        '$_debtGapReason${o.balanceMinor}, the books $books on '
        '${o.at.toIso8601String().substring(0, 10)}';
    if (was == null) {
      if (gap == 0) continue;
      await db
          .into(db.reconciliationItems)
          .insert(
            ReconciliationItemsCompanion.insert(
              subjectKind: debtSubject,
              subjectId: o.debtId!,
              toAt: o.at,
              toObservationId: Value(o.id),
              amountMinor: gap,
              currency: o.currency,
              reason: Value(reason),
              createdAt: now,
            ),
          );
      continue;
    }
    final reopenable =
        was.status == 'open' ||
        (was.status == 'dismissed' &&
            (was.reason ?? '').startsWith(_debtAgreedReason));
    if (!reopenable) continue;
    if (gap == 0) {
      if (was.status == 'dismissed') continue;
      await (db.update(
        db.reconciliationItems,
      )..where((r) => r.id.equals(was.id))).write(
        ReconciliationItemsCompanion(
          status: const Value('dismissed'),
          reason: const Value(_debtAgreedReason),
          resolvedAt: Value(now),
        ),
      );
      continue;
    }
    if (was.status == 'open' &&
        was.amountMinor == gap &&
        was.toObservationId == o.id &&
        was.currency == o.currency &&
        was.reason == reason) {
      continue;
    }
    await (db.update(
      db.reconciliationItems,
    )..where((r) => r.id.equals(was.id))).write(
      ReconciliationItemsCompanion(
        status: const Value('open'),
        amountMinor: Value(gap),
        currency: Value(o.currency),
        toObservationId: Value(o.id),
        reason: Value(reason),
        resolvedAt: const Value(null),
      ),
    );
  }
  // An open item whose stated balance no longer stands.
  for (final was in kept.values) {
    if (was.status != 'open') continue;
    await (db.update(
      db.reconciliationItems,
    )..where((r) => r.id.equals(was.id))).write(
      ReconciliationItemsCompanion(
        status: const Value('dismissed'),
        reason: Value(
          latest.containsKey(was.subjectId)
              ? 'No longer a difference: a later stated balance stands'
              : 'No longer a difference: the stated balance is gone',
        ),
        resolvedAt: Value(now),
      ),
    );
  }
}

/// Each debt's open items, oldest first.
Future<List<ReconciliationItemRow>> openDebtItems(
  AppDatabase db, {
  int? debtId,
}) =>
    (db.select(db.reconciliationItems)
          ..where(
            (r) =>
                r.subjectKind.equals(debtSubject) &
                r.status.equals('open') &
                (debtId == null
                    ? const Constant(true)
                    : r.subjectId.equals(debtId)),
          )
          ..orderBy([(r) => OrderingTerm.asc(r.toAt)]))
        .get();

/// The reason a debt item the person said No to is dismissed with: the
/// lender's figure stands, and the records differ.
const debtDisputedReason = 'Disputed: not repaid outside messages';

/// Where each debt's latest stated balance stands against the person's
/// records, by debt id: what is still unanswered (the sum of its open
/// items, signed), the open item to ask about (the newest), and whether
/// the person said No to the newest item.
Future<Map<int, ({int unexplainedMinor, int? openItemId, bool disputed})>>
debtGaps(AppDatabase db) async {
  final out = <int, ({int unexplainedMinor, int? openItemId, bool disputed})>{};
  for (final r
      in await (db.select(db.reconciliationItems)
            ..where((r) => r.subjectKind.equals(debtSubject))
            ..orderBy([
              (r) => OrderingTerm.asc(r.toAt),
              (r) => OrderingTerm.asc(r.id),
            ]))
          .get()) {
    final was = out[r.subjectId];
    final open = r.status == 'open';
    out[r.subjectId] = (
      unexplainedMinor:
          (was?.unexplainedMinor ?? 0) + (open ? r.amountMinor : 0),
      openItemId: open ? r.id : was?.openItemId,
      disputed:
          r.status == 'dismissed' &&
          r.resolvedBy == 'person' &&
          r.reason == debtDisputedReason,
    );
  }
  return out;
}

/// The person's answer to "Repaid outside messages?" for the open debt
/// item [itemId] (owner decision, 24 Dec 2026), on [at]. Refused
/// ([StateError]) unless the item is a debt's, still open, and (for Yes)
/// the lender says less is owed than the records hold.
///
/// - [repaidOutside] true (Yes): the item is resolved by the person as a
///   missing repayment, and the journal posts one correction for it
///   ([JournalSource.loanCorrection]), dated [at] in the open period (or
///   the first open month after a closed one, as every posting is): the
///   debt's sub-ledger then holds the lender's figure.
/// - false (No): the item is dismissed by the person as disputed. Nothing
///   is posted; the lender's figure still shows, with the records beside
///   it.
///
/// The stated balance and every record stay as they were.
Future<void> answerDebtGap(
  AppDatabase db, {
  required int itemId,
  required bool repaidOutside,
  required DateTime at,
}) => db.transaction(() async {
  final journal = JournalRepository(db);
  // The item as the books stand now.
  await journal.sync();
  final item = await (db.select(
    db.reconciliationItems,
  )..where((r) => r.id.equals(itemId))).getSingleOrNull();
  if (item == null || item.subjectKind != debtSubject) {
    throw StateError('No debt item $itemId');
  }
  if (item.status != 'open') throw StateError('Item $itemId was answered');
  if (repaidOutside && item.amountMinor >= 0) {
    throw StateError('The lender says more is owed: nothing was repaid');
  }
  final update = db.update(db.reconciliationItems)
    ..where((r) => r.id.equals(itemId));
  if (!repaidOutside) {
    await update.write(
      ReconciliationItemsCompanion(
        status: const Value('dismissed'),
        resolvedBy: const Value('person'),
        reason: const Value(debtDisputedReason),
        resolvedAt: Value(at),
      ),
    );
    return;
  }
  await update.write(
    ReconciliationItemsCompanion(
      status: const Value('resolved'),
      resolution: const Value('missing_transaction'),
      resolvedBy: const Value('person'),
      reason: Value('Repaid outside messages: ${-item.amountMinor}'),
      resolvedAt: Value(at),
    ),
  );
  await journal.sync();
  final entry = await db
      .customSelect(
        'SELECT id FROM journal_entries WHERE source_kind = ? AND '
        'source_id = ? AND reverses IS NULL AND id NOT IN (SELECT reverses '
        'FROM journal_entries WHERE reverses IS NOT NULL) ORDER BY id DESC '
        'LIMIT 1',
        variables: [
          Variable(JournalSource.loanCorrection.name),
          Variable(itemId),
        ],
      )
      .map((r) => r.read<int>('id'))
      .getSingleOrNull();
  await update.write(
    ReconciliationItemsCompanion(journalEntryId: Value(entry)),
  );
});

/// What the journal posts for the debt items the person answered Yes
/// ([answerDebtGap]): one correction each, for a debt that still has a
/// sub-ledger, in its currency.
Future<List<LoanCorrection>> loanCorrections(AppDatabase db) async {
  final loans = await subLedgerLoans(db);
  if (loans.debts.isEmpty) return const [];
  return [
    for (final r
        in await (db.select(db.reconciliationItems)
              ..where(
                (r) =>
                    r.subjectKind.equals(debtSubject) &
                    r.status.equals('resolved') &
                    r.resolution.equals('missing_transaction') &
                    r.resolvedBy.equals('person'),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.id)]))
            .get())
      if (loans.debts[r.subjectId] == r.currency && r.amountMinor < 0)
        LoanCorrection(
          itemId: r.id,
          at: r.resolvedAt!,
          currency: r.currency,
          amountMinor: -r.amountMinor,
        ),
  ];
}

/// What removing debt [debtId] does to its evidence: its open items are
/// dismissed (the debt is gone, not explained) and let go of their
/// observation, and its stated balances go with the debt, as its
/// instalments and hand payments do. Runs inside the caller's transaction.
Future<void> letGoOfDebtEvidence(AppDatabase db, int debtId) async {
  await db.customStatement(
    "UPDATE reconciliation_items SET status = CASE WHEN status = 'open' "
    "THEN 'dismissed' ELSE status END, reason = CASE WHEN status = 'open' "
    "THEN 'The debt was removed' ELSE reason END, resolved_at = "
    "COALESCE(resolved_at, CAST(strftime('%s', 'now') AS INTEGER)), "
    'to_observation_id = NULL WHERE subject_kind = ? AND subject_id = ?',
    [debtSubject, debtId],
  );
  await db.customStatement(
    'DELETE FROM balance_observations WHERE debt_id = ?',
    [debtId],
  );
}

/// Whether hand record [p] was paid with money from outside the app: its
/// live allocation (`money_allocations`, D2) names no transaction. Kept in
/// step with `loan_payments` by the database (`loanPaymentAllocation`
/// triggers), so it reads as `transaction_id IS NULL` did.
Expression<bool> paidFromOutside(AppDatabase db, $LoanPaymentsTable p) =>
    p.id.isInQuery(
      db.selectOnly(db.moneyAllocations)
        ..addColumns([db.moneyAllocations.targetId])
        ..where(
          db.moneyAllocations.targetKind.equals('loan_payment') &
              db.moneyAllocations.transactionId.isNull() &
              db.moneyAllocations.undoneAt.isNull(),
        ),
    );
