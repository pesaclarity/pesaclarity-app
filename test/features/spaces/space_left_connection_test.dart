// DB-17: a space the app has just left may still be ending a write on its
// own connection (its journal sync, a ledger job). Nothing opens a second
// connection to its file until that write has committed and the
// connection has closed: the SQLite here answers "database is locked" at
// once when a read on a second connection meets a commit on the first, and
// then both fail. Made-up data only.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/database/space_databases.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/institutions_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../../helpers/spaces_harness.dart';
import '../../helpers/test_app.dart';

/// A [Ref] for a [LedgerJobs] made by hand.
final _refProvider = Provider<Ref>((ref) => ref);

const _key = 'example.leaving';

void main() {
  test('switching to Personal while a shop job is still writing: the shop '
      'file is read only once that write has committed and its connection '
      'has closed', () async {
    final (c, _) = await spacesOnFiles(clock: () => DateTime.utc(2026, 11, 20));
    final shop = await c
        .read(spacesProvider.notifier)
        .add('First shop', SpaceKind.business);
    await c
        .read(institutionsRepositoryProvider)
        .setSelected('kcb', selected: true);

    // A ledger job of the shop's, half way through a write: it has written
    // and not yet committed.
    final entered = Completer<void>();
    final release = Completer<void>();
    final jobs = LedgerJobs(
      c.read(_refProvider),
      onOpen: const [],
      onChange: [
        (
          name: 'a slow write',
          run: (read) async {
            if (entered.isCompleted) return;
            final db = read(appDatabaseProvider);
            await db.transaction(() async {
              await DriftAppSettingsRepository(db).writeJson(_key, {'n': 7});
              entered.complete();
              await release.future;
            });
          },
        ),
      ],
    );
    addTearDown(jobs.stop);
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final running = jobs.run();
    await entered.future;

    await c.read(activeSpaceIdProvider.notifier).switchTo(personalSpaceId);
    var asked = false;
    final selecting = c
        .read(institutionsRepositoryProvider)
        .setSelected('kcb', selected: true)
        .whenComplete(() => asked = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // Before the fix the shop's file was opened a second time at once and
    // read beside the open write.
    expect(asked, isFalse, reason: 'the shop file waits for its last write');

    release.complete();
    await running;
    await selecting;
    await c.read(databaseFileLockProvider).untilLeft(shop);

    // The shop still reads kcb, so Personal leaves it off, and the job's
    // write was committed, not lost.
    expect(await c.read(institutionsRepositoryProvider).selectedIds(), isEmpty);
    final (db, close) = await c.read(spaceDatabasesProvider).open(shop);
    addTearDown(() async {
      if (close) await db.close();
    });
    expect(await DriftAppSettingsRepository(db).readJson(_key), {'n': 7});
    expect(await DriftInstitutionsRepository(db).selectedIds(), {'kcb'});
  });

  group('DatabaseFileLock', () {
    test('a new connection to a file waits for the one being left', () async {
      final lock = DatabaseFileLock();
      final leave = Completer<void>();
      lock.leaving('shop1', leave.future);
      var ready = false;
      final opening = lock
          .readyToOpen('shop1')
          .whenComplete(() => ready = true);
      // Another space's file is free.
      await lock.readyToOpen('shop2');
      await pumpEventQueue();
      expect(ready, isFalse);
      leave.complete();
      await opening;
      expect(ready, isTrue);
    });

    test('a failed leave still frees the file', () async {
      final lock = DatabaseFileLock();
      lock.leaving('shop1', Future<void>.error(StateError('EXAMPLE')));
      await lock.untilLeft('shop1');
    });

    test('closing a connection waits for the write under way on it', () async {
      final lock = DatabaseFileLock();
      final AppDatabase db = openTestDatabase();
      final release = Completer<void>();
      final write = lock.working(
        db,
        db.transaction(() async {
          await DriftAppSettingsRepository(db).writeJson(_key, {'n': 3});
          await release.future;
          return DriftAppSettingsRepository(db).readJson(_key);
        }),
      );
      var closed = false;
      final closing = lock.close(db).whenComplete(() => closed = true);
      await pumpEventQueue();
      expect(closed, isFalse);
      release.complete();
      expect(await write, {'n': 3});
      await closing;
      expect(closed, isTrue);
    });
  });
}
