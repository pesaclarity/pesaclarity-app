import 'package:drift/drift.dart';

import '../../domain/goals/goals_aside.dart';
import '../database/app_database.dart';
import 'app_settings_repository.dart';

/// Answers and notes about money the person gave, kept in tables of their
/// own since version 102 (DB-43): goals kept aside ([KeptAsideGoals]) and
/// likely matches turned down ([DismissedMatches]). Nothing reads the
/// settings they came from, and since version 116 nothing writes them.
abstract final class LedgerAnswers {
  /// Where goals kept aside were kept before version 102; written beside
  /// the table until version 115 (HX-40), which removes it once the table
  /// holds the same.
  static const keptAsideKey = 'goals.keptAside';

  /// Where "Same payment?" No answers were kept before version 102;
  /// written beside the table until version 116, which removes it once the
  /// table holds the same.
  static const notSamePaymentKey = 'plan.notSamePayment';

  /// Where "Same repayment?" No answers were kept before version 102;
  /// written beside the table until version 116, as above.
  static const notSameRepaymentKey = 'debts.notSameRepayment';

  /// A bill marked paid and a transaction ([DismissedMatches.kind]).
  static const planPayment = 'plan_payment';

  /// A hand loan repayment and a transaction ([DismissedMatches.kind]).
  static const handRepayment = 'hand_repayment';

  /// The goals kept aside, from [KeptAsideGoals].
  static Future<KeptAsideSettings> keptAside(AppDatabase db) async =>
      KeptAsideSettings({
        for (final r in await db.select(db.keptAsideGoals).get())
          r.goalId: KeptAside(
            gapMinor: r.gapMinor,
            seenDipMinor: r.seenDipMinor,
          ),
      });

  /// Makes [settings] the goals kept aside, in [KeptAsideGoals] alone
  /// (HX-40). A goal turned off leaves the table.
  static Future<void> saveKeptAside(
    AppDatabase db,
    KeptAsideSettings settings,
  ) => db.transaction(() => copyKeptAside(db, settings));

  /// [settings] into [KeptAsideGoals] only.
  static Future<void> copyKeptAside(
    AppDatabase db,
    KeptAsideSettings settings,
  ) async {
    await (db.delete(
      db.keptAsideGoals,
    )..where((r) => r.goalId.isNotIn(settings.byGoal.keys))).go();
    for (final MapEntry(key: id, value: k) in settings.byGoal.entries) {
      await db
          .into(db.keptAsideGoals)
          .insertOnConflictUpdate(
            KeptAsideGoalsCompanion.insert(
              goalId: Value(id),
              gapMinor: Value(k.gapMinor),
              seenDipMinor: Value(k.seenDipMinor),
            ),
          );
    }
  }

  /// The (record, transaction) pairs of [kind] the person said are not
  /// the same payment.
  static Future<List<(int, int)>> dismissed(
    AppDatabase db,
    String kind,
  ) async => [
    for (final r
        in await (db.select(db.dismissedMatches)
              ..where((r) => r.kind.equals(kind))
              ..orderBy([
                (r) => OrderingTerm.asc(r.recordId),
                (r) => OrderingTerm.asc(r.transactionId),
              ]))
            .get())
      (r.recordId, r.transactionId),
  ];

  /// The person said [recordId] and [transactionId] are not the same
  /// payment: kept in [DismissedMatches] alone; the setting of [kind] is no
  /// longer written (version 116).
  static Future<void> dismiss(
    AppDatabase db,
    String kind,
    int recordId,
    int transactionId, {
    DateTime? at,
  }) => db
      .into(db.dismissedMatches)
      .insert(
        DismissedMatchesCompanion.insert(
          kind: kind,
          recordId: recordId,
          transactionId: transactionId,
          answeredAt: Value(at ?? DateTime.now()),
        ),
        mode: InsertMode.insertOrIgnore,
      );

  static String _keyOf(String kind) =>
      kind == planPayment ? notSamePaymentKey : notSameRepaymentKey;

  /// Version 102's copy of what the settings kept into the tables: goals
  /// kept aside, and both kinds of dismissed matches, read as the app read
  /// them. Adds only what is not there yet, so it is safe to run again.
  static Future<void> copyFromSettings(AppDatabase db) async {
    final settings = DriftAppSettingsRepository(db);
    final kept = KeptAsideSettings.fromJson(
      await settings.readJson(keptAsideKey),
    );
    for (final MapEntry(key: id, value: k) in kept.byGoal.entries) {
      await db
          .into(db.keptAsideGoals)
          .insert(
            KeptAsideGoalsCompanion.insert(
              goalId: Value(id),
              gapMinor: Value(k.gapMinor),
              seenDipMinor: Value(k.seenDipMinor),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    for (final kind in [planPayment, handRepayment]) {
      final pairs = (await settings.readJson(_keyOf(kind)))?['pairs'];
      for (final p in pairs is List ? pairs : const []) {
        if (p is! String) continue;
        if (p.split(':') case [final a, final b]) {
          if ((int.tryParse(a), int.tryParse(b)) case (final r?, final t?)) {
            await db
                .into(db.dismissedMatches)
                .insert(
                  DismissedMatchesCompanion.insert(
                    kind: kind,
                    recordId: r,
                    transactionId: t,
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
          }
        }
      }
    }
  }
}
