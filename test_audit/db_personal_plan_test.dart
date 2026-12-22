// DB architecture review (personal scope): Plan tables. Each test asserts
// the CORRECT behaviour, so a failure proves the defect. Synthetic data:
// rent of KES 32,000 to EXAMPLE LANDLORD, due 1 December 2026.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/category_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../test/helpers/test_app.dart';

final _december = YearMonth(2026, 12);
final _now = DateTime.utc(2026, 12, 20, 9);

void main() {
  late AppDatabase db;
  late PlanPaymentsRepository payments;
  late DriftTransactionsRepository transactions;
  late ProviderContainer container;
  late int account;
  late int rentCategory;
  late int rent;

  setUp(() async {
    db = openTestDatabase();
    payments = PlanPaymentsRepository(db, clock: () => _now);
    transactions = DriftTransactionsRepository(db);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Example Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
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

  Future<PlanView> view() async {
    container.invalidate(planViewProvider(_december));
    container.listen(planViewProvider(_december), (_, _) {});
    return container.read(planViewProvider(_december).future);
  }

  Future<int> rentActual() async => (await view()).review.categories
      .where((c) => c.categoryId == rentCategory)
      .fold<int>(0, (s, c) => s + c.actualMinor);

  Future<int> markRent() => payments.markPaid(
    recurringId: rent,
    dueOn: CalendarDate(2026, 12, 1),
    amountMinor: 3200000,
    paidOn: CalendarDate(2026, 12, 1),
  );

  Future<int> bankPays(DateTime at, {int? categoryId}) => transactions.add(
    TransactionsCompanion.insert(
      accountId: account,
      occurredAt: at,
      amountMinor: 3200000,
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.paybill),
      source: TransactionSource.sms,
      counterpartyName: const Value('EXAMPLE PAYEE'),
      categoryOverrideId: Value(categoryId),
    ),
  );

  group('PlanPayments vs transactions', () {
    test('P1 a bill marked paid stays paid when its "match" is an '
        'unrelated same-amount payment in another category', () async {
      await markRent();
      expect(await rentActual(), 3200000);
      // An unrelated 32,000 payment (uncategorised) 1 day later. findMatch
      // takes it by amount and date only.
      await bankPays(DateTime.utc(2026, 12, 2, 6));
      expect(
        await rentActual(),
        3200000,
        reason:
            'the mark-paid stops counting once matched, but the matched '
            'transaction counts under its own (other) category: Rent '
            'shows unpaid and an arrear will be carried',
      );
    });

    test('P2 a waiting mark-paid and the real rent payment 4 days later '
        'count once (or are flagged as a possible duplicate)', () async {
      final id = await markRent();
      await bankPays(DateTime.utc(2026, 12, 5, 6), categoryId: rentCategory);
      final v = await view();
      final actual = v.review.categories
          .singleWhere((c) => c.categoryId == rentCategory)
          .actualMinor;
      expect(
        actual == 3200000 || v.possibleDuplicates.containsKey(id),
        isTrue,
        reason:
            'Rent actual $actual against one 32,000 bill, and no possible '
            'duplicate raised: the plan payment and the transaction are two '
            'independent monetary records of one rent payment',
      );
    });

    test('P3 deleting the matched transaction makes the bill count as paid '
        'again (or waiting), not silently unpaid', () async {
      final id = await markRent();
      final sms = await bankPays(
        DateTime.utc(2026, 12, 2, 6),
        categoryId: rentCategory,
      );
      expect(await rentActual(), 3200000);
      await (db.delete(db.transactions)..where((t) => t.id.equals(sms))).go();
      final row = await (db.select(
        db.planPayments,
      )..where((p) => p.id.equals(id))).getSingle();
      final actual = await rentActual();
      expect(
        actual == 3200000 || row.status == 'waiting',
        isTrue,
        reason:
            'status ${row.status}, matched_transaction_id '
            '${row.matchedTransactionId} (no FK), Rent actual $actual: the '
            'payment points at a transaction that no longer exists and '
            'counts nowhere',
      );
    });

    test('P4 Plan actual for Rent equals the journal\'s Rent spending for '
        'the same month (same scope, same basis)', () async {
      await markRent();
      final plan = await rentActual();
      await JournalRepository(db).sync();
      final balances = await JournalRepository(db).balances();
      final journal =
          balances[(
            BookAccount.category(rentCategory, income: false),
            'KES',
          )] ??
          0;
      expect(
        plan,
        journal,
        reason:
            'Plan counts 32,000 of Rent from plan_payments; the journal '
            '(Insights, Home, Books) has $journal: a monetary effect outside '
            'the journal',
      );
    });
  });

  group('Category merge and budget tables', () {
    test(
      'P5 merging a day-to-day budget away moves its budget moves too',
      () async {
        Future<int> dayToDay(String name) => db
            .into(db.categories)
            .insert(
              CategoriesCompanion.insert(
                name: name,
                type: CategoryType.expense,
                isDailySpending: const Value(true),
              ),
            );
        final a = await dayToDay('Example snacks');
        final b = await dayToDay('Example lunch');
        final c = await dayToDay('Example food');
        final plan = DriftPlanRepository(db);
        for (final id in [a, b]) {
          await plan.saveRecurring(
            name: 'Budget $id',
            categoryId: id,
            amountMinor: 1000000,
            frequency: RecurrenceFrequency.monthly,
            startDate: CalendarDate(2026, 11, 1),
          );
        }
        await plan.moveBetweenBudgets(
          month: _december,
          fromCategoryId: a,
          toCategoryId: b,
          amountMinor: 200000,
        );
        await CategoryControlsRepository(db).merge(a, c, at: _now);
        final review = MonthReview.of(
          await plan.monthPlan(_december),
          const [],
        );
        final planned = {
          for (final p in review.categories) p.categoryId: p.plannedMinor,
        };
        expect(
          planned.containsKey(a),
          isFalse,
          reason:
              'archived, merged category still has a plan line of '
              '${planned[a]} (budget_moves not in the merge list)',
        );
        expect(planned[c], 800000, reason: 'C took A\'s 10,000 less the move');
      },
    );
  });

  group('Constraints the schema should enforce', () {
    test('P7 budget_snapshots holds one Uncategorised row per month', () async {
      Future<void> freeze() => db
          .into(db.budgetSnapshots)
          .insert(
            BudgetSnapshotsCompanion.insert(
              month: 202611,
              plannedMinor: 0,
              actualMinor: 1000,
              frozenAt: _now,
            ),
          );
      await freeze();
      Object? refused;
      try {
        await freeze();
      } on Object catch (e) {
        refused = e;
      }
      expect(
        refused,
        isNotNull,
        reason:
            'UNIQUE(month, category_id) with a NULL category_id lets two '
            'frozen Uncategorised rows exist for one month',
      );
    });

    test('P8 the database refuses a second live plan payment for one bill '
        'and due date, and a transaction matched to two payments', () async {
      Future<int> raw({int? matched}) => db
          .into(db.planPayments)
          .insert(
            PlanPaymentsCompanion.insert(
              recurringId: rent,
              dueOn: DateTime.utc(2026, 12),
              amountMinor: 3200000,
              paidOn: DateTime.utc(2026, 12),
              matchedTransactionId: Value(matched),
              createdAt: _now,
            ),
          );
      await raw(matched: 999);
      Object? refused;
      try {
        await raw(matched: 999);
      } on Object catch (e) {
        refused = e;
      }
      expect(
        refused,
        isNotNull,
        reason:
            'only PlanPaymentsRepository guards duplicates; no partial unique '
            'index on (recurring_id, due_on) WHERE undone_at IS NULL, and '
            'matched_transaction_id is neither a foreign key nor unique',
      );
    });
  });

  group('Shared ledger invalidation (ledgerTableUpdates)', () {
    Future<bool> fires(Future<void> Function() write) async {
      var seen = 0;
      final sub = ledgerTableUpdates(db).listen((_) => seen++);
      await pumpEventQueue();
      seen = 0;
      await write();
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      return seen > 0;
    }

    Future<int> dayToDay(String name) => db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: name,
            type: CategoryType.expense,
            isDailySpending: const Value(true),
          ),
        );

    test('P6a a loan interest adjustment (posts to the journal) refreshes '
        'the ledger', () async {
      final debt = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              lender: 'Example Bank',
              type: DebtType.bankLoan,
              startingBalanceMinor: 1000000,
            ),
          );
      expect(
        await fires(
          () => db
              .into(db.debtInterestAdjustments)
              .insert(
                DebtInterestAdjustmentsCompanion.insert(
                  debtId: debt,
                  onDate: DateTime.utc(2026, 12),
                  amountMinor: 15000,
                  reason: 'Lender statement',
                  lenderBalanceMinor: 1015000,
                  appBalanceMinor: 1000000,
                  createdAt: _now,
                ),
              ),
        ),
        isTrue,
      );
    });

    test('P6b a goal (kept aside lowers On hand / Safe to spend) refreshes '
        'the ledger', () async {
      expect(
        await fires(
          () => db
              .into(db.goals)
              .insert(
                GoalsCompanion.insert(
                  name: 'Example goal',
                  targetMinor: 1000000,
                  savedMinor: const Value(500000),
                ),
              ),
        ),
        isTrue,
      );
    });

    test('P6c a budget move (changes the day-to-day budget behind Safe to '
        'spend) refreshes the ledger', () async {
      final a = await dayToDay('Example snacks');
      final b = await dayToDay('Example lunch');
      expect(
        await fires(
          () => db
              .into(db.budgetMoves)
              .insert(
                BudgetMovesCompanion.insert(
                  month: _december.key,
                  fromCategoryId: a,
                  toCategoryId: b,
                  amountMinor: 1000,
                  movedAt: _now,
                ),
              ),
        ),
        isTrue,
      );
    });

    test('P6d a budget archive (removes a budget from the plan) refreshes '
        'the ledger', () async {
      final a = await dayToDay('Example snacks');
      expect(
        await fires(
          () => db
              .into(db.budgetArchives)
              .insert(
                BudgetArchivesCompanion.insert(
                  categoryId: a,
                  fromMonth: _december.key,
                  archivedAt: _now,
                ),
              ),
        ),
        isTrue,
      );
    });

    test('P6e a budget part refreshes the ledger', () async {
      final a = await dayToDay('Example snacks');
      expect(
        await fires(
          () => db
              .into(db.budgetParts)
              .insert(
                BudgetPartsCompanion.insert(
                  categoryId: a,
                  amountMinor: 1000,
                  fromMonth: _december.key,
                ),
              ),
        ),
        isTrue,
      );
    });

    test('P6f control: a plan payment refreshes the ledger', () async {
      expect(await fires(markRent), isTrue);
    });
  });
}
