// Work calendar (doc 07 V3): Day, Week and Month, start and end, and the
// timer. Synthetic data.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/time/work_calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/work_calendar_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 16, 12);
  final today = CalendarDate.local(now);
  setUp(() => db = openTestDatabase());

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settleFrames(tester);
  }

  testAppWidgets('V3: spans, start and end, and the running timer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late int logged;
    late int timer;
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      final client = await repo.addClient(
        name: 'Sample Client Ltd',
        defaultCurrency: 'EUR',
        at: now,
      );
      await repo.addDayRate(
        clientId: client,
        amountMinor: 60000,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 1, 1),
        at: now,
      );
      logged = await repo.logTime(
        clientId: client,
        date: today,
        minutes: 90,
        task: 'Review',
        at: now,
      );
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 12, 2),
        minutes: 60,
        task: 'Earlier',
        at: now,
      );
      timer = await repo.startTimer(
        clientId: client,
        task: 'Call',
        at: now.subtract(const Duration(minutes: 20)),
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const WorkCalendarScreen(),
        ),
      ),
    );
    await wait(tester);
    expect(find.text('Total 1h 30m'), findsOneWidget, reason: 'week');
    expect(find.byKey(const Key('timer-stop')), findsOneWidget);
    expect(find.byKey(Key('calendar-entry-$timer')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendar-span-month')));
    await wait(tester);
    expect(find.text('Total 2h 30m'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendar-span-day')));
    await wait(tester);
    expect(find.text('Total 1h 30m'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendar-prev')));
    await wait(tester);
    expect(find.text('No time logged here.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendar-next')));
    await wait(tester);

    await tester.tap(find.byKey(Key('calendar-entry-$logged')));
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('times-start')), '10:00');
    await tester.enterText(find.byKey(const Key('times-end')), '09:00');
    await tester.tap(find.byKey(const Key('times-save')));
    await wait(tester);
    expect(find.text('End must be after start'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('times-end')), '11:30');
    await tester.tap(find.byKey(const Key('times-save')));
    await wait(tester);
    await wait(tester);
    expect(find.textContaining('10:00–11:30'), findsOneWidget);
    final r = await tester.runAsync(
      () => (db.select(
        db.hourEntries,
      )..where((h) => h.id.equals(logged))).getSingle(),
    );
    expect(r!.minutes, 90);
    expect(clockTime(r.startedAt!), '10:00');

    await tester.tap(find.byKey(const Key('timer-stop')));
    await wait(tester);
    await wait(tester);
    expect(find.byKey(const Key('calendar-timer')), findsOneWidget);
    final from = clockTime(now.subtract(const Duration(minutes: 20)));
    expect(find.textContaining('$from–${clockTime(now)}'), findsOneWidget);
  });
}
