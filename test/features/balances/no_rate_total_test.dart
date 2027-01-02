import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/money.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/spaces_harness.dart';
import '../../helpers/test_app.dart';

// Phase 1, made-up money: M-Pesa with KES 9,500 and a cash account in a
// currency with no rate saved. The total cannot count the cash: it leaves
// it out and says so, never adds it as 0 without a word.

void main() {
  test('an account with no rate is named as left out of the total', () async {
    final db = openTestDatabase();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 11, 1, 0),
            openingBalanceMinor: Value(kes(9500)),
          ),
        );
    final cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Example cash',
            type: AccountType.cash,
            openingDate: eat(2026, 11, 1, 0),
            openingBalanceMinor: const Value(5000000),
            currency: const Value('XAF'),
          ),
        );
    final c = twoSpaces(
      personal: db,
      other: openTestDatabase(),
      clock: () => eat(2026, 11, 20, 9),
    );
    addTearDown(c.dispose);
    final overview = await c.read(balancesOverviewProvider.future);
    final base = BaseCurrency.code;
    expect(overview.noRate(base).map((a) => a.account.id), [cash]);
    expect(overview.totalMinor(base), kes(9500));
  });
}
