import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../domain/debts/family_loan.dart';
import '../../domain/lending/lent_loan.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'loan_ledger.dart';

/// Money the user lent to friends and family, and what they paid back.
///
/// Money borrowed from friends and family is a family debt in
/// `DebtsRepository`.
abstract interface class LendingRepository {
  /// Every loan with its payments, newest first.
  Future<List<LentLoan>> lent();

  Future<int> add({
    required String person,
    required int amountMinor,
    required CalendarDate lentOn,
    CalendarDate? dueDate,
    String? note,
    String? currency,
  });

  /// Saves [loan]'s person, amount, dates and note; payments are kept.
  Future<void> update(LentLoan loan);

  Future<void> recordPayment(int loanId, DateTime paidAt, int amountMinor);

  /// Removes the loan and its payments. Transactions linked to it (the money
  /// out that lent it, money in that paid it back) lose the link and the
  /// category it gave them.
  Future<void> remove(int loanId);
}

class DriftLendingRepository implements LendingRepository {
  DriftLendingRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<LentLoan>> lent() async {
    final rows =
        await (_db.select(_db.lentLoans)..orderBy([
              (l) => OrderingTerm.desc(l.lentOn),
              (l) => OrderingTerm.desc(l.id),
            ]))
            .get();
    final payments = <int, List<LoanPayment>>{};
    // A hand record linked to the money in that carried it is that
    // money's note (DB-1): the money in counts, the record is skipped.
    final paymentRows =
        await (_db.select(_db.loanPayments)
              ..where((p) => p.lentLoanId.isNotNull() & paidFromOutside(_db, p))
              ..orderBy([(p) => OrderingTerm.asc(p.paidOn)]))
            .get();
    for (final row in paymentRows) {
      (payments[row.lentLoanId!] ??= []).add(
        LoanPayment(
          date: CalendarDate.local(row.paidOn),
          amountMinor: row.amountMinor,
        ),
      );
    }
    // Money in linked to a loan pays it back ("Paying me back"), up to what
    // is left of it.
    final amounts = {for (final row in rows) row.id: row.amountMinor};
    final paidIn = await _paidIn(_db);
    for (final row in paidIn) {
      final loan = row.lentLoanId!;
      final amount = amounts[loan];
      if (amount == null) continue;
      final list = payments[loan] ??= [];
      final paid = list.fold(0, (sum, p) => sum + p.amountMinor);
      final left = amount - paid;
      if (left <= 0) continue;
      list.add(
        LoanPayment(
          date: CalendarDate.local(row.occurredAt),
          amountMinor: row.amountMinor < left ? row.amountMinor : left,
        ),
      );
    }
    for (final list in payments.values) {
      list.sort((a, b) => a.date.compareTo(b.date));
    }
    // What is outstanding is each loan's sub-ledger in the journal (D2);
    // the payments above stay as the register's cross-check.
    final ledgers = await readLoanSubLedgers(_db);
    return [
      for (final row in rows)
        LentLoan(
          id: row.id,
          person: row.person,
          amountMinor: row.amountMinor,
          lentOn: CalendarDate.local(row.lentOn),
          dueDate: row.dueDate == null
              ? null
              : CalendarDate.local(row.dueDate!),
          note: row.note,
          currency: row.currency,
          payments: payments[row.id] ?? const [],
          ledger: ledgers != null && ledgers.hasLent(row.id)
              ? [
                  for (final l in ledgers.lent[row.id]!)
                    (
                      date: CalendarDate.local(l.at),
                      amountMinor: l.amountMinor,
                    ),
                ]
              : null,
        ),
    ];
  }

  @override
  Future<int> add({
    required String person,
    required int amountMinor,
    required CalendarDate lentOn,
    CalendarDate? dueDate,
    String? note,
    String? currency,
  }) => _db
      .into(_db.lentLoans)
      .insert(
        LentLoansCompanion.insert(
          person: person,
          amountMinor: amountMinor,
          currency: Value(currency ?? BaseCurrency.code),
          lentOn: lentOn.startInstant,
          dueDate: Value(dueDate?.startInstant),
          note: Value(note),
        ),
      );

  @override
  Future<void> update(LentLoan loan) => _db.transaction(() async {
    await (_db.update(_db.lentLoans)..where((l) => l.id.equals(loan.id))).write(
      LentLoansCompanion(
        person: Value(loan.person),
        amountMinor: Value(loan.amountMinor),
        lentOn: Value(loan.lentOn.startInstant),
        dueDate: Value(loan.dueDate?.startInstant),
        note: Value(loan.note),
      ),
    );
    await repostLoanRepayments(_db, loan.id);
  });

  @override
  Future<void> recordPayment(int loanId, DateTime paidAt, int amountMinor) =>
      _db.transaction(() async {
        await _db
            .into(_db.loanPayments)
            .insert(
              LoanPaymentsCompanion.insert(
                lentLoanId: Value(loanId),
                paidOn: paidAt,
                amountMinor: amountMinor,
              ),
            );
        await repostLoanRepayments(_db, loanId);
      });

  @override
  Future<void> remove(int loanId) => _db.transaction(() async {
    await (_db.update(
      _db.transactions,
    )..where((t) => t.lentLoanId.equals(loanId))).write(
      const TransactionsCompanion(
        lentLoanId: Value(null),
        categoryOverrideId: Value(null),
      ),
    );
    await (_db.delete(_db.lentLoans)..where((l) => l.id.equals(loanId))).go();
  });
}

/// What each record paid off the loans the person lent, as Lent and
/// borrowed counts it ([DriftLendingRepository.lent]): payments recorded by
/// hand first, by date (a hand record linked to the money in that carried
/// it is skipped: that money counts, DB-1), then money in linked to a loan
/// ("Paying me back"),
/// by time, each up to what is left of its loan. By transaction id and by
/// hand payment id; a record that paid nothing reads 0. The journal posts
/// the same parts, so Owed to you is never below what Lent shows (L2, L4).
Future<({Map<int, int> byTransaction, Map<int, int> byHandPayment})> lentRepaid(
  AppDatabase db,
) async {
  final amounts = {
    for (final l in await db.select(db.lentLoans).get()) l.id: l.amountMinor,
  };
  final paid = <int, int>{};
  final byHand = <int, int>{};
  for (final p
      in await (db.select(db.loanPayments)
            ..where((p) => p.lentLoanId.isNotNull() & paidFromOutside(db, p))
            ..orderBy([
              (p) => OrderingTerm.asc(p.paidOn),
              (p) => OrderingTerm.asc(p.id),
            ]))
          .get()) {
    final loan = p.lentLoanId!;
    final amount = amounts[loan];
    if (amount == null) continue;
    final before = paid[loan] ?? 0;
    final left = amount - before;
    byHand[p.id] = left <= 0
        ? 0
        : (p.amountMinor < left ? p.amountMinor : left);
    paid[loan] = before + p.amountMinor;
  }
  final byTransaction = <int, int>{};
  for (final t in await _paidIn(db)) {
    final loan = t.lentLoanId!;
    final amount = amounts[loan];
    if (amount == null) continue;
    final before = paid[loan] ?? 0;
    final left = amount - before;
    final part = left <= 0 ? 0 : (t.amountMinor < left ? t.amountMinor : left);
    byTransaction[t.id] = part;
    paid[loan] = before + part;
  }
  return (byTransaction: byTransaction, byHandPayment: byHand);
}

/// Money in linked to a loan the person lent, oldest first.
Future<List<TransactionRecord>> _paidIn(AppDatabase db) =>
    (db.select(db.transactions)
          ..where(
            (t) =>
                t.lentLoanId.isNotNull() &
                t.direction.equalsValue(TransactionDirection.inflow),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.occurredAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

/// Marks the accounts of the money in linked to [loanId] to be posted
/// again: what each paid off the loan ([lentRepaid]) follows the loan's
/// amount and its payments by hand.
Future<void> repostLoanRepayments(AppDatabase db, int loanId) async {
  final t = db.transactions;
  final accounts =
      await (db.selectOnly(t, distinct: true)
            ..addColumns([t.accountId])
            ..where(t.lentLoanId.equals(loanId)))
          .map((row) => row.read(t.accountId)!)
          .get();
  for (final id in accounts) {
    await db
        .into(db.journalDirty)
        .insertOnConflictUpdate(JournalDirtyCompanion(accountId: Value(id)));
  }
}

final lendingRepositoryProvider = Provider<LendingRepository>(
  (ref) => DriftLendingRepository(ref.watch(appDatabaseProvider)),
);
