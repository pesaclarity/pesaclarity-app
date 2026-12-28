import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

// Audit SB-8, made-up money: a bank loan with a 5,000 minimum due Thursday
// 29 October 2026, today Monday 26 October. No Plan bill names it, so Safe
// to spend sets the 5,000 aside; once a bill repays the loan, the bill is
// what is set aside, never both.

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int loan;

  setUp(() async {
    UserTimeZone.set(nairobiUtcOffset);
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Monday 26 October 2026, 08:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 5)),
      ],
    );
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingBalanceMinor: const Value(10000000),
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    final debts = container.read(debtsRepositoryProvider);
    loan = await debts.add(
      DebtsCompanion.insert(
        lender: 'Example Bank',
        type: DebtType.bankLoan,
        startingBalanceMinor: 20000000,
        minimumPaymentMinor: const Value(500000),
      ),
    );
    await debts.setNextDue(
      loan,
      CalendarDate(2026, 10, 29),
      DateTime.utc(2026, 10),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    UserTimeZone.resetToDevice();
  });

  test('a loan instalment due before the next money is set aside', () async {
    final plan = (await container.read(untilNextMoneyProvider.future))!;
    expect(plan.bills.map((b) => (b.name, b.amountMinor)), [
      ('Example Bank', 500000),
    ]);
    expect(plan.billsMinor, 500000);
  });

  test('a bill that repays the loan is set aside instead, not both', () async {
    await db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: 'Loan repayment',
            amountMinor: 500000,
            frequency: RecurrenceFrequency.monthly,
            startDate: DateTime.utc(2026, 9, 29),
            debtId: Value(loan),
          ),
        );
    final plan = (await container.read(untilNextMoneyProvider.future))!;
    expect(plan.bills.map((b) => b.name), isNot(contains('Example Bank')));
  });
}
