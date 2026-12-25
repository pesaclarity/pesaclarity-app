import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_providers.dart';

/// A hand repayment that is likely the same payment as a transaction: the
/// same loan and amount within [HandRepaymentLinks.suggestWithin], neither
/// linked yet. Only a suggestion: nothing changes until the person links
/// them.
typedef HandRepaymentLinkSuggestion = ({
  int paymentId,
  int transactionId,
  int? debtId,
  int? lentLoanId,
  int amountMinor,
  DateTime paidOn,
  DateTime occurredAt,
});

/// Links between a loan repayment recorded by hand (`loan_payments`) and
/// the transaction that carried the same money (version 101, audits DB-1,
/// DB-2). A linked hand record is that transaction's note: every reader
/// counts the transaction and skips the record, so the payment is counted
/// once.
///
/// The database links on its own only where the evidence leaves one
/// answer: the same loan, the same amount, on the same local day, with no
/// other free record or transaction that could match (the triggers in
/// `integrity_triggers.dart`). Anything looser is a suggestion
/// ([suggestions]) for the person to confirm with [link].
class HandRepaymentLinks {
  HandRepaymentLinks(this._db);

  final AppDatabase _db;

  /// How far apart a hand record and a transaction may be to be suggested
  /// as the same payment.
  static const suggestWithin = Duration(days: 3);

  /// The account name and source of each of [transactionIds], for the
  /// card that names where a suggested payment came from. Read only.
  Future<Map<int, (String, TransactionSource)>> carriedBy(
    Iterable<int> transactionIds,
  ) async {
    final t = _db.transactions;
    final rows = await (_db.select(t).join([
      innerJoin(_db.accounts, _db.accounts.id.equalsExp(t.accountId)),
    ])..where(t.id.isIn(transactionIds))).get();
    return {
      for (final r in rows)
        r.readTable(t).id: (
          r.readTable(_db.accounts).name,
          r.readTable(t).source,
        ),
    };
  }

  /// Hand records and transactions on the same loan, of the same amount,
  /// within [suggestWithin] of each other, neither linked yet, nearest
  /// first for each record. Read only.
  Future<List<HandRepaymentLinkSuggestion>> suggestions() async {
    final rows = await _db
        .customSelect(
          'SELECT lp.id AS payment_id, t.id AS transaction_id, lp.debt_id, '
          'lp.lent_loan_id, lp.amount_minor, lp.paid_on, t.occurred_at '
          'FROM loan_payments lp JOIN transactions t ON t.amount_minor = '
          'lp.amount_minor AND ((lp.debt_id IS NOT NULL AND t.debt_id = '
          "lp.debt_id AND t.direction = 'outflow') OR (lp.lent_loan_id IS "
          'NOT NULL AND t.lent_loan_id = lp.lent_loan_id AND t.direction = '
          "'inflow')) AND abs(t.occurred_at - lp.paid_on) <= ? WHERE "
          'lp.transaction_id IS NULL AND NOT EXISTS (SELECT 1 FROM '
          'loan_payments x WHERE x.transaction_id = t.id) ORDER BY lp.id, '
          'abs(t.occurred_at - lp.paid_on), t.id',
          variables: [Variable(suggestWithin.inSeconds)],
          readsFrom: {_db.loanPayments, _db.transactions},
        )
        .get();
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    return [
      for (final r in rows)
        (
          paymentId: r.read<int>('payment_id'),
          transactionId: r.read<int>('transaction_id'),
          debtId: r.readNullable<int>('debt_id'),
          lentLoanId: r.readNullable<int>('lent_loan_id'),
          amountMinor: r.read<int>('amount_minor'),
          paidOn: at(r.read<int>('paid_on')),
          occurredAt: at(r.read<int>('occurred_at')),
        ),
    ];
  }

  /// The person says hand record [paymentId] is the payment
  /// [transactionId] carried. Throws (from the database) when the
  /// transaction is not a payment on the same loan, or is already linked
  /// to another record. An interest part typed on the record moves to the
  /// transaction when that has none, so it counts once.
  Future<void> link(int paymentId, int transactionId) async {
    await _db.transaction(() async {
      await _db.customStatement(
        'UPDATE loan_payments SET transaction_id = ? WHERE id = ?',
        [transactionId, paymentId],
      );
      await _moveInterest(transactionId);
    });
    _changed();
  }

  /// The person says hand record [paymentId] is a payment of its own: it
  /// counts on its own again. Its transaction keeps its interest part.
  Future<void> unlink(int paymentId) async {
    await _db.customStatement(
      'UPDATE loan_payments SET transaction_id = NULL WHERE id = ?',
      [paymentId],
    );
    _changed();
  }

  /// A raw statement tells no stream: Debts and every money view follow
  /// these tables, so they are told here.
  void _changed() => _db.notifyUpdates({
    TableUpdate.onTable(_db.loanPayments),
    TableUpdate.onTable(_db.transactions),
  });

  Future<void> _moveInterest(int transactionId) => _db.customStatement(
    'UPDATE transactions SET interest_part_minor = (SELECT '
    'lp.interest_part_minor FROM loan_payments lp WHERE lp.transaction_id = '
    'transactions.id) WHERE id = ? AND interest_part_minor IS NULL AND '
    'EXISTS (SELECT 1 FROM loan_payments lp WHERE lp.transaction_id = '
    'transactions.id AND lp.debt_id IS NOT NULL AND lp.interest_part_minor '
    'BETWEEN 1 AND transactions.amount_minor)',
    [transactionId],
  );
}

/// Puts back the link of hand record [paymentId] to [transactionId], as it
/// was before something was undone, only while that is still valid: the
/// transaction is on the record's loan and linked to no other record.
/// Never throws for a link that cannot come back.
Future<void> relinkHandRepayment(
  AppDatabase db,
  int paymentId,
  int transactionId,
) => db.customStatement(
  'UPDATE loan_payments SET transaction_id = ?2 WHERE id = ?1 AND '
  'transaction_id IS NULL AND NOT EXISTS (SELECT 1 FROM loan_payments x '
  'WHERE x.transaction_id = ?2) AND EXISTS (SELECT 1 FROM transactions t '
  'WHERE t.id = ?2 AND ((loan_payments.debt_id IS NOT NULL AND t.debt_id = '
  "loan_payments.debt_id AND t.direction = 'outflow') OR "
  '(loan_payments.lent_loan_id IS NOT NULL AND t.lent_loan_id = '
  "loan_payments.lent_loan_id AND t.direction = 'inflow')))",
  [paymentId, transactionId],
);

final handRepaymentLinksProvider = Provider<HandRepaymentLinks>(
  (ref) => HandRepaymentLinks(ref.watch(appDatabaseProvider)),
);
