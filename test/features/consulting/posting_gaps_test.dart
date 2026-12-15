import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/application/posting_gaps.dart';
import 'package:pesaclarity/src/features/consulting/presentation/posting_gaps_cards.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

// Mockup 23: what the consulting Books leave out, in Books, with the
// difference review offering no posting action. Synthetic data: two
// on-behalf supplier payments in USD, one with no rate to KES, one paid
// at KES 129.00 per USD.
final _now = DateTime.utc(2026, 11, 27, 9);

/// Two on-behalf supplier payments setup: one in USD paid from a USD
/// account, with or without a rate to KES on the payment.
Future<AppDatabase> seedGaps({required bool withRate}) async {
  final db = openTestDatabase();
  await db.becomeSpace(SpaceKind.business);
  final repo = ConsultingBillingRepository(db);
  final client = await repo.addClient(
    name: 'Northwind Sample',
    defaultCurrency: 'EUR',
    at: _now,
  );
  final usd = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'Sample USD account',
          type: AccountType.bank,
          openingDate: DateTime.utc(2026),
          currency: const Value('USD'),
        ),
      );
  final id = await repo.addExpense(
    clientId: client,
    supplier: 'Lakeside Cloud',
    spentOn: CalendarDate(2026, 10, 3),
    amountMinor: 11600,
    currency: 'USD',
    at: _now,
  );
  await repo.approveExpense(id, amountMinor: 11000, currency: 'EUR');
  await repo.setExpenseBasis(id, 'on_behalf');
  final paid = await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: usd,
          occurredAt: DateTime.utc(2026, 10, 3, 8),
          amountMinor: 11600,
          currency: const Value('USD'),
          direction: TransactionDirection.outflow,
          source: TransactionSource.manual,
          fxRateMicros: Value(withRate ? 7752 : null),
          fxRateCurrency: Value(withRate ? 'KES' : null),
        ),
      );
  await repo.linkExpensePayment(id, transactionId: paid);
  return db;
}

void main() {
  final now = _now;

  Future<void> pump(WidgetTester tester, AppDatabase db) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: ListView(children: const [BooksGapsSection()])),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await settleFrames(tester);
    }
  }

  testAppWidgets('a supplier payment with no rate is listed as not in the '
      'Books, marked Partial, at twice the text size', (tester) async {
    final db = (await tester.runAsync(() => seedGaps(withRate: false)))!;
    await pump(tester, db);
    expect(find.text('NOT IN THE BOOKS YET · 1'), findsOneWidget);
    expect(find.text('Lakeside Cloud · supplier payment'), findsOneWidget);
    expect(find.text('Add rate'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Partial'), 200);
    expect(find.text('Partial'), findsOneWidget);
  });

  testAppWidgets('nothing left out: no card', (tester) async {
    final db = (await tester.runAsync(() => seedGaps(withRate: true)))!;
    final gaps = (await tester.runAsync(
      () => ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      ).read(postingGapsProvider.future),
    ))!;
    expect(gaps.where((g) => g.kind != GapKind.difference), isEmpty);
  });

  testAppWidgets('the difference review offers no posting action', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: ListView(
              children: const [
                _Review(
                  GapItem(
                    kind: GapKind.difference,
                    title: 'Recoverable from clients',
                    detail: 'Meridian Docs: paid and recovered differ',
                    paidMinor: 1900815,
                    recoveredMinor: 2056082,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Recoverable difference'), findsOneWidget);
    expect(find.text('KES 1,552.67 more recovered than paid'), findsOneWidget);
    expect(find.text('Needs a decision'), findsOneWidget);
    expect(find.textContaining('Post'), findsOneWidget); // only the policy note
  });
}

/// A To resolve row on its own, to open the review sheet.
class _Review extends StatelessWidget {
  const _Review(this.item);
  final GapItem item;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () => openGap(context, item),
    child: const Text('Review'),
  );
}
