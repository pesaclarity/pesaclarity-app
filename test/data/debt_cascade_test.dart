import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_edits.dart';
import 'package:pesaclarity/src/data/repositories/categories_repository.dart';
import 'package:pesaclarity/src/data/repositories/debt_cascade.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/split_repository.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/forecast/cash_flow_forecast.dart';
import 'package:pesaclarity/src/domain/split/split_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// Synthetic data only: a made-up lender and amounts.
void main() {
  late AppDatabase db;
  late DriftDebtsRepository debts;
  late DriftPlanRepository plan;
  late int loanCategory;

  final today = CalendarDate(2026, 12, 7);
  const instalment = 5788000; // 57,880.00

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    debts = DriftDebtsRepository(db);
    plan = DriftPlanRepository(db);
    loanCategory = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
  });

  tearDown(() => db.close());

  Future<int> addLoan({String lender = 'Testbank', int min = instalment}) =>
      debts.addDetails(
        DebtDetails(
          lender: lender,
          type: DebtType.bankLoan,
          annualRateBasisPoints: 1400,
          minimumPaymentMinor: min,
          isFormal: true,
        ),
        startingBalanceMinor: 50000000,
      );

  Future<int> addBill(String name, int amount) => plan.saveRecurring(
    name: name,
    categoryId: loanCategory,
    amountMinor: amount,
    frequency: RecurrenceFrequency.monthly,
    startDate: CalendarDate(2026, 12, 31),
  );

  Future<CashFlowForecast> forecast() async => CashFlowForecast.project(
    balanceMinor: 100000,
    today: today,
    plan: await plan.monthPlan(today.yearMonth),
    entries: const [],
    pace: const SpendingPace(weekdayMinor: 0, weekendMinor: 0),
  );

  test('a bill for a debt is linked to it when saved', () async {
    final loan = await addLoan();
    final bill = await addBill('Loan Repayments', instalment);
    final row = await (db.select(
      db.recurring,
    )..where((r) => r.id.equals(bill))).getSingle();
    expect(row.debtId, loan);
  });

  test('deleting a debt with a planned repayment removes it from the '
      'forecast, the runway warnings and Plan', () async {
    final loan = await addLoan();
    await addBill('Loan Repayments', instalment);

    final before = await forecast();
    expect(before.failingCharges, hasLength(1));
    expect(
      before.messages.any((m) => m.contains('may not go through')),
      isTrue,
    );
    expect(
      (await plan.monthPlan(today.yearMonth)).lines
          .where((l) => l.amountMinor > 0),
      hasLength(1),
    );

    await debts.remove(loan);

    final after = await forecast();
    expect(after.failingCharges, isEmpty);
    expect(after.scheduled.where((f) => !f.isIncome), isEmpty);
    expect(
      after.messages.any((m) => m.contains('may not go through')),
      isFalse,
    );
    final month = await plan.monthPlan(today.yearMonth);
    expect(month.lines.where((l) => l.amountMinor > 0), isEmpty);
    expect(await db.select(db.recurring).get(), isEmpty);
  });

  test('deleting a debt removes an unlinked repayment bill that names its '
      'lender, and keeps another debt\'s bill', () async {
    final loan = await addLoan();
    final other = await addLoan(lender: 'Othersacco', min: 300000);
    // Saved before bills were linked.
    final named = await addBill('Testbank loan', 123400);
    await (db.update(db.recurring)..where((r) => r.id.equals(named))).write(
      const RecurringCompanion(debtId: Value(null)),
    );
    final kept = await addBill('Othersacco', 300000);

    await debts.remove(loan);

    final left = await db.select(db.recurring).get();
    expect(left.map((r) => r.id), [kept]);
    expect(left.single.debtId, other);
  });

  test('the orphan repair never deletes a leftover bill; it is listed to '
      'ask about instead', () async {
    // What the owner's phone holds: the loan is gone, its bill is not.
    final orphan = await addBill('Loan Repayments', instalment);
    await (db.update(db.recurring)..where((r) => r.id.equals(orphan))).write(
      const RecurringCompanion(debtId: Value(null)),
    );
    final rent = await plan.saveRecurring(
      name: 'Rent',
      categoryId: null,
      amountMinor: 2000000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 12, 1),
    );

    expect(await repairDebtOrphans(db), 0);
    expect(
      (await db.select(db.recurring).get()).map((r) => r.id),
      unorderedEquals([orphan, rent]),
    );
    expect((await leftoverRepaymentBills(db)).map((b) => b.id), [orphan]);
    expect(await repairDebtOrphans(db), 0);
  });

  test('deleting the last debt keeps an unlinked bill that does not name '
      'it, and lists it as leftover', () async {
    final loan = await addLoan();
    final bill = await addBill('Monthly instalment', 999);
    await debts.remove(loan);
    expect((await db.select(db.recurring).get()).map((r) => r.id), [bill]);
    expect((await debts.leftoverRepayments()).map((b) => b.id), [bill]);
  });

  test('the orphan repair links, and keeps, a bill whose debt is still '
      'there', () async {
    final loan = await addLoan();
    final bill = await addBill('Loan Repayments', instalment);
    await (db.update(db.recurring)..where((r) => r.id.equals(bill))).write(
      const RecurringCompanion(debtId: Value(null)),
    );

    expect(await repairDebtOrphans(db), 0);
    final row = (await db.select(db.recurring).get()).single;
    expect(row.debtId, loan);
  });

  test(
    'deleting a SACCO account deletes its loan and the loan\'s bill',
    () async {
      final account = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Test Sacco',
              type: AccountType.sacco,
              openingDate: DateTime.utc(2026),
            ),
          );
      final loan = await addLoan(lender: 'Test Sacco');
      await db
          .into(db.saccoDetails)
          .insert(
            SaccoDetailsCompanion.insert(
              accountId: Value(account),
              loanDebtId: Value(loan),
            ),
          );
      await addBill('Test Sacco loan', instalment);

      await AccountEdits(db).delete(account);

      expect(await db.select(db.debts).get(), isEmpty);
      expect(await db.select(db.recurring).get(), isEmpty);
    },
  );

  test('deleting a subcategory moves split parts, bill parts and remembered '
      'splits to its parent', () async {
    final categories = DriftCategoriesRepository(db);
    final parent =
        (await (db.select(
          db.categories,
        )..where((c) => c.key.equals('rent'))).getSingleOrNull())?.id ??
        loanCategory;
    final sub = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Test sub',
            type: CategoryType.expense,
            parentId: Value(parent),
          ),
        );
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Wallet',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
          ),
        );
    final payee = await db
        .into(db.payees)
        .insert(PayeesCompanion.insert(displayName: 'Test landlord'));
    final tx = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 12, 2),
            amountMinor: 1000,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
          ),
        );
    await db
        .into(db.transactionParts)
        .insert(
          TransactionPartsCompanion.insert(
            transactionId: tx,
            position: 0,
            amountMinor: 1000,
            categoryId: Value(sub),
          ),
        );
    final bill = await addBill('House', 1000);
    await db
        .into(db.billParts)
        .insert(
          BillPartsCompanion.insert(
            recurringId: bill,
            position: 0,
            name: 'Water',
            amountMinor: 1000,
            categoryId: Value(sub),
          ),
        );
    await SplitRepository(db).remember(
      payee,
      SplitRule(
        parts: [SplitRulePart(mode: SplitRuleMode.rest, categoryId: sub)],
      ),
    );

    await categories.deleteSubcategory(sub);

    expect(
      (await db.select(db.transactionParts).get()).single.categoryId,
      parent,
    );
    expect((await db.select(db.billParts).get()).single.categoryId, parent);
    final rule = (await db.select(db.splitRules).get()).single.rule;
    final parts = (jsonDecode(rule) as Map)['parts'] as List;
    expect((parts.single as Map)['category'], parent);
  });
}
