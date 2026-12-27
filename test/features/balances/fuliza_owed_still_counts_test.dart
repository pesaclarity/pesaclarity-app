// Audit FZ-1, owner's decision D-1 (26 Dec 2026): the three-month Fuliza
// rule decides only whether Fuliza's rows show. What is owed always counts:
// a debt does not end because its messages stopped. Before, after three
// months without a Fuliza message, the 2,020 owed vanished from On hand,
// Safe to spend and net worth.
//
// Synthetic: M-Pesa from 1 Aug 2026: 2,000 in, a 3,000 payment funded by a
// 2,000 Fuliza draw (+20 access fee), so 2,020 owed and the wallet at 0.
// A bank opened with 10,000 on 1 Aug spends 1,000 on 2 Nov; no Fuliza
// message after 1 Aug. Today is 3 Nov.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/fuliza_tracking.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  test('2,020 owed since 1 Aug still counts on 3 Nov', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    Future<int> account(String name, AccountType type, int opening) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: eat(2026, 8, 1, 0),
            openingBalanceMinor: Value(kes(opening)),
          ),
        );
    final mpesa = await account('M-Pesa', AccountType.mpesa, 0);
    final bank = await account('Bank', AccountType.bank, 10000);
    Future<void> add(
      int on,
      DateTime at,
      int shillings, {
      TransactionDirection direction = TransactionDirection.outflow,
      TransactionKind kind = TransactionKind.till,
      int fee = 0,
      int? balance,
      int? owed,
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: on,
            occurredAt: at,
            amountMinor: kes(shillings),
            direction: direction,
            kind: Value(kind),
            feeMinor: Value(kes(fee)),
            balanceAfterMinor: Value(balance == null ? null : kes(balance)),
            owedAfterMinor: Value(owed == null ? null : kes(owed)),
            source: TransactionSource.sms,
          ),
        );
    await add(
      mpesa,
      eat(2026, 8, 1, 9),
      2000,
      direction: TransactionDirection.inflow,
      kind: TransactionKind.received,
      balance: 2000,
    );
    await add(mpesa, eat(2026, 8, 1, 10), 3000, balance: 0);
    await add(
      mpesa,
      eat(2026, 8, 1, 10, 1),
      2000,
      direction: TransactionDirection.inflow,
      kind: TransactionKind.fulizaDraw,
      fee: 20,
      owed: 2020,
    );
    await add(bank, eat(2026, 11, 2, 9), 1000, kind: TransactionKind.bank);

    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => eat(2026, 11, 3, 9)),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(onHandProvider, (_, _) {})
      ..listen(goalsOverviewProvider, (_, _) {})
      ..listen(fulizaTrackingProvider, (_, _) {});

    // The rows no longer show: no Fuliza message in the last three months.
    expect((await c.read(fulizaTrackingProvider.future)).shown, isFalse);
    // Bank 10,000 - 1,000, M-Pesa 0 - 2,020 owed.
    final onHand = (await c.read(onHandProvider.future))!;
    expect(onHand.fulizaOwedMinor, kes(2020));
    expect(onHand.totalMinor, kes(9000 - 2020));
    final goals = await c.read(goalsOverviewProvider.future);
    expect(goals.netWorth.valueMinor, kes(9000 - 2020));
  });
}
