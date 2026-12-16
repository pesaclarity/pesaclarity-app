// Insights › Leakage › Review (mockup 13 A, B). Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/insights/presentation/leakage_review_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a duplicate charge shows its rule and evidence, and confirming '
      'it leaves the queue', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() async {
      final account = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: DateTime.utc(2026),
            ),
          );
      for (final (minute, receipt) in [(2, 'SKL4H2X9QA'), (5, 'SKL4H3B1ZC')]) {
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: account,
                occurredAt: DateTime.utc(2026, 10, 9, 11, minute),
                amountMinor: 125000,
                direction: TransactionDirection.outflow,
                kind: const Value(TransactionKind.till),
                counterpartyValue: const Value('512345'),
                counterpartyName: const Value('Duka Moja'),
                receiptNo: Value(receipt),
                source: TransactionSource.sms,
              ),
            );
      }
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 15)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const LeakageReviewScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('1 potential · KES 1,250'), findsOneWidget);
    expect(find.text('Duplicate charge?'), findsOneWidget);
    expect(find.text('R1'), findsOneWidget);
    expect(find.textContaining('Duka Moja KES 1,250 twice'), findsOneWidget);

    await tester.tap(find.byKey(const Key('leakage-finding-0')));
    await _settle(tester);
    expect(
      find.text('Same payee and amount within 10 minutes, different receipts.'),
      findsOneWidget,
    );
    expect(find.textContaining('SKL4H2X9QA'), findsOneWidget);
    expect(find.textContaining('SKL4H3B1ZC'), findsOneWidget);

    await tester.tap(find.byKey(const Key('leakage-confirm')));
    await _settle(tester);
    expect(find.text('Nothing to review'), findsOneWidget);

    final rows = await tester.runAsync(
      () => db.select(db.leakageAssessments).get(),
    );
    expect(rows!.single.state, 'confirmed');
  });
}
