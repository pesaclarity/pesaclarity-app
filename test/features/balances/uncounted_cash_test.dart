// Audit SB-5, owner's decision D-2 (26 Dec 2026): cash in hand nobody has
// counted stays in On hand, flagged unverified, but is left out of what
// Safe to spend shares until it is counted. Before, every agent withdrawal
// added to Cash in hand and all of it was spendable, though what was spent
// from it in cash leaves no record.
//
// Synthetic: M-Pesa holds 2,000; Cash in hand (made by the app, no opening
// typed) took three withdrawals of 5,000. Today is 14 Dec 2026.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late int cash;

  setUp(() async {
    db = openTestDatabase();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 12, 1, 0),
            openingBalanceMinor: Value(kes(2000)),
          ),
        );
    // As the app makes it on the first withdrawal: no opening balance.
    cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Cash in hand',
            type: AccountType.cash,
            openingDate: eat(2026, 12, 1, 0),
          ),
        );
    for (final day in [3, 6, 9]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: cash,
              occurredAt: eat(2026, 12, day, 10),
              amountMinor: kes(5000),
              direction: TransactionDirection.inflow,
              kind: const Value(TransactionKind.withdrawal),
              source: TransactionSource.sms,
            ),
          );
    }
  });

  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => eat(2026, 12, 14, 9)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(onHandProvider, (_, _) {});
    return c;
  }

  test('uncounted cash is shown but not spendable: Safe to spend starts '
      'from the 2,000 on M-Pesa', () async {
    final onHand = (await container().read(onHandProvider.future))!;
    expect(onHand.byAccount[cash], kes(15000));
    expect(onHand.totalMinor, kes(17000));
    expect(onHand.uncountedCashAccountIds, {cash});
    expect(onHand.uncountedCashMinor, kes(15000));
    expect(onHand.spendableMinor, kes(2000));
  });

  test('once counted, the count is spendable', () async {
    // Counted 12,000 on 13 Dec: 3,000 went in cash the app never saw.
    await DriftBalancesRepository(db).setBalance(
      cash,
      statedMinor: kes(12000),
      differenceMinor: -kes(3000),
      at: eat(2026, 12, 13, 18),
      currency: 'KES',
    );
    final onHand = (await container().read(onHandProvider.future))!;
    expect(onHand.uncountedCashAccountIds, isEmpty);
    expect(onHand.byAccount[cash], kes(12000));
    expect(onHand.spendableMinor, kes(2000 + 12000));
  });
}
