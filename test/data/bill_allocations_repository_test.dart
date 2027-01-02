// Phase 1, Batch D (S3): payments placed on bills, kept in
// bill_allocations; marks and "Same payment?" Yes pay their own bill.
// Water 1,000 (due the 5th) and Electricity 3,000 (due the 20th) share
// Utilities. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/bill_allocations_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/plan/bill_placements.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 21, 9);
final december = YearMonth(2026, 12);

void main() {
  late AppDatabase db;
  late int utilities;
  late int water;
  late int power;
  late int mpesa;

  Future<int> spend(int shillings, {int day = 18, bool out = true}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: eat(2026, 12, day, 9),
          amountMinor: kes(shillings),
          direction: out
              ? TransactionDirection.outflow
              : TransactionDirection.inflow,
          categoryOverrideId: Value(utilities),
          source: TransactionSource.manual,
        ),
      );

  BillRef waterDec() => BillRef.recurring(water, CalendarDate(2026, 12, 5));
  BillRef powerDec() => BillRef.recurring(power, CalendarDate(2026, 12, 20));

  Future<Map<String, bool>> paid() async {
    final plan = await DriftPlanRepository(db).monthPlan(december);
    final marked = await PlanPaymentsRepository(db).markedPaid(plan);
    final entries = await db.select(db.transactions).get();
    final review = MonthReview.of(
      plan,
      [
        for (final t in entries)
          entry(
            id: t.id,
            at: t.occurredAt,
            amount: t.amountMinor,
            categoryId: t.categoryOverrideId,
            direction: t.direction,
          ),
      ],
      markedPaidMinor: marked.byCategory,
      heldOut: marked.heldOut,
      placements: marked.placements,
    );
    return {
      for (final c in review.categories)
        for (final l in c.lines) l.line.name: l.isPaid,
    };
  }

  setUp(() async {
    db = openTestDatabase();
    utilities = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Utilities test',
            type: CategoryType.expense,
          ),
        );
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
          ),
        );
    Future<int> bill(String name, int shillings, int day) => db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: name,
            categoryId: Value(utilities),
            amountMinor: kes(shillings),
            frequency: RecurrenceFrequency.monthly,
            startDate: DateTime.utc(2026, 1, day),
          ),
        );
    water = await bill('Water', 1000, 5);
    power = await bill('Electricity', 3000, 20);
  });
  tearDown(() => db.close());

  test('a payment placed on Electricity pays Electricity only', () async {
    final kplc = await spend(3000);
    expect(await paid(), {'Water': false, 'Electricity': false});
    await BillAllocationsRepository(
      db,
      clock: () => _now,
    ).place(kplc, {powerDec(): kes(3000)});
    expect(await paid(), {'Water': false, 'Electricity': true});
  });

  test(
    'placing again replaces what it placed; the old rows stay, undone',
    () async {
      final kplc = await spend(3000);
      final repo = BillAllocationsRepository(db, clock: () => _now);
      await repo.place(kplc, {powerDec(): kes(3000)});
      await repo.place(kplc, {waterDec(): kes(1000), powerDec(): kes(2000)});
      expect(await repo.placedBy(kplc), {
        waterDec(): kes(1000),
        powerDec(): kes(2000),
      });
      final rows = await db.select(db.billAllocations).get();
      expect(rows, hasLength(3));
      expect(rows.where((r) => r.undoneAt != null), hasLength(1));
      expect(await paid(), {'Water': true, 'Electricity': false});
    },
  );

  test('more than the payment, or money in, is refused', () async {
    final kplc = await spend(3000);
    final refund = await spend(500, out: false);
    final repo = BillAllocationsRepository(db, clock: () => _now);
    await expectLater(
      repo.place(kplc, {waterDec(): kes(1000), powerDec(): kes(2500)}),
      throwsArgumentError,
    );
    await expectLater(
      repo.place(refund, {waterDec(): kes(500)}),
      throwsArgumentError,
    );
    expect(await db.select(db.billAllocations).get(), isEmpty);
  });

  test('SB-6c: Electricity marked paid, then matched, pays Electricity '
      'only', () async {
    final payments = PlanPaymentsRepository(db, clock: () => _now);
    final mark = await payments.markPaid(
      recurringId: power,
      dueOn: CalendarDate(2026, 12, 20),
      amountMinor: kes(3000),
      paidOn: CalendarDate(2026, 12, 18),
    );
    expect(await paid(), {'Water': false, 'Electricity': true});
    // "Same payment?" Yes: the transaction counts in the mark's place, on
    // the mark's bill.
    final kplc = await spend(3000);
    await payments.match(mark, kplc);
    expect(await paid(), {'Water': false, 'Electricity': true});
  });
}
