import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/spaces/space.dart';
import '../repositories/journal_repository.dart';
import 'app_database.dart';
import 'connection.dart';
import 'database_key_store.dart';
import 'upgrade_guard.dart';

export 'database_key_store.dart' show ReleasedDatabaseKey;
export 'upgrade_guard.dart' show UpgradeFailure, UpgradeState;

class UpgradeStatus extends Notifier<UpgradeState> {
  @override
  UpgradeState build() => const UpgradeState();

  void failed(String spaceId, UpgradeFailure failure) => state = UpgradeState(
    failure: failure,
    spaceId: spaceId,
    flagged: state.flagged,
    differences: state.differences,
  );

  void opened() => state = UpgradeState(
    flagged: state.flagged,
    differences: state.differences,
  );

  /// A check after an upgrade of [spaceId] found [differences].
  void differed(String spaceId, List<String> differences) => state =
      UpgradeState(spaceId: spaceId, flagged: true, differences: differences);

  /// The person has seen the warning.
  void seen() => state = const UpgradeState();

  /// Clears a failure before trying again.
  void retrying() => state = UpgradeState(
    flagged: state.flagged,
    differences: state.differences,
  );
}

final upgradeStatusProvider = NotifierProvider<UpgradeStatus, UpgradeState>(
  UpgradeStatus.new,
);

UpgradeGuard _guard(Ref ref, String spaceId) => UpgradeGuard(
  onFailure: (f) => ref.read(upgradeStatusProvider.notifier).failed(spaceId, f),
  onOpened: ({required upgraded}) =>
      ref.read(upgradeStatusProvider.notifier).opened(),
  onDifferences: (d) =>
      ref.read(upgradeStatusProvider.notifier).differed(spaceId, d),
);

final releasedDatabaseKeyProvider = Provider<ReleasedDatabaseKey>(
  (ref) => ReleasedDatabaseKey(),
);

final databaseKeyStoreProvider = Provider<DatabaseKeyStore>(
  (ref) => UnlockedDatabaseKeyStore(ref.watch(releasedDatabaseKeyProvider)),
);

/// Coordinates replacing the database file while the app is running.
final databaseFileLockProvider = Provider<DatabaseFileLock>(
  (ref) => DatabaseFileLock(),
);

/// The space whose database is open. `main` starts it from the space open
/// when the app last closed.
class ActiveSpaceId extends Notifier<String> {
  ActiveSpaceId([this._initial = personalSpaceId]);

  final String _initial;

  @override
  String build() => _initial;

  /// Opens [spaceId]'s database in place of the current one.
  Future<void> switchTo(String spaceId) async {
    if (spaceId == state) return;
    await ref.read(activeSpaceStoreProvider).write(spaceId);
    state = spaceId;
  }
}

final activeSpaceIdProvider = NotifierProvider<ActiveSpaceId, String>(
  ActiveSpaceId.new,
);

/// Remembers the open space between launches, and where to open.
class ActiveSpaceStore {
  const ActiveSpaceStore();

  Future<void> write(String spaceId) => writeActiveSpaceId(spaceId);

  Future<void> writeOpenChoice(String choice) => writeOpenSpaceChoice(choice);
}

/// Where the app opens: [openLastSpace], [askForSpace] or a space id.
class OpenSpaceChoice extends Notifier<String> {
  OpenSpaceChoice([this._initial = openLastSpace]);

  final String _initial;

  @override
  String build() => _initial;

  Future<void> choose(String choice) async {
    await ref.read(activeSpaceStoreProvider).writeOpenChoice(choice);
    state = choice;
  }
}

final openSpaceChoiceProvider = NotifierProvider<OpenSpaceChoice, String>(
  OpenSpaceChoice.new,
);

/// Whether "Which space?" still has to be asked on this launch.
class SpaceQuestion extends Notifier<bool> {
  SpaceQuestion([this._initial = false]);

  final bool _initial;

  @override
  bool build() => _initial;

  void answered() => state = false;
}

final spaceQuestionProvider = NotifierProvider<SpaceQuestion, bool>(
  SpaceQuestion.new,
);

final activeSpaceStoreProvider = Provider<ActiveSpaceStore>(
  (ref) => const ActiveSpaceStore(),
);

/// Personal's database, which also keeps app-wide settings and the list of
/// spaces.
final personalDatabaseProvider = Provider<AppDatabase>((ref) {
  final lock = ref.watch(databaseFileLockProvider);
  final db = openEncryptedDatabase(
    ref.watch(databaseKeyStoreProvider),
    beforeOpen: () => lock.readyToOpen(personalSpaceId),
    guard: _guard(ref, personalSpaceId),
  );
  _keepJournal(ref, db, lock, personalSpaceId);
  return db;
});

/// Keeps [db]'s journal posted while it is open, then closes it.
///
/// Until the last sync has ended and [db] is closed, no other connection
/// opens [spaceId]'s file ([DatabaseFileLock.leaving], DB-17).
void _keepJournal(
  Ref ref,
  AppDatabase db,
  DatabaseFileLock lock,
  String spaceId,
) {
  final keeper = JournalKeeper(db)..start();
  ref.onDispose(
    () =>
        lock.leaving(spaceId, keeper.stop().whenComplete(() => lock.close(db))),
  );
}

/// The open space's database. Override in tests with an in-memory database.
///
/// It opens on first use, which the router holds back until app lock has
/// released the key.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final spaceId = ref.watch(activeSpaceIdProvider);
  if (spaceId == personalSpaceId) return ref.watch(personalDatabaseProvider);
  final lock = ref.watch(databaseFileLockProvider);
  final db = openEncryptedDatabase(
    ref.watch(databaseKeyStoreProvider),
    beforeOpen: () => lock.readyToOpen(spaceId),
    spaceId: spaceId,
    guard: _guard(ref, spaceId),
  );
  _keepJournal(ref, db, lock, spaceId);
  return db;
});

/// The database for app-wide settings: Personal's, whichever space is open.
final mainDatabaseProvider = Provider<AppDatabase>(
  (ref) => ref.watch(activeSpaceIdProvider) == personalSpaceId
      ? ref.watch(appDatabaseProvider)
      : ref.watch(personalDatabaseProvider),
);

/// Holds new database connections while the file is being swapped or a
/// connection to it is being left, and closes each connection exactly once.
///
/// Two connections to one file in this app never wait for each other: the
/// SQLite here answers "database is locked" (SQLITE_BUSY) at once, so a
/// read on a second connection that meets a commit on the first fails, and
/// so does the commit. When the app leaves a space, its connection still
/// ends its last journal sync and ledger job, then closes; a new
/// connection to that file waits until it has ([leaving], [readyToOpen];
/// DB-17).
class DatabaseFileLock {
  final _closing = Expando<Future<void>>();
  final _working = Expando<Set<Future<void>>>();
  final _leaving = <String, Set<Future<void>>>{};
  Completer<void>? _held;

  /// Completes once no swap is in progress.
  Future<void> waitUntilFree() async {
    while (_held != null) {
      await _held!.future;
    }
  }

  /// Completes once a new connection may open [spaceId]'s file: no swap is
  /// in progress and no connection to it is being left.
  Future<void> readyToOpen(String spaceId) async {
    await waitUntilFree();
    await untilLeft(spaceId);
  }

  /// Closes [db] once the work under way on it ([working]) has ended, or
  /// returns the close already under way.
  Future<void> close(AppDatabase db) => _closing[db] ??= _closeWhenIdle(db);

  Future<void> _closeWhenIdle(AppDatabase db) async {
    for (var work = _working[db]; work != null && work.isNotEmpty;) {
      await Future.wait([...work]);
      work = _working[db];
    }
    await db.close();
  }

  /// Notes that [work] writes on [db]: a [close] waits for it to end, so a
  /// ledger job's commit is not cut off. Returns [work].
  Future<T> working<T>(AppDatabase db, Future<T> work) {
    final all = _working[db] ??= {};
    late final Future<void> tracked;
    tracked = work
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => all.remove(tracked));
    all.add(tracked);
    return work;
  }

  /// Holds new connections to [spaceId]'s file until [work] has ended: the
  /// last writes and the close of a connection the app is leaving.
  void leaving(String spaceId, Future<void> work) {
    final all = _leaving.putIfAbsent(spaceId, () => {});
    late final Future<void> tracked;
    tracked = work
        .catchError((Object error) {
          if (kDebugMode) debugPrint('Leaving $spaceId failed: $error');
        })
        .whenComplete(() {
          all.remove(tracked);
          if (all.isEmpty && identical(_leaving[spaceId], all)) {
            _leaving.remove(spaceId);
          }
        });
    all.add(tracked);
  }

  /// Completes once no connection to [spaceId]'s file is being left.
  Future<void> untilLeft(String spaceId) async {
    for (var work = _leaving[spaceId]; work != null && work.isNotEmpty;) {
      await Future.wait([...work]);
      work = _leaving[spaceId];
    }
  }

  /// Holds new connections until the returned callback is called.
  void Function() hold() {
    if (_held != null) throw StateError('The database is already held.');
    final held = _held = Completer<void>();
    return () {
      _held = null;
      held.complete();
    };
  }
}
