import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accounts/mpesa_lines.dart';
import '../../domain/ledger/fuliza_tracking.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'app_settings_repository.dart';
import 'transactions_repository.dart';

export '../../domain/ledger/fuliza_tracking.dart';

/// Where the space that reads M-Pesa keeps whether to track Fuliza, as it
/// keeps "Which line was this?".
const trackFulizaKey = 'mpesa.trackFuliza';

/// The seeded category Fuliza repayments are filed under.
const fulizaRepaymentCategoryKey = 'fuliza_repayment';

/// A Fuliza draw or repayment.
bool isFulizaKind(TransactionKind? kind) =>
    kind == TransactionKind.fulizaDraw ||
    kind == TransactionKind.fulizaRepayment;

/// Whether [db] holds a Fuliza message from the last [fulizaRecentMonths]
/// of its records, counted back from the newest: a draw or a repayment,
/// read from a message or a statement, or typed in.
Future<bool> fulizaSeenIn(AppDatabase db) async {
  final newest = db.transactions.occurredAt.max();
  final last = await (db.selectOnly(
    db.transactions,
  )..addColumns([newest])).map((r) => r.read(newest)).getSingleOrNull();
  if (last == null) return false;
  return (await _fulizaQuery(db, fulizaRecentSince(last)).get()).isNotEmpty;
}

/// When [db]'s latest Fuliza message came, on [accountId] or on any
/// account: a draw, a repayment, or any message that printed what Fuliza
/// owes. Null with none.
Future<DateTime?> lastFulizaAt(AppDatabase db, {int? accountId}) async {
  final t = db.transactions;
  final newest = t.occurredAt.max();
  Expression<bool> fuliza =
      t.kind.isIn([
        TransactionKind.fulizaDraw.name,
        TransactionKind.fulizaRepayment.name,
      ]) |
      t.owedAfterMinor.isNotNull();
  if (accountId != null) fuliza = fuliza & t.accountId.equals(accountId);
  return (db.selectOnly(t)
        ..addColumns([newest])
        ..where(fuliza))
      .map((r) => r.read(newest))
      .getSingleOrNull();
}

/// When the newest M-Pesa message naming Fuliza that no reader read came,
/// still waiting to be checked: on [accountId]'s line, or on no known line
/// (Phase 3, R-2). Null with none. Its text is kept until it is checked,
/// so it is read here and never stored anywhere else.
Future<DateTime?> lastUnreadFulizaAt(AppDatabase db, int accountId) async {
  final r = db.reviewItems;
  final newest = r.receivedAt.max();
  return (db.selectOnly(r)
        ..addColumns([newest])
        ..where(
          r.institutionId.equals(mpesaInstitutionId) &
              r.resolvedAt.isNull() &
              r.ruleId.isNull() &
              (r.accountId.isNull() | r.accountId.equals(accountId)) &
              r.body.lower().like('%fuliza%'),
        ))
      .map((row) => row.read(newest))
      .getSingleOrNull();
}

/// When a balance was last typed at or above zero on [accountId]: what the
/// wallet holds, which never shows Fuliza repaid (FZ-2). Null with none.
Future<DateTime?> lastTypedBalanceAt(AppDatabase db, int accountId) async {
  final t = db.transactions;
  final newest = t.occurredAt.max();
  return (db.selectOnly(t)
        ..addColumns([newest])
        ..where(
          t.accountId.equals(accountId) &
              t.kind.equals(TransactionKind.correction.name) &
              t.balanceAfterMinor.isBiggerOrEqualValue(0),
        ))
      .map((r) => r.read(newest))
      .getSingleOrNull();
}

/// When [db]'s newest transaction is dated, on any account. Null with none.
Future<DateTime?> newestRecordAt(AppDatabase db) async {
  final newest = db.transactions.occurredAt.max();
  return (db.selectOnly(
    db.transactions,
  )..addColumns([newest])).map((r) => r.read(newest)).getSingleOrNull();
}

Selectable<QueryRow> _fulizaQuery(AppDatabase db, DateTime since) =>
    db.customSelect(
      'SELECT 1 FROM transactions WHERE kind IN (?, ?) AND occurred_at >= ? '
      'LIMIT 1',
      variables: [
        Variable<String>(TransactionKind.fulizaDraw.name),
        Variable<String>(TransactionKind.fulizaRepayment.name),
        Variable<DateTime>(since),
      ],
      readsFrom: {db.transactions},
    );

/// The "Track Fuliza" switch as saved in [settings]: on unless switched off.
Future<bool> fulizaTrackedIn(AppSettingsRepository settings) async =>
    (await settings.readJson(trackFulizaKey))?['track'] != false;

/// [db]'s space's Fuliza tracking, for a space that need not be open, such
/// as one Firefly III is sent from.
Future<FulizaTracking> readFulizaTracking(AppDatabase db) async =>
    FulizaTracking(
      seen: await fulizaSeenIn(db),
      tracked: await fulizaTrackedIn(DriftAppSettingsRepository(db)),
    );

/// The open space's "Track Fuliza" switch, on unless switched off.
///
/// It depends on nothing that changes with the ledger, so the journal's
/// readers (`readJournal`) can follow it without rebuilding on every
/// change; they look for a Fuliza message themselves each time they read.
class FulizaTrackedController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() =>
      fulizaTrackedIn(ref.watch(appSettingsRepositoryProvider));

  /// Off hides Fuliza; on shows it again, with everything kept in the
  /// meantime.
  Future<void> setTracked(bool track) async {
    await ref.read(appSettingsRepositoryProvider).writeJson(trackFulizaKey, {
      'track': track,
    });
    state = AsyncData(track);
  }
}

final fulizaTrackedProvider =
    AsyncNotifierProvider<FulizaTrackedController, bool>(
      FulizaTrackedController.new,
    );

/// Whether the open space shows Fuliza, from its records and the switch
/// ([fulizaTrackedProvider]): for screens, which follow the ledger.
final fulizaTrackingProvider = FutureProvider<FulizaTracking>((ref) async {
  ref.watch(ledgerChangesProvider);
  final tracked = ref.watch(fulizaTrackedProvider.future);
  return FulizaTracking(
    seen: await fulizaSeenIn(ref.watch(appDatabaseProvider)),
    tracked: await tracked,
  );
});
