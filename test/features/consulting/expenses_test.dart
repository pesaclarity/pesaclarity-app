import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/expenses_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// A synthetic EUR client with one USD supplier cost, Lakeside Cloud
/// USD 116.00 on 3 Nov 2026.
Future<(int, int)> sampleExpense(
  WidgetTester tester,
  AppDatabase db,
  DateTime at,
) async {
  late (int, int) out;
  await tester.runAsync(() async {
    final repo = ConsultingBillingRepository(db);
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: at,
    );
    final id = await repo.addExpense(
      clientId: client,
      supplier: 'Lakeside Cloud Ltd',
      spentOn: CalendarDate(2026, 11, 3),
      amountMinor: 11600,
      currency: 'USD',
      taxMinor: 1600,
      at: at,
    );
    out = (client, id);
  });
  return out;
}

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 20, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const ExpensesScreen()),
      ),
    );
    await settleFrames(tester);
  }

  testAppWidgets('approved for what the client pays, no rate assumed', (
    tester,
  ) async {
    final (_, id) = await sampleExpense(tester, db, now);
    await pump(tester);
    expect(find.text('Lakeside Cloud Ltd'), findsOneWidget);
    expect(find.text('Recorded'), findsOneWidget);
    await tester.tap(find.text('Lakeside Cloud Ltd'));
    await settleFrames(tester);
    expect(
      find.text(
        'In the invoice currency, typed from the client-approved amount. '
        'No rate is assumed.',
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('approve-amount')), '109.86');
    await tester.pump();
    expect(find.text('Approve EUR 109.86'), findsOneWidget);
    await tester.tap(find.byKey(const Key('approve-save')));
    await settleFrames(tester);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('EUR 109.86'), findsNWidgets(2)); // the line and total
    final e = await tester.runAsync(
      () => ConsultingBillingRepository(db).expense(id),
    );
    expect(e!.amountMinor, 11600, reason: 'the original is kept as given');
    expect(e.reimbursedMinor, 10986);
    expect(e.reimbursedCurrency, 'EUR');
  });

  testAppWidgets('the same cost again is flagged before it is saved', (
    tester,
  ) async {
    final (client, _) = await sampleExpense(tester, db, now);
    // The same cost on today's date, already on file.
    await tester.runAsync(
      () => ConsultingBillingRepository(db).addExpense(
        clientId: client,
        supplier: 'Lakeside Cloud Ltd',
        spentOn: CalendarDate(2026, 11, 20),
        amountMinor: 11600,
        currency: 'USD',
        at: now,
      ),
    );
    await pump(tester);
    await tester.tap(find.byKey(const Key('expenses-add')));
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('expense-supplier')),
      'lakeside cloud ltd',
    );
    await tester.enterText(find.byKey(const Key('expense-amount')), '116.00');
    await tester.ensureVisible(find.byKey(const Key('expense-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('expense-save')));
    await settleFrames(tester);
    expect(find.text('Already claimed?'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expense-not-duplicate')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('expense-not-duplicate')));
    await settleFrames(tester);
    expect(find.text('Recorded'), findsNWidgets(3));
  });

  testAppWidgets('a new cost is recorded as given', (tester) async {
    await sampleExpense(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(const Key('expenses-add')));
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('expense-supplier')),
      'Meridian Docs Inc',
    );
    await tester.enterText(find.byKey(const Key('expense-amount')), '147.35');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('expense-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('expense-save')));
    await settleFrames(tester);
    expect(find.text('Meridian Docs Inc'), findsOneWidget);
    expect(find.text('USD 147.35'), findsOneWidget);
  });

  testAppWidgets('the basis is chosen by the person and shown', (tester) async {
    final (_, id) = await sampleExpense(tester, db, now);
    await pump(tester);
    expect(find.text('Basis not set'), findsOneWidget);
    await tester.tap(find.text('Lakeside Cloud Ltd'));
    await settleFrames(tester);
    expect(
      find.textContaining('the Books hold it apart as "to classify"'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('approve-amount')), '109.86');
    await tester.tap(find.byKey(const Key('basis-on_behalf')));
    await tester.pump();
    expect(find.textContaining('never income'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('approve-save')));
    await tester.tap(find.byKey(const Key('approve-save')));
    await settleFrames(tester);
    expect(find.text("Paid on the client's behalf"), findsOneWidget);
    final e = await tester.runAsync(
      () => ConsultingBillingRepository(db).expense(id),
    );
    expect(e!.basis, 'on_behalf');
  });
}
