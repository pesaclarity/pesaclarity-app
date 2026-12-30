// A bill marked paid with no transaction is spending paid from outside the
// app (owner decision, 23 Dec 2026): Plan, Insights, Home money out and the
// books count it once, and no account of the person's moves.
//
// Synthetic: rent of KES 32,000 to EXAMPLE LANDLORD, due 1 Dec 2026.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart' as plan;
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 5, 9);

void main() {
  late AppDatabase db;
  late PlanPaymentsRepository payments;
  late ProviderContainer container;
  late int account;
  late int rentCategory;
  late int rent;

  setUp(() async {
    db = openTestDatabase();
    payments = PlanPaymentsRepository(db, clock: () => _now);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Example Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
            openingBalanceMinor: const Value(10000000),
          ),
        );
    rentCategory = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example rent',
            type: CategoryType.expense,
          ),
        );
    rent = await DriftPlanRepository(db).saveRecurring(
      name: 'Rent',
      categoryId: rentCategory,
      amountMinor: 3200000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 12, 1),
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<int> markRent() => payments.markPaid(
    recurringId: rent,
    dueOn: CalendarDate(2026, 12, 1),
    amountMinor: 3200000,
    paidOn: CalendarDate(2026, 12, 1),
  );

  Future<int> homeMoneyOut() async {
    container
      ..invalidate(homePeriodViewProvider(HomePeriod.thisMonth))
      ..listen(homePeriodViewProvider(HomePeriod.thisMonth), (_, _) {});
    final view = await container.read(
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    return view.sums.outMinor;
  }

  Future<int> onHand() async {
    container
      ..invalidate(onHandProvider)
      ..listen(onHandProvider, (_, _) {});
    return (await container.read(onHandProvider.future))!.totalMinor;
  }

  Future<int> booksRent() async {
    final journal = JournalRepository(db);
    await journal.sync();
    final balances = await journal.balances();
    return balances[(
          BookAccount.category(rentCategory, income: false),
          'KES',
        )] ??
        0;
  }

  Future<List<int>> outside() async => [
    for (final e in await payments.outsidePayments(
      from: DateTime.utc(2026),
      to: DateTime.utc(2027),
    ))
      e.amountMinor,
  ];

  test('marked paid counts in Home money out and the books, and moves no '
      'account', () async {
    final before = await onHand();
    await markRent();
    expect(await homeMoneyOut(), 3200000);
    expect(await booksRent(), 3200000);
    expect(await onHand(), before, reason: 'paid from outside the app');
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('once its payment is matched it counts as that payment only', () async {
    await markRent();
    await DriftTransactionsRepository(db).add(
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: DateTime.utc(2026, 12, 2, 6),
        amountMinor: 3200000,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        source: TransactionSource.sms,
        counterpartyName: const Value('EXAMPLE LANDLORD'),
        categoryOverrideId: Value(rentCategory),
      ),
    );
    expect(await outside(), isEmpty);
    expect(await homeMoneyOut(), 3200000);
    expect(await booksRent(), 3200000);
  });

  test('undone, it counts nowhere and the row stays', () async {
    final id = await markRent();
    expect(await outside(), [3200000]);
    await payments.undo(id);
    expect(await outside(), isEmpty);
    expect(await homeMoneyOut(), 0);
    expect(await booksRent(), 0);
    expect(await db.select(db.planPayments).get(), hasLength(1));
  });

  test('paid before the month it is due, it counts in that month', () async {
    await payments.markPaid(
      recurringId: rent,
      dueOn: CalendarDate(2026, 12, 1),
      amountMinor: 3200000,
      paidOn: CalendarDate(2026, 11, 29),
    );
    final entries = await payments.outsidePayments(
      from: DateTime.utc(2026),
      to: DateTime.utc(2027),
    );
    expect(
      CalendarDate.local(entries.single.occurredAt),
      CalendarDate(2026, 12, 1),
    );
  });

  // SB-16, D-15, D-20 (Phase 2): a one-off ticked paid counts outside the
  // app for what its transactions did not pay, dated the day it was
  // ticked; in Home money out and the books, moving no account.
  group('a one-off ticked paid', () {
    late int school;
    setUp(() async {
      school = await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Example school',
              type: CategoryType.expense,
            ),
          );
    });

    Future<int> booksSchool() async {
      final journal = JournalRepository(db);
      await journal.sync();
      return (await journal.balances())[(
            BookAccount.category(school, income: false),
            'KES',
          )] ??
          0;
    }

    Future<int> tick({bool paid = true, int? id}) =>
        DriftPlanRepository(db, clock: () => _now).saveBudgetItem(
          plan.BudgetItem(
            id: id,
            month: YearMonth(2026, 12),
            name: 'Example school trip',
            categoryId: school,
            amountMinor: 500000,
            kind: BudgetItemKind.oneOff,
            isPaid: paid,
          ),
        );

    test('with no transaction: its whole amount, on the day it was ticked, '
        'in Home money out and the books, and no account moves', () async {
      final before = await onHand();
      await tick();
      final entries = await payments.outsidePayments(
        from: DateTime.utc(2026),
        to: DateTime.utc(2027),
      );
      expect(entries.single.amountMinor, 500000);
      expect(
        CalendarDate.local(entries.single.occurredAt),
        CalendarDate(2026, 12, 5),
      );
      expect(entries.single.isOutsidePayment, isTrue);
      expect(await homeMoneyOut(), 500000);
      expect(await booksSchool(), 500000);
      expect(await onHand(), before);
    });

    test('a payment of 2,000 from its category: only the 3,000 left counts '
        'outside, so money out is 5,000 once', () async {
      await DriftTransactionsRepository(db).add(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 12, 3, 6),
          amountMinor: 200000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          source: TransactionSource.sms,
          counterpartyName: const Value('EXAMPLE SCHOOL'),
          categoryOverrideId: Value(school),
        ),
      );
      await tick();
      expect(await outside(), [300000]);
      expect(await homeMoneyOut(), 500000);
      expect(await booksSchool(), 500000);
    });

    test('unticked, it counts nowhere', () async {
      final id = await tick();
      await tick(id: id, paid: false);
      expect(await outside(), isEmpty);
      expect(await booksSchool(), 0);
    });
  });
}
