import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/borrowing_items.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';

// Made-up money: an M-Pesa line and a loan from EXAMPLE BANK.

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int loans;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Friday 20 November 2026, 12:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 20, 9)),
      ],
    );
    // Opened on 1 September with KES 10,000.
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 8, 31, 21),
            openingBalanceMinor: const Value(1000000),
          ),
        );
    loans = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> add(DateTime at, int minor, {required bool inflow}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: at,
          amountMinor: minor,
          direction: inflow
              ? TransactionDirection.inflow
              : TransactionDirection.outflow,
          kind: Value(inflow ? TransactionKind.received : TransactionKind.sent),
          counterpartyName: const Value('EXAMPLE BANK'),
          categoryOverrideId: Value(loans),
          source: TransactionSource.sms,
        ),
      );

  // Links the loan's money to the one debt, as answering "Is this one of
  // your debts?" does, and reads again from a new container.
  Future<void> answerItsTheLoan() async {
    final debt = await db.select(db.debts).getSingle();
    final money =
        await (db.select(db.transactions)..where(
              (t) => t.direction.equalsValue(TransactionDirection.inflow),
            ))
            .getSingle();
    await linkBorrowing(db, money.id, debt.id);
    container.dispose();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 20, 9)),
      ],
    );
  }

  test('net worth: a loan taken this month is not a gain', () async {
    // 10 November: a loan of KES 50,000 lands in M-Pesa, and goes on Debts.
    await add(DateTime.utc(2026, 11, 10, 9), 5000000, inflow: true);
    await DriftDebtsRepository(db).add(
      DebtsCompanion.insert(
        lender: 'Example Bank',
        type: DebtType.bankLoan,
        startingBalanceMinor: 5000000,
      ),
    );

    // Phase 1, NW-1: the money and the debt typed for it are not linked,
    // so both count until the person says they are the same; the month's
    // change stays 0 either way.
    final asked = (await container.read(goalsOverviewProvider.future)).netWorth;
    expect(asked.debtsMinor, 10000000);
    expect(asked.outsideDebtsMinor, 5000000);
    expect(asked.changeThisMonthMinor, 0);

    // "It's the Example Bank loan".
    await answerItsTheLoan();
    final worth = (await container.read(goalsOverviewProvider.future)).netWorth;
    // KES 60,000 in M-Pesa and KES 50,000 owed: KES 10,000, as on the 1st.
    expect(worth.assetsMinor, 6000000);
    expect(worth.debtsMinor, 5000000);
    expect(worth.valueMinor, 1000000);
    expect(worth.changeThisMonthMinor, 0);
  });

  test('net worth: a loan from an earlier month was owed when this month '
      'began', () async {
    // 10 October: the same loan, a month earlier.
    await add(DateTime.utc(2026, 10, 10, 9), 5000000, inflow: true);
    final debt = await DriftDebtsRepository(db).add(
      DebtsCompanion.insert(
        lender: 'Example Bank',
        type: DebtType.bankLoan,
        startingBalanceMinor: 5000000,
      ),
    );
    // 5 November: KES 5,000 paid back on it.
    await add(DateTime.utc(2026, 11, 5, 9), 500000, inflow: false);
    final repayment =
        await (db.select(db.transactions)..where(
              (t) => t.direction.equalsValue(TransactionDirection.outflow),
            ))
            .getSingle();
    await DriftDebtsRepository(db).linkRepayment(repayment.id, debt);

    // Phase 1, NW-1: the loan's money, unlinked, counts beside the debt
    // until answered; the repayment comes off the debt it is linked to.
    final asked = (await container.read(goalsOverviewProvider.future)).netWorth;
    expect(asked.debtsMinor, 4500000 + 5000000);
    expect(asked.changeThisMonthMinor, 0);

    await answerItsTheLoan();
    final worth = (await container.read(goalsOverviewProvider.future)).netWorth;
    // KES 55,000 and KES 45,000 owed now; KES 60,000 and KES 50,000 then.
    expect(worth.valueMinor, 1000000);
    expect(worth.changeThisMonthMinor, 0);
  });

  test('net worth: a loan not in Debts is owed all the same (PF-04)', () async {
    // 10 November: a loan of KES 50,000 lands in M-Pesa; Debts is empty.
    await add(DateTime.utc(2026, 11, 10, 9), 5000000, inflow: true);

    final worth = (await container.read(goalsOverviewProvider.future)).netWorth;
    expect(worth.assetsMinor, 6000000);
    expect(worth.debtsMinor, 5000000);
    expect(worth.outsideDebtsMinor, 5000000);
    expect(worth.valueMinor, 1000000);
    expect(worth.changeThisMonthMinor, 0);
  });
}
