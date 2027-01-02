import 'package:drift/drift.dart';

import '../../domain/debts/added_interest.dart';
import '../database/app_database.dart';

/// Interest lenders added to loans (dated interest adjustments) and which
/// repayments' interest parts paid it off (decision D-40,
/// [clearAddedInterest]), read from the records: the one reading the
/// journal's adjustments, Debts and totals by category share, so each
/// counts the same interest once.
///
/// A repayment counts when it is money out linked to a debt, not an own
/// move, a loan the person lent or Fuliza's, and its interest part is
/// above zero, in the debt's currency. Interest paid by hand
/// (`loan_payments`) clears nothing: it stays interest paid and a cost as
/// it always was.
Future<({List<AddedInterest> added, List<AddedInterestCleared> cleared})>
readAddedInterest(AppDatabase db) async {
  final a = db.debtInterestAdjustments;
  final rows = await (db.select(a).join([
    innerJoin(db.debts, db.debts.id.equalsExp(a.debtId)),
  ])..where(a.amountMinor.isBiggerThanValue(0))).get();
  if (rows.isEmpty) {
    return (
      added: const <AddedInterest>[],
      cleared: const <AddedInterestCleared>[],
    );
  }
  final added = [
    for (final r in rows)
      AddedInterest(
        id: r.readTable(a).id,
        debtId: r.readTable(a).debtId,
        at: r.readTable(a).onDate,
        currency: r.readTable(db.debts).currency,
        amountMinor: r.readTable(a).amountMinor,
      ),
  ];
  final debts = {for (final x in added) x.debtId};
  final t = db.transactions;
  final payments = [
    for (final row
        in await (db.select(t)..where(
              (t) =>
                  t.debtId.isIn(debts) &
                  t.direction.equalsValue(TransactionDirection.outflow) &
                  t.interestPartMinor.isBiggerThanValue(0) &
                  t.transferPairId.isNull() &
                  t.transferAccountId.isNull() &
                  t.lentLoanId.isNull(),
            ))
            .get())
      if (row.kind != TransactionKind.fulizaRepayment &&
          row.kind != TransactionKind.correction)
        InterestPayment(
          transactionId: row.id,
          debtId: row.debtId!,
          at: row.occurredAt,
          currency: row.currency,
          interestMinor: row.interestPartMinor! > row.amountMinor
              ? row.amountMinor
              : row.interestPartMinor!,
        ),
  ];
  return (
    added: added,
    cleared: clearAddedInterest(added: added, payments: payments),
  );
}

/// What each repayment's interest part paid of interest lenders had added
/// ([readAddedInterest]), by transaction id.
Future<Map<int, int>> addedInterestPaidByTransaction(AppDatabase db) async =>
    clearedByTransaction((await readAddedInterest(db)).cleared);
