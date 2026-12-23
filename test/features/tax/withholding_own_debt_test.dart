// DB-33: withholding comes off the debt it was withheld from, named by
// id, never off the oldest debt of anyone with the same name. Figures
// worked out by hand. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/sales/sale_matching.dart';
import 'package:pesaclarity/src/domain/sales/sale_parts.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/sales/application/sales_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  final now = eat(2026, 11, 30, 14);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
  });

  Future<int> loan(int minor, DateTime on) => db
      .into(db.lentLoans)
      .insert(
        LentLoansCompanion.insert(
          person: 'Sample Client',
          amountMinor: minor,
          lentOn: on,
        ),
      );

  Future<Map<int, int>> repaid() async {
    final out = <int, int>{};
    for (final p in await db.select(db.loanPayments).get()) {
      out[p.lentLoanId!] = (out[p.lentLoanId!] ?? 0) + p.amountMinor;
    }
    return out;
  }

  test('5,000 withheld from invoice two comes off invoice two only; the '
      'older 100,000 stays owed in full', () async {
    await loan(10000000, DateTime.utc(2026, 9, 2));
    final two = await loan(5000000, DateTime.utc(2026, 11, 2));
    await DriftTaxRepository(db).withhold(
      person: 'Sample Client',
      amountMinor: 500000,
      at: DateTime.utc(2026, 11, 20, 8),
      lentLoanId: two,
    );
    expect(await repaid(), {two: 500000});
  });

  test(
    'no debt named: the withholding is kept and no debt is relieved',
    () async {
      await loan(10000000, DateTime.utc(2026, 9, 2));
      await DriftTaxRepository(db).withhold(
        person: 'Sample Client',
        amountMinor: 500000,
        at: DateTime.utc(2026, 11, 20, 8),
      );
      expect(await repaid(), isEmpty);
      expect(
        [
          for (final w in await DriftTaxRepository(db).withheld())
            w.amountMinor,
        ],
        [500000],
      );
    },
  );

  test('more withheld than the debt still owes: only the 3,000 left comes '
      'off it, nothing off another debt', () async {
    await loan(10000000, DateTime.utc(2026, 9, 2));
    final small = await loan(300000, DateTime.utc(2026, 11, 2));
    await DriftTaxRepository(db).withhold(
      person: 'Sample Client',
      amountMinor: 500000,
      at: DateTime.utc(2026, 11, 20, 8),
      lentLoanId: small,
    );
    expect(await repaid(), {small: 300000});
  });

  test('a sale of 40,000 paid 38,000 with 2,000 withheld relieves its own '
      '2,000, not an older debt of the same client', () async {
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 1, 1, 0),
          ),
        );
    final older = await loan(10000000, DateTime.utc(2026, 9, 2));
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        activeSpaceProvider.overrideWithValue(
          const Space(
            id: 'biz',
            name: 'Sample Studio',
            kind: SpaceKind.business,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    final controller = c.read(salesControllerProvider);
    final sale = await controller.sell([
      SalePart(SalePaymentMethod.mpesa, 4000000),
    ]);
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: now.add(const Duration(minutes: 1)),
            amountMinor: 3800000,
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.received),
            source: TransactionSource.sms,
            counterpartyName: const Value('Sample Client'),
          ),
        );
    final w = sale.waiting.single;
    await controller.settle(
      w,
      await controller.candidatesFor(w),
      short: ShortBy.taxWithheld,
    );
    final own = (await db.select(db.lentLoans).get()).singleWhere(
      (l) => l.id != older,
    );
    expect(own.amountMinor, 200000);
    expect(await repaid(), {own.id: 200000});
  });
}
