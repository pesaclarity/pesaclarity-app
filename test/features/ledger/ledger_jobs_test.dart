// Doc 20 Phase 0 step 2 (DB-17): reading a screen writes nothing. The
// writes reading used to make (matching bills marked paid, closing
// finished months and their arrears, today's daily amount, leakage
// findings, the space-kind note, the tax upgrade, matching sales and
// invoices) run in LedgerJobs, when the space opens and after each change.
//
// The only write a read may make is the journal's own sync, a cache of
// the records by design: each test posts it before taking its snapshot, so
// a read that wrote anything else shows.
//
// Synthetic data only: invented names, amounts and dates. "Now" is
// Saturday 5 December 2026, 12:00 in Nairobi.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/books_adjustments_journal.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/income/income_sources.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_safe_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart'
    hide paydayProvider;
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/insights/application/leakage_review_providers.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';
import 'package:pesaclarity/src/features/wrapped/application/wrapped_providers.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 5, 9);
final _december = YearMonth(2026, 12);

/// Every row of every table, by table: what a read must leave as it was.
Future<Map<String, String>> _snapshot(AppDatabase db) async => {
  for (final t in db.allTables)
    t.actualTableName: jsonEncode([
      for (final row
          in await db
              .customSelect('SELECT * FROM ${t.actualTableName} ORDER BY rowid')
              .get())
        row.data.map((k, v) => MapEntry(k, '$v')),
    ]),
};

/// The tables whose rows differ between [a] and [b].
List<String> _changed(Map<String, String> a, Map<String, String> b) => [
  for (final t in {...a.keys, ...b.keys})
    if (a[t] != b[t]) t,
];

/// A Personal space with something for every job to do: rent of KES
/// 32,000 a month since October, December's marked paid with the bank's
/// payment for it come since, and two finished months to close.
class _Space {
  _Space(this.db);

  final AppDatabase db;
  late int bank;
  late int rentCategory;
  late int rent;
  late int food;

  Future<void> seed() async {
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 9),
            openingBalanceMinor: const Value(20000000),
          ),
        );
    rentCategory = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'EXAMPLE rent',
            type: CategoryType.expense,
          ),
        );
    food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'EXAMPLE food',
            type: CategoryType.expense,
            isDailySpending: const Value(true),
          ),
        );
    rent = await DriftPlanRepository(db).saveRecurring(
      name: 'Rent',
      categoryId: rentCategory,
      amountMinor: 3200000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 1),
    );
    await DriftPlanRepository(db).saveRecurring(
      name: 'Food',
      categoryId: food,
      amountMinor: 3000000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 1),
    );
    // October's rent paid; November's not, so it carries on as an arrear.
    await pay(DateTime.utc(2026, 10, 1, 6), 3200000, rentCategory);
    await pay(DateTime.utc(2026, 12, 3, 9), 240000, food);
    await PlanPaymentsRepository(db, clock: () => _now).markPaid(
      recurringId: rent,
      dueOn: CalendarDate(2026, 12, 1),
      amountMinor: 3200000,
      paidOn: CalendarDate(2026, 12, 1),
    );
  }

  Future<int> pay(DateTime at, int amount, int category) =>
      DriftTransactionsRepository(db).add(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: at,
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          source: TransactionSource.sms,
          counterpartyName: const Value('EXAMPLE LANDLORD'),
          categoryOverrideId: Value(category),
        ),
      );

  /// The bank's message for December's rent, a day after it was marked.
  Future<int> bankPaysRent() =>
      pay(DateTime.utc(2026, 12, 2, 6), 3200000, rentCategory);

  Future<PlanPayment> december() async => (await (db.select(
    db.planPayments,
  )..where((p) => p.recurringId.equals(rent))).get()).single;
}

ProviderContainer _container(AppDatabase db, {Space? space}) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
      if (space != null) activeSpaceProvider.overrideWithValue(space),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// Lets the jobs' short wait pass and their run end.
Future<void> _jobsDone(ProviderContainer c) async {
  await Future<void>.delayed(
    LedgerJobs.defaultDebounce + const Duration(milliseconds: 200),
  );
  await c.read(ledgerJobsProvider).idle;
}

void main() {
  group('reading leaves the database as it was', () {
    late AppDatabase db;
    late _Space space;

    setUp(() async {
      db = openTestDatabase();
      space = _Space(db);
      await space.seed();
      await space.bankPaysRent();
    });

    /// Reads [read] on a fresh container and returns the tables it changed.
    Future<List<String>> changedBy(
      Future<Object?> Function(ProviderContainer c) read, {
      Space? on,
      Future<void> Function(ProviderContainer c)? before,
    }) async {
      final c = _container(db, space: on);
      await before?.call(c);
      // The journal's sync, a cache by design, is posted first.
      await c.read(journalRepositoryProvider).sync();
      final was = await _snapshot(db);
      await read(c);
      // Anything a read started has finished.
      await pumpEventQueue();
      return _changed(was, await _snapshot(db));
    }

    final reads = <String, Future<Object?> Function(ProviderContainer c)>{
      // Matched bills marked paid (plan_payments) and closed months
      // (budget_snapshots, carried arrears) before.
      'planViewProvider': (c) => c.read(planViewProvider(_december).future),
      'paydayProvider': (c) => c.read(paydayProvider.future),
      // Kept the daily amount (daily_amounts) before.
      'untilNextMoneyProvider': (c) => c.read(untilNextMoneyProvider.future),
      // Recorded leakage findings (leakage_assessments) before.
      'insightsSummaryProvider': (c) => c.read(insightsSummaryProvider.future),
      'leakageReviewProvider': (c) => c.read(leakageReviewProvider.future),
      'consultingWhtProvider': (c) => c.read(consultingWhtProvider.future),
      'yearReviewProvider': (c) => c.read(
        yearReviewProvider((year: 2026, spaceId: personalSpaceId)).future,
      ),
    };
    for (final MapEntry(key: name, value: read) in reads.entries) {
      test(name, () async {
        expect(await changedBy(read), isEmpty);
      });
    }

    test('monthlyDailyAmountProvider, on a salary alone', () async {
      expect(
        await changedBy(
          (c) async {
            c
              ..listen(safeToSpendTodayProvider, (_, _) {})
              ..listen(incomeSourcesProvider, (_, _) {})
              ..listen(homeSafeProvider, (_, _) {});
            await c.read(safeToSpendTodayProvider.future);
            await c.read(incomeSourcesProvider.future);
            final daily = await c.read(monthlyDailyAmountProvider.future);
            expect(daily, isNotNull);
            return daily;
          },
          before: (c) => c.read(incomeSourcesProvider.notifier).choose({
            IncomeSource.salary,
          }),
        ),
        isEmpty,
      );
    });

    const business = Space(
      id: 'EXAMPLE-business',
      name: 'EXAMPLE Shop',
      kind: SpaceKind.business,
    );

    test('booksProvider, in a business never noted as one', () async {
      expect(
        await changedBy((c) {
          c.listen(booksProvider, (_, _) {});
          return c.read(booksProvider.future);
        }, on: business),
        isEmpty,
      );
    });

    test('taxSettingsProvider, in a business from before D-1', () async {
      final settings = await changedBy(
        (c) => c.read(taxSettingsProvider.future),
        on: business,
      );
      expect(settings, isEmpty);
    });

    test('taxSettingsProvider still reads as the upgrade keeps it', () async {
      final c = _container(db, space: business);
      final read = await c.read(taxSettingsProvider.future);
      expect(read.optedIn, isTrue);
      expect(read.decided, isTrue);
      expect(read.optedInOn, '2026-12-05');
    });
  });

  group('each job still runs', () {
    late AppDatabase db;
    late _Space space;

    setUp(() async {
      db = openTestDatabase();
      space = _Space(db);
      await space.seed();
    });

    test('a payment that matches a bill marked paid is matched after it is '
        'read, without opening Plan', () async {
      final c = _container(db);
      c.read(ledgerJobsProvider);
      await _jobsDone(c);
      expect((await space.december()).status, 'waiting');
      final paid = await space.bankPaysRent();
      await _jobsDone(c);
      final december = await space.december();
      expect(december.status, 'matched');
      expect(december.matchedTransactionId, paid);
      // December's rent counts once, as the bank's KES 32,000.
      final view = await c.read(planViewProvider(_december).future);
      expect(
        view.review.categories
            .singleWhere((r) => r.categoryId == space.rentCategory)
            .actualMinor,
        3200000,
      );
    });

    test('before the job runs, Plan already counts the rent once', () async {
      await space.bankPaysRent();
      final c = _container(db);
      final view = await c.read(planViewProvider(_december).future);
      // KES 32,000 paid, not 64,000: the transaction counts, the mark not.
      expect(
        view.review.categories
            .singleWhere((r) => r.categoryId == space.rentCategory)
            .actualMinor,
        3200000,
      );
      expect(view.possibleDuplicates, isEmpty);
      expect((await space.december()).status, 'waiting');
    });

    test('opening the space closes October and November, carrying '
        "November's unpaid rent of KES 32,000 into December", () async {
      final c = _container(db);
      expect(await db.select(db.budgetSnapshots).get(), isEmpty);
      await c.read(ledgerJobsProvider).run();
      final closed = {
        for (final s in await db.select(db.budgetSnapshots).get()) s.month,
      };
      expect(closed, containsAll([202610, 202611]));
      final arrears = [
        for (final i in await db.select(db.budgetItems).get())
          if (i.kind == BudgetItemKind.carriedArrears &&
              i.categoryId == space.rentCategory)
            i,
      ];
      expect(arrears.map((a) => (a.month, a.amountMinor)), [(202612, 3200000)]);
      // Run again with nothing new, it writes nothing.
      final was = await _snapshot(db);
      await c.read(ledgerJobsProvider).run();
      expect(_changed(was, await _snapshot(db)), isEmpty);
    });

    test("today's daily amount is kept by the job: KES 30,000 for food less "
        'KES 2,400 spent before today, over the 27 days left', () async {
      final c = _container(db);
      await c.read(incomeSourcesProvider.notifier).choose({
        IncomeSource.salary,
      });
      c.listen(homeSafeProvider, (_, _) {});
      await c.read(ledgerJobsProvider).run();
      final kept = await db.select(db.dailyAmounts).get();
      expect(kept.map((d) => d.dailyMinor), [(3000000 - 240000) ~/ 27]);
    });

    test('the space kind is noted when a business opens', () async {
      final c = _container(
        db,
        space: const Space(
          id: 'EXAMPLE-business',
          name: 'EXAMPLE Shop',
          kind: SpaceKind.business,
        ),
      );
      await c.read(ledgerJobsProvider).run();
      final note =
          await (db.select(db.appSettings)..where(
                (s) => s.key.equals(BooksAdjustmentsJournal.activeBusinessKey),
              ))
              .getSingle();
      expect(jsonDecode(note.value), {'business': true});
      final tax =
          await (db.select(db.appSettings)
                ..where((s) => s.key.equals(TaxSettingsController.settingsKey)))
              .getSingle();
      expect(jsonDecode(tax.value), containsPair('decided', true));
    });

    test('a job that fails leaves the others to run', () async {
      final ran = <String>[];
      final c = _container(db);
      final jobs = LedgerJobs(
        c.read(_refProvider),
        onOpen: const [],
        onChange: [
          (name: 'failing', run: (_) async => throw StateError('EXAMPLE')),
          (name: 'second', run: (_) async => ran.add('second')),
        ],
      );
      addTearDown(jobs.stop);
      await jobs.run();
      expect(ran, ['second']);
    });

    test('a job that fails on a locked database runs again later, with no '
        'other change (DB-17)', () async {
      var runs = 0;
      final c = _container(db);
      final jobs = LedgerJobs(
        c.read(_refProvider),
        retryDelay: const Duration(milliseconds: 20),
        onOpen: const [],
        onChange: [
          (
            name: 'locked once',
            run: (read) async {
              runs++;
              if (runs == 1) {
                throw SqliteException(
                  extendedResultCode: 5,
                  message: 'database is locked',
                );
              }
              await read(appDatabaseProvider)
                  .into(db.dailyAmounts)
                  .insertOnConflictUpdate(
                    DailyAmountsCompanion.insert(
                      day: DateTime.utc(2026, 12, 5),
                      dailyMinor: 450000,
                    ),
                  );
            },
          ),
        ],
      );
      addTearDown(jobs.stop);
      await jobs.run();
      expect(runs, 1);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await jobs.idle;
      // The write the locked run could not make is made: KES 4,500.00.
      expect(runs, 2);
      final day = await db.select(db.dailyAmounts).getSingle();
      expect(day.dailyMinor, 450000);
    });

    test('a job that keeps failing is tried a few times, then waits for '
        'the next change', () async {
      var runs = 0;
      final c = _container(db);
      final jobs = LedgerJobs(
        c.read(_refProvider),
        retryDelay: const Duration(milliseconds: 1),
        onOpen: const [],
        onChange: [
          (
            name: 'always locked',
            run: (_) async {
              runs++;
              throw SqliteException(
                extendedResultCode: 5,
                message: 'database is locked',
              );
            },
          ),
        ],
      );
      addTearDown(jobs.stop);
      await jobs.run();
      // 1 + 2 + 4 + 8 + 16 ms of waits, with room to spare.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await jobs.idle;
      // The first run and five more.
      expect(runs, 6);
    });

    test('a job that keeps writing is stopped after a few runs', () async {
      var runs = 0;
      final c = _container(db);
      final jobs = LedgerJobs(
        c.read(_refProvider),
        debounce: const Duration(milliseconds: 10),
        onOpen: const [],
        onChange: [
          (
            name: 'always writes',
            run: (read) async {
              runs++;
              await read(appDatabaseProvider)
                  .into(db.dailyAmounts)
                  .insertOnConflictUpdate(
                    DailyAmountsCompanion.insert(
                      day: DateTime.utc(2026, 12, 5),
                      dailyMinor: runs,
                    ),
                  );
            },
          ),
        ],
      )..start();
      addTearDown(jobs.stop);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await jobs.idle;
      expect(runs, lessThanOrEqualTo(5));
    });
  });
}

/// A [Ref] for a [LedgerJobs] made by hand.
final _refProvider = Provider<Ref>((ref) => ref);
