import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/day_closes_repository.dart';
import 'package:pesaclarity/src/domain/close/day_close.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// A day close is one a day whatever the time zone in force when it was
// saved or read: the time zone can change between sessions.
void main() {
  tearDown(UserTimeZone.resetToDevice);

  final day = CalendarDate(2026, 11, 5);
  DayClose close(int counted) =>
      DayClose(day: day, expectedMinor: 100000, countedMinor: counted);

  test('a close saved at UTC+3 is found at UTC+0 and at UTC-5, and saving it '
      'again replaces it', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final closes = DriftDayClosesRepository(db);

    UserTimeZone.set(const Duration(hours: 3));
    await closes.save(close(99000), at: DateTime.utc(2026, 11, 5, 17));

    for (final hours in [0, -5]) {
      UserTimeZone.set(Duration(hours: hours));
      expect((await closes.on(day))?.countedMinor, 99000);
      expect([for (final c in await closes.since(day)) c.day], [day]);
    }
    await closes.save(close(100000), at: DateTime.utc(2026, 11, 5, 18));
    expect(await db.select(db.dayCloses).get(), hasLength(1));
    expect((await closes.on(day))?.countedMinor, 100000);
  });

  test('version 64 keeps each close at its day, the later of two', () async {
    final dir = await Directory.systemTemp.createTemp('pesaclarity_closes');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/old.sqlite');

    // As version 63 kept them: at the start of the day at the offset of the
    // session that saved each. 5 Nov at UTC+3 and again at UTC+0, and
    // 6 Nov at UTC-5.
    int seconds(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;
    final old = AppDatabase(NativeDatabase(file));
    for (final (at, counted, closedAt) in [
      (DateTime.utc(2026, 11, 4, 21), 99000, DateTime.utc(2026, 11, 5, 17)),
      (DateTime.utc(2026, 11, 5), 100000, DateTime.utc(2026, 11, 5, 18)),
      (DateTime.utc(2026, 11, 6, 5), 50000, DateTime.utc(2026, 11, 6, 20)),
    ]) {
      await old.customStatement(
        'INSERT INTO day_closes (day, expected_minor, counted_minor, '
        'closed_at) VALUES (?, 100000, ?, ?)',
        [seconds(at), counted, seconds(closedAt)],
      );
    }
    await old.customStatement('PRAGMA user_version = 63');
    await old.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    UserTimeZone.set(const Duration(hours: 3));
    final closes = await DriftDayClosesRepository(db)
        .since(CalendarDate(2026, 11, 1));
    expect(
      [for (final c in closes) (c.day, c.countedMinor)],
      [(CalendarDate(2026, 11, 6), 50000), (day, 100000)],
    );
  });
}
