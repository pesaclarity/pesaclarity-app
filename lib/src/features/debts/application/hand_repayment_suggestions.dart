import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/hand_repayment_links.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/time/calendar.dart';

/// Where the hand repayments the person said are not the same as a
/// transaction are remembered: `"handId:transactionId"` pairs, as Plan
/// keeps `plan.notSamePayment`. No schema change.
const notSameRepaymentKey = 'debts.notSameRepayment';

/// A hand repayment that may be the same payment as a transaction
/// (DB-1, DB-2), with what the card names: the day it was typed, and the
/// account and day of the transaction.
typedef HandRepaymentAsk = ({
  int paymentId,
  int transactionId,
  int amountMinor,
  CalendarDate typedOn,
  CalendarDate carriedOn,
  String accountName,
  TransactionSource source,
});

/// The hand repayments of the loan `debtId` that may be the same payment
/// as a transaction, leaving out pairs the person said are not. Reads
/// only (DB-17).
final handRepaymentAsksProvider =
    FutureProvider.family<List<HandRepaymentAsk>, int>((ref, debtId) async {
      ref.watch(ledgerChangesProvider);
      final db = ref.watch(appDatabaseProvider);
      final notSame = await _notSame(ref.watch(appSettingsRepositoryProvider));
      final found = [
        for (final s
            in await ref.watch(handRepaymentLinksProvider).suggestions())
          if (s.debtId == debtId &&
              !notSame.contains(_pairKey(s.paymentId, s.transactionId)))
            s,
      ];
      if (found.isEmpty) return const [];
      final t = db.transactions;
      final rows = await (db.select(t).join([
        innerJoin(db.accounts, db.accounts.id.equalsExp(t.accountId)),
      ])..where(t.id.isIn([for (final s in found) s.transactionId]))).get();
      final carried = {
        for (final r in rows)
          r.readTable(t).id: (
            r.readTable(db.accounts).name,
            r.readTable(t).source,
          ),
      };
      // One card per hand record: its nearest transaction.
      final asked = <int>{};
      return [
        for (final s in found)
          if (carried[s.transactionId] case (final name, final source)
              when asked.add(s.paymentId))
            (
              paymentId: s.paymentId,
              transactionId: s.transactionId,
              amountMinor: s.amountMinor,
              typedOn: CalendarDate.local(s.paidOn),
              carriedOn: CalendarDate.local(s.occurredAt),
              accountName: name,
              source: source,
            ),
      ];
    });

String _pairKey(int paymentId, int transactionId) =>
    '$paymentId:$transactionId';

Future<Set<String>> _notSame(AppSettingsRepository settings) async {
  final pairs = (await settings.readJson(notSameRepaymentKey))?['pairs'];
  return {
    if (pairs is List)
      for (final p in pairs)
        if (p is String) p,
  };
}

/// What the card's buttons do.
class HandRepaymentAskActions {
  HandRepaymentAskActions(this._ref);

  final Ref _ref;

  /// The hand record is the payment the transaction carried: it counts
  /// once, as the transaction.
  Future<void> link(HandRepaymentAsk ask) async {
    await _ref
        .read(handRepaymentLinksProvider)
        .link(ask.paymentId, ask.transactionId);
    _ref.invalidate(handRepaymentAsksProvider);
  }

  /// Two payments: both keep counting, and this pair is not asked again.
  Future<void> notSame(HandRepaymentAsk ask) async {
    final settings = _ref.read(appSettingsRepositoryProvider);
    final pairs = {
      ...await _notSame(settings),
      _pairKey(ask.paymentId, ask.transactionId),
    }.toList()..sort();
    await settings.writeJson(notSameRepaymentKey, {'pairs': pairs});
    _ref.invalidate(handRepaymentAsksProvider);
  }
}

final handRepaymentAskActionsProvider = Provider<HandRepaymentAskActions>(
  HandRepaymentAskActions.new,
);
