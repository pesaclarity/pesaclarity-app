// Reimbursement basis (doc 18 §8, column since v80): set by the person
// while the expense is unbilled or on a draft, fixed once the invoice is
// issued. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 11, 1, 9);
  final day = CalendarDate(2026, 10, 31);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int client;
  late int expense;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    client = await repo.addClient(
      name: 'Sample Client GmbH',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 5),
      minutes: 480,
      task: 'Review',
      at: at,
    );
    expense = await repo.addExpense(
      clientId: client,
      supplier: 'Supplier A',
      spentOn: CalendarDate(2026, 10, 6),
      amountMinor: 11600,
      currency: 'USD',
      at: at,
    );
    await repo.approveExpense(expense, amountMinor: 10986, currency: 'EUR');
  });
  tearDown(() => db.close());

  Future<String?> basis() async => (await repo.expense(expense)).basis;

  test('set before billing and on a draft; unknown values refused', () async {
    expect(await basis(), isNull, reason: 'never defaulted');
    await repo.setExpenseBasis(expense, 'on_behalf');
    expect(await basis(), 'on_behalf');
    await expectLater(
      repo.setExpenseBasis(expense, 'gift'),
      throwsArgumentError,
    );
    await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: day,
      requestId: 'oct',
      at: at,
    );
    await repo.setExpenseBasis(expense, 'principal');
    expect(await basis(), 'principal');
  });

  test('fixed once the invoice is issued', () async {
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: day,
      requestId: 'oct',
      at: at,
    );
    await repo.confirmRates(
      id,
      fees: RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '147.34',
        effectiveFrom: day,
      ),
      at: at,
    );
    await repo.issue(id, on: day);
    await expectLater(
      repo.setExpenseBasis(expense, 'on_behalf'),
      throwsStateError,
    );
    expect(await basis(), isNull, reason: 'history is not rewritten');
  });
}
