import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';
import 'balances_harness.dart';
import 'gap_resolution_test.dart' show openGap;

/// M-Pesa said 200; a 60 kiosk payment came by message and the same 60
/// was also typed in by hand; then 150 came in and M-Pesa said 290. The hand copy is in
/// the book but not on the account: Delete removes it with a reason.
Future<(int, int)> seedCopy(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: eat(2026, 11, 1, 0),
          institutionId: const Value('mpesa'),
        ),
      );
  final repo = DriftTransactionsRepository(db);
  await repo.addNew([
    TransactionsCompanion.insert(
      accountId: mpesa,
      occurredAt: eat(2026, 11, 8, 9),
      amountMinor: kes(200),
      direction: TransactionDirection.inflow,
      kind: const Value(TransactionKind.received),
      counterpartyName: const Value('EXAMPLE FRIEND'),
      source: TransactionSource.sms,
      dedupeKey: const Value('copy-0'),
      receiptNo: const Value('TST0000400'),
      balanceAfterMinor: Value(kes(200)),
    ),
    TransactionsCompanion.insert(
      accountId: mpesa,
      occurredAt: eat(2026, 11, 8, 13, 7),
      amountMinor: kes(60),
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.till),
      counterpartyName: const Value('EXAMPLE KIOSK'),
      source: TransactionSource.sms,
      dedupeKey: const Value('copy-1'),
      receiptNo: const Value('TST0000401'),
    ),
    TransactionsCompanion.insert(
      accountId: mpesa,
      occurredAt: eat(2026, 11, 8, 17, 22),
      amountMinor: kes(150),
      direction: TransactionDirection.inflow,
      kind: const Value(TransactionKind.received),
      counterpartyName: const Value('EXAMPLE PERSON'),
      source: TransactionSource.sms,
      dedupeKey: const Value('copy-2'),
      receiptNo: const Value('TST0000402'),
      balanceAfterMinor: Value(kes(290)),
    ),
  ]);
  final copy = await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: eat(2026, 11, 8, 15),
          amountMinor: kes(60),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          counterpartyName: const Value('EXAMPLE KIOSK'),
          source: TransactionSource.manual,
        ),
      );
  return (mpesa, copy);
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  testAppWidgets('Delete asks why, keeps the copy in Recently deleted with '
      'the reason, and the balances add up', (tester) async {
    final (_, copy) = (await tester.runAsync(() => seedCopy(db)))!;
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);

    final delete = find.byKey(Key('gap-delete-$copy'));
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    // No reason, nothing deleted.
    await tester.tap(find.byKey(const Key('reason-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reason-field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('reason-field')),
      'typed in twice',
    );
    await tester.tap(find.byKey(const Key('reason-save')));
    await settle(tester);

    final left = (await tester.runAsync(
      () => db.select(db.transactions).get(),
    ))!;
    expect(left.map((r) => r.id), isNot(contains(copy)));
    final kept = (await tester.runAsync(
      () => db.select(db.deletedTransactions).get(),
    ))!;
    expect(kept.single.transactionId, copy);
    expect(kept.single.snapshot, contains('Balance check: typed in twice'));
    // Book now follows the account: 200 - 60 + 150 = 290.
    expect(find.text('Everything adds up'), findsOneWidget);
  });
}
