import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/plan/plan_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../../helpers/test_app.dart';

// Made-up money (mockup 17): rent of KES 32,000 to EXAMPLE LANDLORD, due
// 1 December 2026, paid by standing order from an account not in the app.

final _december = YearMonth(2026, 12);
final _now = DateTime.utc(2026, 12, 5, 9);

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

  Future<int> rentActual() async {
    container.invalidate(planViewProvider(_december));
    container.listen(planViewProvider(_december), (_, _) {});
    final view = await container.read(planViewProvider(_december).future);
    return view.review.categories
        .singleWhere((c) => c.categoryId == rentCategory)
        .actualMinor;
  }

  Future<int> markRent({String? reference, int? from}) => payments.markPaid(
    recurringId: rent,
    dueOn: CalendarDate(2026, 12, 1),
    amountMinor: 3200000,
    paidOn: CalendarDate(2026, 12, 1),
    accountId: from,
    reference: reference,
    proofText: reference == null
        ? null
        : '$reference Confirmed. Ksh32,000.00 sent to EXAMPLE LANDLORD on '
              '1/12/26 at 9:15 AM.',
  );

  Future<int> bankPays(DateTime at, {String? receipt}) => transactions.add(
    TransactionsCompanion.insert(
      accountId: account,
      occurredAt: at,
      amountMinor: 3200000,
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.paybill),
      source: TransactionSource.sms,
      counterpartyName: const Value('EXAMPLE LANDLORD'),
      receiptNo: Value(receipt),
      categoryOverrideId: Value(rentCategory),
    ),
  );

  test('marked paid counts once in Plan, waiting for a message', () async {
    expect(await rentActual(), 0);
    final id = await markRent(reference: 'TLA4XZ91QK');
    expect(await rentActual(), 3200000);
    final row = await (db.select(
      db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    expect(row.status, 'waiting');
    expect(row.accountId, isNull);
    expect(row.proofDocumentId, isNotNull);
    // No transaction was made, so no balance moved.
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('the message that comes later is matched, not counted twice', () async {
    final id = await markRent();
    expect(await rentActual(), 3200000);
    final sms = await bankPays(DateTime.utc(2026, 12, 2, 6));
    expect(await rentActual(), 3200000);
    // The ledger jobs match it after the message is read; reading Plan does
    // not (DB-17).
    await container.read(ledgerJobsProvider).run();
    expect(await rentActual(), 3200000);
    final row = await (db.select(
      db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    expect(row.status, 'matched');
    expect(row.matchedTransactionId, sms);
  });

  test('a payment 4 days away is not the same one; the reference is', () async {
    final id = await markRent(reference: 'TLA4XZ91QK');
    await bankPays(DateTime.utc(2026, 12, 5, 6));
    expect(await payments.matchNow(id), isFalse);
    final byCode = await bankPays(
      DateTime.utc(2026, 12, 9, 6),
      receipt: 'TLA4XZ91QK',
    );
    expect(await payments.matchNow(id), isTrue);
    final row = await (db.select(
      db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    expect(row.matchedTransactionId, byCode);
  });

  test('a second mark for the same due date is refused', () async {
    await markRent();
    expect(markRent, throwsStateError);
  });

  test('undo is a reversal: the row stays, it stops counting, and the bill '
      'can be marked again', () async {
    final id = await markRent();
    await payments.undo(id);
    expect(await rentActual(), 0);
    final rows = await db.select(db.planPayments).get();
    expect(rows.single.undoneAt!.isAtSameMomentAs(_now), isTrue);
    await markRent();
    expect(await rentActual(), 3200000);
    expect(await db.select(db.planPayments).get(), hasLength(2));
  });

  test('confirmed as final: a later message is a possible duplicate and '
      'counts once', () async {
    final id = await markRent();
    await payments.confirmFinal(id);
    final sms = await bankPays(DateTime.utc(2026, 12, 1, 6));
    expect(await rentActual(), 3200000);
    final view = await container.read(planViewProvider(_december).future);
    expect(view.possibleDuplicates, {id: sms});
    final row = await (db.select(
      db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    expect(row.status, 'final');
  });

  test('a pasted confirmation fills amount, date and code', () {
    final read = PastedConfirmation.read(
      'TLA4XZ91QK Confirmed. Ksh32,000.00 sent to EXAMPLE LANDLORD on '
      '1/12/26 at 9:15 AM.',
    );
    expect(read.amountMinor, 3200000);
    expect(read.date, CalendarDate(2026, 12, 1));
    expect(read.reference, 'TLA4XZ91QK');
    expect(PastedConfirmation.read('nothing here').isEmpty, isTrue);
  });
}
