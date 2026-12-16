// Mockup 13 A and B (Leakage review), approved, with synthetic data, for
// the accessibility check and docs/audit/screenshots.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/insights/presentation/leakage_review_screen.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';
import 'harness.dart';

Future<Widget> _review(WidgetTester tester) async {
  final db = openTestDatabase();
  await tester.runAsync(() async {
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 1, 1, 0),
          ),
        );
    Future<void> out(
      DateTime at,
      int amount,
      TransactionKind kind, {
      int fee = 0,
      String? receipt,
      String? to,
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: at,
            amountMinor: amount,
            feeMinor: Value(fee),
            direction: TransactionDirection.outflow,
            kind: Value(kind),
            counterpartyValue: Value(to),
            counterpartyName: Value(to == null ? null : 'Naivas Westlands'),
            receiptNo: Value(receipt),
            source: TransactionSource.sms,
          ),
        );
    // R1: one charge taken twice.
    await out(
      eat(2026, 11, 9, 14, 2),
      125000,
      TransactionKind.till,
      receipt: 'SKL4H2X9QA',
      to: '512345',
    );
    await out(
      eat(2026, 11, 9, 14, 5),
      125000,
      TransactionKind.till,
      receipt: 'SKL4H3B1ZC',
      to: '512345',
    );
    // R4: six withdrawals, KES 174 in fees.
    for (var i = 0; i < 6; i++) {
      await out(
        eat(2026, 11, 2 + i * 4, 10),
        i == 5 ? 500000 : 100000,
        TransactionKind.withdrawal,
        fee: i == 5 ? 8700 : 1740,
        receipt: 'SKW${i}A1B2C3',
      );
    }
    // R5: Fuliza in 3 of the last 4 months.
    for (final (m, fee) in [(9, 10600), (10, 10600), (11, 10600)]) {
      await out(
        eat(2026, m, 6, 8),
        100000,
        TransactionKind.fulizaDraw,
        fee: fee,
        receipt: 'SKF${m}X1Y2Z3',
      );
    }
  });
  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => eat(2026, 11, 20, 12)),
    ],
    child: shotApp(const LeakageReviewScreen()),
  );
}

void main() {
  screenshot('leakage-review', (tester) async {
    await tester.pumpWidget(await _review(tester));
    await settleFrames(tester);
    await snap(tester);
  });
  screenshot('leakage-evidence', (tester) async {
    await tester.pumpWidget(await _review(tester));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('leakage-finding-0')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    await snap(tester);
  });
}
