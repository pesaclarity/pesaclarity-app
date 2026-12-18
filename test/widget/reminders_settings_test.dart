import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/features/reminders/application/reminders_controller.dart';

import '../helpers/fake_reminders.dart';
import '../helpers/test_app.dart';

void main() {
  // Settings › Reminders (Ledger Settings).
  Future<void> openProfile(WidgetTester tester) async {
    await finishOnboarding(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('settings-reminders')));
    await tester.tap(find.byKey(const Key('settings-reminders')));
    await tester.pumpAndSettle();
  }

  // The Reminders switch, not the page's title.
  Future<void> toggleReminders(WidgetTester tester) async {
    final toggle = find.widgetWithText(SwitchListTile, 'Reminders');
    await scrollTo(tester, toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }

  testAppWidgets('turning reminders on shows their settings', (tester) async {
    final db = openTestDatabase();
    final notifications = FakeReminderNotifications();
    await pumpApp(tester, db: db, notifications: notifications);
    await openProfile(tester);

    final toggle = find.widgetWithText(SwitchListTile, 'Reminders');
    await scrollTo(tester, toggle);
    expect(toggle, findsOneWidget);
    expect(find.text('Bills'), findsNothing);

    await toggleReminders(tester);
    expect(notifications.permissionRequests, 1);
    expect(find.text('Bills'), findsOneWidget);
    expect(find.text('Card charges'), findsOneWidget);
    expect(find.text('Payday'), findsOneWidget);
    expect(find.text('1 day before'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('reminders-lead-days')));
    await tester.tap(find.byKey(const Key('reminders-lead-days')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lead-days-3')));
    await tester.pumpAndSettle();
    expect(find.text('3 days before'), findsOneWidget);

    await tapText(tester, 'Daily safe-to-spend');
    expect(find.text('Daily at'), findsOneWidget);

    final saved = await tester.runAsync(
      () =>
          DriftAppSettingsRepository(db)
              .readJson(RemindersController.settingsKey),
    );
    expect(saved, containsPair('enabled', true));
    expect(saved, containsPair('leadDays', 3));
    expect(saved, containsPair('dailySafeToSpend', true));
  });

  testAppWidgets('a refused permission keeps reminders off', (tester) async {
    await pumpApp(
      tester,
      db: openTestDatabase(),
      notifications: FakeReminderNotifications(grant: false),
    );
    await openProfile(tester);

    await toggleReminders(tester);
    expect(find.text('Bills'), findsNothing);
    expect(
      find.text(
        'Allow notifications for Pesa Clarity in phone settings to get '
        'reminders.',
      ),
      findsOneWidget,
    );
    final tile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Reminders'),
    );
    expect(tile.value, isFalse);
  });
}
