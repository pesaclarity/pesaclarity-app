import 'package:drift/drift.dart';

import '../../domain/accounts/mpesa_lines.dart' show mpesaInstitutionId;
import '../../domain/ledger/fuliza_terms.dart';
import '../../domain/ledger/message_identity.dart';
import '../database/app_database.dart';

/// Puts back as two transactions a payment Fuliza paid for in full and
/// Fuliza's notice for it. The two print one code, amount and minute, so
/// earlier versions took them for one: from messages the second was merged
/// into the first, and from a statement the second line was dropped. Only
/// the message's text was never kept, so each side comes back from what the
/// one kept still holds:
///
/// * a payment that took in the notice keeps what the notice brought (what
///   Fuliza is owed, its due date and, when the payment printed no cost of
///   its own, the access fee): the draw is written again from them, with
///   Fuliza's access fee;
/// * a Fuliza draw that took in the payment keeps the payment's balance and
///   name: the payment is written again with them, of no kind until its
///   message is read again (the inbox still has it on Android), and with
///   no cost, which its message alone knows;
/// * a Fuliza line from a statement with no payment of its code: the
///   payment is written again with its amount and time, of no kind, with no
///   other party.
///
/// Returns how many sides it wrote again. Safe to run again: a side written
/// again is found the next time, so nothing is written twice.
Future<int> splitFulizaNotices(AppDatabase db) async {
  final t = db.transactions;
  final wallets = {
    for (final a in await (db.select(
      db.accounts,
    )..where((a) => a.institutionId.equals(mpesaInstitutionId))).get())
      a.id,
  };
  if (wallets.isEmpty) return 0;
  final rows =
      await (db.select(t)..where(
            (t) =>
                t.accountId.isIn(wallets) &
                t.receiptNo.isNotNull() &
                t.source.isInValues(const [
                  TransactionSource.sms,
                  TransactionSource.statement,
                ]),
          ))
          .get();
  final hashes = {for (final r in rows) ?r.messageHash};
  String code(String receipt) => receipt.trim().toUpperCase();
  final paymentCodes = {
    for (final r in rows)
      if (r.direction == TransactionDirection.outflow)
        (r.accountId, code(r.receiptNo!)),
  };
  bool isFuliza(TransactionKind? kind) =>
      kind == TransactionKind.fulizaDraw ||
      kind == TransactionKind.fulizaRepayment;
  var written = 0;
  for (final r in rows) {
    final twin = r.twinMessageHash;
    final key = r.dedupeKey;
    if (r.source == TransactionSource.sms &&
        twin != null &&
        !hashes.contains(twin)) {
      if (r.direction == TransactionDirection.outflow &&
          !isFuliza(r.kind) &&
          r.owedAfterMinor != null) {
        // Only Fuliza's notice prints what is owed on M-Pesa: the payment
        // took it in.
        final fee = fulizaTerms.accessFee(r.amountMinor);
        await db
            .into(t)
            .insert(
              TransactionsCompanion.insert(
                accountId: r.accountId,
                occurredAt: r.occurredAt,
                amountMinor: r.amountMinor,
                currency: Value(r.currency),
                direction: TransactionDirection.inflow,
                kind: const Value(TransactionKind.fulizaDraw),
                feeMinor: Value(fee),
                receiptNo: Value(r.receiptNo),
                source: TransactionSource.sms,
                messageHash: Value(twin),
                dedupeKey: Value(
                  key == null
                      ? null
                      : keyOfItsOwn(
                          key,
                          TransactionDirection.inflow,
                          TransactionKind.fulizaDraw,
                        ),
                ),
                owedAfterMinor: Value(r.owedAfterMinor),
                owedDueAt: Value(r.owedDueAt),
                readBy: Value(r.readBy),
              ),
            );
        await (db.update(t)..where((t) => t.id.equals(r.id))).write(
          TransactionsCompanion(
            // Kept only when the payment printed no cost of its own.
            feeMinor: r.feeMinor == fee ? const Value(0) : const Value.absent(),
            owedAfterMinor: const Value(null),
            owedDueAt: const Value(null),
            twinMessageHash: const Value(null),
          ),
        );
        written++;
        continue;
      }
      if (r.kind == TransactionKind.fulizaDraw &&
          (r.balanceAfterMinor != null || r.counterpartyName != null)) {
        // Fuliza's notice prints no balance and no other party: the
        // payment brought them.
        final minute = DateTime.utc(
          r.occurredAt.year,
          r.occurredAt.month,
          r.occurredAt.day,
          r.occurredAt.hour,
          r.occurredAt.minute,
        );
        await db
            .into(t)
            .insert(
              TransactionsCompanion.insert(
                accountId: r.accountId,
                occurredAt: minute,
                amountMinor: r.amountMinor,
                currency: Value(r.currency),
                direction: TransactionDirection.outflow,
                receiptNo: Value(r.receiptNo),
                source: TransactionSource.sms,
                messageHash: Value(twin),
                dedupeKey: Value(
                  key == null
                      ? null
                      : keyOfItsOwn(key, TransactionDirection.outflow, null),
                ),
                balanceAfterMinor: Value(r.balanceAfterMinor),
                counterpartyName: Value(r.counterpartyName),
              ),
            );
        await (db.update(t)..where((t) => t.id.equals(r.id))).write(
          const TransactionsCompanion(
            balanceAfterMinor: Value(null),
            counterpartyName: Value(null),
            twinMessageHash: Value(null),
          ),
        );
        written++;
        continue;
      }
    }
    if (r.source == TransactionSource.statement &&
        r.kind == TransactionKind.fulizaDraw &&
        !paymentCodes.contains((r.accountId, code(r.receiptNo!)))) {
      await db
          .into(t)
          .insert(
            TransactionsCompanion.insert(
              accountId: r.accountId,
              occurredAt: r.occurredAt,
              amountMinor: r.amountMinor,
              currency: Value(r.currency),
              direction: TransactionDirection.outflow,
              receiptNo: Value(r.receiptNo),
              source: TransactionSource.statement,
              dedupeKey: Value(
                key == null
                    ? null
                    : keyOfItsOwn(key, TransactionDirection.outflow, null),
              ),
            ),
          );
      paymentCodes.add((r.accountId, code(r.receiptNo!)));
      written++;
    }
  }
  return written;
}
