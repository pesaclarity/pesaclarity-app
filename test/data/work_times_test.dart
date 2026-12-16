// Version 90 (doc 07 V3, approved by the owner 2026-12-16): optional start
// and end on time entries. Minutes, and so amounts, never change because
// of them. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// Takes a current file back to version 89.
const v90Downgrades = [
  'ALTER TABLE hour_entries DROP COLUMN started_at',
  'ALTER TABLE hour_entries DROP COLUMN ended_at',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  final at = DateTime.utc(2026, 11, 2, 9);
  final day = CalendarDate(2026, 11, 2);

  Future<(ConsultingBillingRepository, int)> seed(AppDatabase db) async {
    final repo = ConsultingBillingRepository(db);
    final client = await repo.addClient(
      name: 'Sample Client Ltd',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 60000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    return (repo, client);
  }

  Future<Map<String, Object?>> row(AppDatabase db, int id) async =>
      (await db
              .customSelect(
                'SELECT * FROM hour_entries WHERE id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data;

  test('start and end are kept; minutes and the rate snapshot stay', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final (repo, client) = await seed(db);
    final start = DateTime.utc(2026, 11, 2, 6);
    final id = await repo.logTime(
      clientId: client,
      date: day,
      minutes: 90,
      task: 'Review',
      at: at,
      startedAt: start,
      endedAt: start.add(const Duration(minutes: 90)),
    );
    final before = await row(db, id);
    expect(before['minutes'], 90);
    await repo.setWorkTimes(id, start, start.add(const Duration(hours: 3)));
    final after = await row(db, id);
    expect(after['minutes'], 90, reason: 'minutes stay authoritative');
    expect(after['rate_snapshot_minor'], before['rate_snapshot_minor']);
    await repo.setWorkTimes(id, null, null);
    expect((await row(db, id))['started_at'], isNull);
  });

  test('an end not after its start is refused', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final (repo, client) = await seed(db);
    final t = DateTime.utc(2026, 11, 2, 6);
    expect(
      () => repo.logTime(
        clientId: client,
        date: day,
        minutes: 30,
        task: 'X',
        at: at,
        startedAt: t,
        endedAt: t,
      ),
      throwsArgumentError,
    );
    final id = await repo.logTime(
      clientId: client,
      date: day,
      minutes: 30,
      task: 'X',
      at: at,
    );
    expect(
      () => repo.setWorkTimes(id, t, t.subtract(const Duration(minutes: 1))),
      throwsArgumentError,
    );
  });

  test('stopping the timer keeps its start and end', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final (repo, client) = await seed(db);
    final id = await repo.startTimer(clientId: client, task: 'Call', at: at);
    final end = at.add(const Duration(minutes: 47, seconds: 10));
    expect(await repo.stopTimer(id, at: end), 47);
    final r = await (db.select(
      db.hourEntries,
    )..where((h) => h.id.equals(id))).getSingle();
    expect(r.startedAt!.toUtc(), at);
    expect(r.endedAt!.toUtc(), end);
  });

  test('a version-89 file keeps every entry, gains null times; twice '
      'changes nothing', () async {
    final dir = Directory.systemTemp.createTempSync('v90');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(f));
    final (repo, client) = await seed(db);
    final id = await repo.logTime(
      clientId: client,
      date: day,
      minutes: 120,
      task: 'Build',
      at: at,
    );
    for (final s in v90Downgrades) {
      await db.customStatement(s);
    }
    final before = await row(db, id);
    for (var i = 0; i < 2; i++) {
      await db.customStatement('PRAGMA user_version = 89');
      await db.close();
      db = AppDatabase(NativeDatabase(f));
      final after = {...await row(db, id)};
      expect(
        [after.remove('started_at'), after.remove('ended_at')],
        [null, null],
      );
      expect(after, before);
    }
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    await db.close();
  });
}
