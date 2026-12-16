// SC-7 leakage assessments (12-leakage-rules.md §2–§5). Analytical only:
// the journal and balances never change. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/leakage_repository.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late LeakageRepository repo;
  setUp(() {
    db = openTestDatabase();
    repo = LeakageRepository(db);
  });
  tearDown(() => db.close());

  final at = DateTime.utc(2026, 10, 5, 9);

  Future<int> payment({int amount = 320000, int fee = 3300}) async {
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: at,
            amountMinor: amount,
            feeMinor: Value(fee),
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
          ),
        );
  }

  Future<int> postings() async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM postings').getSingle())
          .read<int>('n');

  test('confirm, dismiss and reverse: one row, every change an event, '
      'no journal change', () async {
    final tx = await payment();
    final before = await postings();
    final id = await repo.assess(
      transactionId: tx,
      component: LeakageComponent.fee,
      amountMinor: 3300,
      state: LeakageState.potential,
      rule: 'R4',
      at: at,
    );
    await repo.assess(
      transactionId: tx,
      component: LeakageComponent.fee,
      amountMinor: 3300,
      state: LeakageState.confirmed,
      at: at,
      reason: 'Could have withdrawn once',
    );
    await repo.assess(
      transactionId: tx,
      component: LeakageComponent.fee,
      amountMinor: 3300,
      state: LeakageState.dismissed,
      at: at,
    );
    final rows = await db.select(db.leakageAssessments).get();
    expect(rows, hasLength(1));
    expect(rows.single.rules, 'R4,R7');
    final events = await repo.events(id);
    expect(
      [for (final e in events) (e.fromState, e.toState)],
      [
        (null, 'potential'),
        ('potential', 'confirmed'),
        ('confirmed', 'dismissed'),
      ],
    );
    expect(await postings(), before);
  });

  test('an amount above the component is capped; none is refused', () async {
    final tx = await payment();
    await repo.assess(
      transactionId: tx,
      component: LeakageComponent.fee,
      amountMinor: 999999,
      state: LeakageState.confirmed,
      at: at,
    );
    expect(
      (await db.select(db.leakageAssessments).getSingle()).amountMinor,
      3300,
    );
    final noFee = await payment(fee: 0);
    expect(
      () => repo.assess(
        transactionId: noFee,
        component: LeakageComponent.fee,
        amountMinor: 100,
        state: LeakageState.confirmed,
        at: at,
      ),
      throwsArgumentError,
    );
  });

  test('confirmed leakage reaches the breakdown once, potential apart; '
      'removing the transaction removes it', () async {
    final tx = await payment();
    final other = await payment(amount: 450000, fee: 0);
    await repo.assess(
      transactionId: tx,
      component: LeakageComponent.fee,
      amountMinor: 3300,
      state: LeakageState.confirmed,
      at: at,
    );
    await repo.assess(
      transactionId: other,
      component: LeakageComponent.whole,
      amountMinor: 100000,
      state: LeakageState.potential,
      at: at,
    );
    final b = LeakageBreakdown.of(
      const [],
      from: DateTime.utc(2026, 10),
      to: DateTime.utc(2026, 11),
      assessments: await repo.all(),
    );
    expect(b.totalMinor, 3300);
    expect(b.potentialMinor, 100000);
    await (db.delete(db.transactions)..where((t) => t.id.equals(tx))).go();
    expect(await repo.all(), hasLength(1));
  });
}
