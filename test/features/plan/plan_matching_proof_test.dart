// DB-19, DB-20: a bill marked paid is matched to a transaction only on
// proof: its receipt code, a category the person set, or the debt the bill
// repays. A guessed category (the categoriser's suggestion or the payee's
// default) is only a suggestion: it raises the existing possible-duplicate
// question and never takes the mark away by itself. A likely match keeps
// the mark counting until the person answers. Synthetic data; figures by
// hand.
//
// Rent of KES 32,000 to EXAMPLE LANDLORD, due and marked paid on
// 1 Dec 2026, paid from an account the app does not keep.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../../helpers/test_app.dart';

final _december = YearMonth(2026, 12);
final _now = DateTime.utc(2026, 12, 10, 9);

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
            name: 'M-Pesa',
            type: AccountType.mpesa,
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
  tearDown(() => db.close());

  Future<int> markRent() => payments.markPaid(
    recurringId: rent,
    dueOn: CalendarDate(2026, 12, 1),
    amountMinor: 3200000,
    paidOn: CalendarDate(2026, 12, 1),
  );

  Future<int> send(
    DateTime at, {
    int? chosen,
    int? guessed,
    String name = 'JOHN KAMAU',
  }) => transactions.add(
    TransactionsCompanion.insert(
      accountId: account,
      occurredAt: at,
      amountMinor: 3200000,
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.sent),
      source: TransactionSource.sms,
      counterpartyName: Value(name),
      categoryOverrideId: Value(chosen),
      autoCategoryId: Value(guessed),
    ),
  );

  Future<PlanView> view() async {
    // The ledger jobs match bills marked paid after a message is read, as
    // the app runs them; reading Plan does not (DB-17).
    await container.read(ledgerJobsProvider).run();
    container.invalidate(planViewProvider(_december));
    container.listen(planViewProvider(_december), (_, _) {});
    return container.read(planViewProvider(_december).future);
  }

  Future<String> status(int id) async => (await (db.select(
    db.planPayments,
  )..where((p) => p.id.equals(id))).getSingle()).status;

  test('an unrelated 32,000 send guessed as Rent is not auto-matched; the '
      'mark keeps counting and the duplicate question is raised', () async {
    final id = await markRent();
    final guess = await send(
      DateTime.utc(2026, 12, 3, 10),
      guessed: rentCategory,
    );

    expect(
      await payments.findMatch((await payments.inMonth(_december)).single),
      isNull,
    );
    final v = await view();
    expect(await status(id), 'waiting', reason: 'not matched by a guess');
    expect(v.possibleDuplicates, {id: guess}, reason: 'asked, not decided');
    // The mark counts once (32,000) and stays the rent.
    expect(await payments.markedPaidMinor(v.review.plan), {
      rentCategory: 3200000,
    });
    final rentRow = v.review.categories.singleWhere(
      (c) => c.categoryId == rentCategory,
    );
    // Owner decision (23 Dec 2026): while the question is open the guessed
    // send is held out of Rent, so Rent is 32,000, not 64,000.
    expect(rentRow.actualMinor, 3200000);
    final outside = await payments.outsidePayments(
      from: _december.startInstant,
      to: _december.endInstant,
    );
    // Owner decision (23 Dec 2026): Home and Insights count the real send
    // while the question is open, not the mark as well.
    expect(outside, isEmpty);
  });

  test('a category the person set matches within 3 days', () async {
    final id = await markRent();
    final chosen = await send(
      DateTime.utc(2026, 12, 2, 10),
      chosen: rentCategory,
    );
    final v = await view();
    expect(await status(id), 'matched');
    expect(v.possibleDuplicates, isEmpty);
    expect(
      v.review.categories
          .singleWhere((c) => c.categoryId == rentCategory)
          .actualMinor,
      3200000,
      reason: 'counts once, as the transaction $chosen',
    );
  });

  test('a person-set Rent 8 days away is likely: the mark keeps counting '
      'and the question is raised (DB-20)', () async {
    final id = await markRent();
    final later = await send(
      DateTime.utc(2026, 12, 9, 10),
      chosen: rentCategory,
    );
    final v = await view();
    expect(await status(id), 'waiting');
    expect(v.possibleDuplicates, {id: later});
    expect(await payments.markedPaidMinor(v.review.plan), {
      rentCategory: 3200000,
    });
  });
}
