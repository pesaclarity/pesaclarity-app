// Repository reads and edits behind the consulting screens: timer, entry
// edits and copy last week. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 11, 2, 9);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int client;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    client = await repo.addClient(
      name: 'Sample Client Ltd',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
  });
  tearDown(() => db.close());

  Future<int> log(CalendarDate day, int minutes, [String task = 'Work']) =>
      repo.logTime(
        clientId: client,
        date: day,
        minutes: minutes,
        task: task,
        at: at,
      );

  group('timer', () {
    test('runs one at a time and stops at the exact minutes', () async {
      final start = DateTime(2026, 11, 2, 9);
      final id = await repo.startTimer(
        clientId: client,
        task: 'Call',
        at: start,
      );
      expect((await repo.runningTimer())!.id, id);
      await expectLater(
        repo.startTimer(clientId: client, task: 'Other', at: start),
        throwsStateError,
      );
      final minutes = await repo.stopTimer(
        id,
        at: start.add(const Duration(minutes: 47, seconds: 20)),
      );
      expect(minutes, 47);
      expect(await repo.runningTimer(), isNull);
      await expectLater(repo.stopTimer(id, at: start), throwsStateError);
    });

    test('a short run counts as one minute', () async {
      final start = DateTime(2026, 11, 2, 9);
      final id = await repo.startTimer(clientId: client, task: 'T', at: start);
      expect(
        await repo.stopTimer(id, at: start.add(const Duration(seconds: 5))),
        1,
      );
    });

    test('a running timer is never drafted or priced', () async {
      await log(CalendarDate(2026, 11, 2), 240);
      await repo.startTimer(
        clientId: client,
        task: 'Running',
        at: DateTime(2026, 11, 2, 14),
      );
      final p = await repo.position(client, 'EUR');
      expect(p.earnedMinor, 3000);
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov',
        at: at,
      );
      final billed = await (db.select(
        db.hourEntries,
      )..where((h) => h.invoiceId.equals(id))).get();
      expect([for (final h in billed) h.minutes], [240]);
    });
  });

  group('entries', () {
    test('listed by day for a range and a client', () async {
      final a = await log(CalendarDate(2026, 11, 3), 60);
      final b = await log(CalendarDate(2026, 11, 2), 30);
      await log(CalendarDate(2026, 11, 10), 30);
      final list = await repo.entries(
        from: CalendarDate(2026, 11, 2),
        to: CalendarDate(2026, 11, 3),
        clientId: client,
      );
      expect([for (final h in list) h.id], [b, a]);
      expect(await repo.clients(), hasLength(1));
    });

    test('unbilled entries edit and delete; billed ones are kept', () async {
      final a = await log(CalendarDate(2026, 11, 3), 60);
      final b = await log(CalendarDate(2026, 11, 4), 60);
      await repo.editEntries([a], minutes: 90, task: 'Review');
      final edited = (await repo.entries(
        from: CalendarDate(2026, 11, 3),
        to: CalendarDate(2026, 11, 3),
      )).single;
      expect((edited.minutes, edited.task), (90, 'Review'));
      await expectLater(repo.editEntries([a], minutes: 0), throwsArgumentError);
      await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 3),
        to: CalendarDate(2026, 11, 3),
        requestId: 'one-day',
        at: at,
      );
      await expectLater(repo.editEntries([a], minutes: 30), throwsStateError);
      await expectLater(repo.deleteEntries([a, b]), throwsStateError);
      await repo.deleteEntries([b]);
      expect(
        await repo.entries(
          from: CalendarDate(2026, 11, 4),
          to: CalendarDate(2026, 11, 4),
        ),
        isEmpty,
      );
    });

    test('copy last week day for day, skipping a running timer', () async {
      await log(CalendarDate(2026, 11, 2), 420, 'Mon');
      await log(CalendarDate(2026, 11, 6), 375, 'Fri');
      await repo.startTimer(
        clientId: client,
        task: 'Running',
        at: DateTime(2026, 11, 4, 9),
      );
      final ids = await repo.copyLastWeek(
        weekStart: CalendarDate(2026, 11, 9),
        at: at,
      );
      expect(ids, hasLength(2));
      final copied = await repo.entries(
        from: CalendarDate(2026, 11, 9),
        to: CalendarDate(2026, 11, 15),
      );
      expect(
        [for (final h in copied) (CalendarDate.local(h.day).day, h.minutes)],
        [(9, 420), (13, 375)],
      );
    });

    test('the rate in force on a day, with its start', () async {
      await repo.addDayRate(
        clientId: client,
        amountMinor: 7500,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 11, 15),
        at: at,
      );
      expect(
        (await repo.rateOn(client, CalendarDate(2026, 11, 14)))!.amountMinor,
        6000,
      );
      expect(
        (await repo.rateOn(client, CalendarDate(2026, 11, 15)))!.amountMinor,
        7500,
      );
      expect(await repo.rateOn(client, CalendarDate(2025, 12, 31)), isNull);
    });
  });
}
