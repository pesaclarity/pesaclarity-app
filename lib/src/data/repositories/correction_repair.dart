import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'app_settings_repository.dart';
import 'savings_links.dart';

/// Where a space's settings note that [stateSameMinuteCorrections] ran.
const sameMinuteCorrectionsKey = 'ledger.sameMinuteCorrections';

/// Gives each correction an earlier version recorded for a gap between two
/// balances printed in the same minute the later balance it was for, as
/// "It's just a correction" now records it. Such a correction had to take
/// the time of both, sorted after the later balance, and left the gap
/// open with another at the next message. One is told by that time: a
/// correction stating no balance, at the very time of two or more messages
/// on its account that print one, recorded after them. Returns how many it
/// changed.
Future<int> stateSameMinuteCorrections(AppDatabase db) async {
  final t = db.transactions;
  final corrections =
      await (db.select(t)..where(
            (t) =>
                t.kind.equalsValue(TransactionKind.correction) &
                t.source.equalsValue(TransactionSource.manual) &
                t.balanceAfterMinor.isNull(),
          ))
          .get();
  var changed = 0;
  for (final c in corrections) {
    if (await isSavingsEntry(db, c.id)) continue;
    final before =
        await (db.select(t)
              ..where(
                (t) =>
                    t.accountId.equals(c.accountId) &
                    t.occurredAt.equals(c.occurredAt) &
                    t.id.isSmallerThanValue(c.id) &
                    t.balanceAfterMinor.isNotNull() &
                    (t.kind.isNull() |
                        t.kind.equalsValue(TransactionKind.correction).not()),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.id)]))
            .get();
    if (before.length < 2) continue;
    await (db.update(t)..where((t) => t.id.equals(c.id))).write(
      TransactionsCompanion(
        balanceAfterMinor: Value(before.first.balanceAfterMinor),
      ),
    );
    changed++;
  }
  return changed;
}

/// Runs [stateSameMinuteCorrections] once per space.
Future<int?> stateSameMinuteCorrectionsOnce(AppDatabase db) async {
  final settings = DriftAppSettingsRepository(db);
  if (await settings.readJson(sameMinuteCorrectionsKey) != null) return null;
  final changed = await stateSameMinuteCorrections(db);
  await settings.writeJson(sameMinuteCorrectionsKey, {'done': true});
  return changed;
}
