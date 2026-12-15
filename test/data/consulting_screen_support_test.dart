// Repository reads and edits behind the consulting screens: timer, entry
// edits, copy last week, expenses, invoice queries and discarding a
// draft. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/billing.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/money/amount_checks.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  group('input checks', validation);
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 11, 2, 9);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int client;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    client = await repo.addClient(
      name: 'Sample Client Ltd',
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
  });
  tearDown(() => db.close());

  Future<int> log(CalendarDate day, int minutes, [String task = 'Work']) =>
      repo.logTime(
        clientId: client,
        date: day,
        minutes: minutes,
        task: task,
        at: at,
      );

  group('timer', () {
    test('runs one at a time and stops at the exact minutes', () async {
      final start = DateTime(2026, 11, 2, 9);
      final id = await repo.startTimer(
        clientId: client,
        task: 'Call',
        at: start,
      );
      expect((await repo.runningTimer())!.id, id);
      await expectLater(
        repo.startTimer(clientId: client, task: 'Other', at: start),
        throwsStateError,
      );
      final minutes = await repo.stopTimer(
        id,
        at: start.add(const Duration(minutes: 47, seconds: 20)),
      );
      expect(minutes, 47);
      expect(await repo.runningTimer(), isNull);
      await expectLater(repo.stopTimer(id, at: start), throwsStateError);
    });

    test('a short run counts as one minute', () async {
      final start = DateTime(2026, 11, 2, 9);
      final id = await repo.startTimer(clientId: client, task: 'T', at: start);
      expect(
        await repo.stopTimer(id, at: start.add(const Duration(seconds: 5))),
        1,
      );
    });

    test('a running timer is never drafted or priced', () async {
      await log(CalendarDate(2026, 11, 2), 240);
      await repo.startTimer(
        clientId: client,
        task: 'Running',
        at: DateTime(2026, 11, 2, 14),
      );
      final p = await repo.position(
        client,
        'EUR',
        asOf: CalendarDate(2027, 12, 31),
      );
      expect(p.earnedMinor, 3000);
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov',
        at: at,
      );
      final lines = await repo.linesOf(id);
      expect(lines.fold<int>(0, (s, l) => s + (l.minutes ?? 0)), 240);
    });
  });

  group('entries', () {
    test('listed by day for a range and a client', () async {
      final a = await log(CalendarDate(2026, 11, 3), 60);
      final b = await log(CalendarDate(2026, 11, 2), 30);
      await log(CalendarDate(2026, 11, 10), 30);
      final list = await repo.entries(
        from: CalendarDate(2026, 11, 2),
        to: CalendarDate(2026, 11, 3),
        clientId: client,
      );
      expect([for (final h in list) h.id], [b, a]);
      expect(await repo.clients(), hasLength(1));
    });

    test('unbilled entries edit and delete; billed ones are kept', () async {
      final a = await log(CalendarDate(2026, 11, 3), 60);
      final b = await log(CalendarDate(2026, 11, 4), 60);
      await repo.editEntries([a], minutes: 90, task: 'Review');
      final edited = (await repo.entries(
        from: CalendarDate(2026, 11, 3),
        to: CalendarDate(2026, 11, 3),
      )).single;
      expect((edited.minutes, edited.task), (90, 'Review'));
      await expectLater(repo.editEntries([a], minutes: 0), throwsArgumentError);
      await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 3),
        to: CalendarDate(2026, 11, 3),
        requestId: 'one-day',
        at: at,
      );
      await expectLater(repo.editEntries([a], minutes: 30), throwsStateError);
      await expectLater(repo.deleteEntries([a, b]), throwsStateError);
      await repo.deleteEntries([b]);
      expect(
        await repo.entries(
          from: CalendarDate(2026, 11, 4),
          to: CalendarDate(2026, 11, 4),
        ),
        isEmpty,
      );
    });

    test('copy last week day for day, skipping a running timer', () async {
      await log(CalendarDate(2026, 11, 2), 420, 'Mon');
      await log(CalendarDate(2026, 11, 6), 375, 'Fri');
      await repo.startTimer(
        clientId: client,
        task: 'Running',
        at: DateTime(2026, 11, 4, 9),
      );
      final ids = await repo.copyLastWeek(
        weekStart: CalendarDate(2026, 11, 9),
        at: at,
      );
      expect(ids, hasLength(2));
      final copied = await repo.entries(
        from: CalendarDate(2026, 11, 9),
        to: CalendarDate(2026, 11, 15),
      );
      expect(
        [for (final h in copied) (CalendarDate.local(h.day).day, h.minutes)],
        [(9, 420), (13, 375)],
      );
    });

    test('the rate in force on a day, with its start', () async {
      await repo.addDayRate(
        clientId: client,
        amountMinor: 7500,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 11, 15),
        at: at,
      );
      expect(
        (await repo.rateOn(client, CalendarDate(2026, 11, 14)))!.amountMinor,
        6000,
      );
      expect(
        (await repo.rateOn(client, CalendarDate(2026, 11, 15)))!.amountMinor,
        7500,
      );
      expect(await repo.rateOn(client, CalendarDate(2025, 12, 31)), isNull);
    });
  });

  group('expenses', () {
    Future<int> add({int amount = 11600, String supplier = 'Supplier A'}) =>
        repo.addExpense(
          clientId: client,
          supplier: ' $supplier ',
          spentOn: CalendarDate(2026, 11, 6),
          amountMinor: amount,
          currency: 'USD',
          taxMinor: 1600,
          paid: false,
          note: 'Taxi',
          at: at,
        );

    test('saved as given, listed newest first, duplicates found', () async {
      final a = await add();
      final e = await repo.expense(a);
      expect(
        (e.supplier, e.taxMinor, e.paymentStatus, e.note),
        ('Supplier A', 1600, 'unpaid', 'Taxi'),
      );
      final b = await add(supplier: 'supplier a');
      expect(
        [
          for (final s in await repo.sameExpenses(
            supplier: 'SUPPLIER A',
            spentOn: CalendarDate(2026, 11, 6),
            amountMinor: 11600,
            currency: 'USD',
            except: a,
          ))
            s.id,
        ],
        [b],
      );
      expect(
        [for (final x in await repo.expenses(clientId: client)) x.id],
        [b, a],
      );
    });

    test('edited until billed, then kept', () async {
      final a = await add();
      await repo.editExpense(
        a,
        supplier: 'Supplier B',
        spentOn: CalendarDate(2026, 11, 7),
        amountMinor: 12000,
        currency: 'USD',
      );
      expect((await repo.expense(a)).amountMinor, 12000);
      await repo.approveExpense(a, amountMinor: 11000, currency: 'EUR');
      await log(CalendarDate(2026, 11, 7), 480);
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov',
        at: at,
      );
      expect(await repo.expenseInvoice(a), id);
      expect([for (final x in await repo.expensesOf(id)) x.id], [a]);
      await expectLater(
        repo.editExpense(
          a,
          supplier: 'X',
          spentOn: CalendarDate(2026, 11, 7),
          amountMinor: 1,
          currency: 'USD',
        ),
        throwsStateError,
      );
    });
  });

  group('record payment', () {
    Future<int> issued() async {
      await log(CalendarDate(2026, 11, 3), 480);
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'pay',
        at: at,
        reference: 'EUR',
      );
      await repo.issue(id, on: CalendarDate(2026, 11, 30));
      return id;
    }

    test('cash, withholding and a bank charge go in together', () async {
      final id = await issued();
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 12, 5),
        at: at,
        paidMinor: 5500,
        withheldMinor: 300,
        bankChargeMinor: 100,
      );
      final account = await repo.account(id);
      expect(account.cashReceivedMinor, 5500);
      expect(account.withheldTaxMinor, 300);
      expect(account.bankChargesMinor, 100);
      expect(account.outstandingMinor, 100);
    });

    test('all or nothing: one refused part records none', () async {
      final id = await issued();
      await expectLater(
        repo.recordPayment(
          id,
          on: CalendarDate(2026, 12, 5),
          at: at,
          paidMinor: 5500,
          withheldMinor: 600, // more than is left
        ),
        throwsA(anything),
      );
      expect(await repo.paymentsOf(id), isEmpty);
    });
  });

  group('invoices', () {
    test('listed, read, and a draft discarded frees its work', () async {
      final e = await log(CalendarDate(2026, 11, 3), 480);
      final x = await repo.addExpense(
        clientId: client,
        supplier: 'Supplier A',
        spentOn: CalendarDate(2026, 11, 3),
        amountMinor: 5000,
        currency: 'EUR',
        at: at,
      );
      await repo.approveExpense(x, amountMinor: 5000, currency: 'EUR');
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov',
        at: at,
      );
      expect([for (final i in await repo.consultingInvoices()) i.id], [id]);
      expect((await repo.invoice(id)).status, 'draft');
      expect(await repo.linesOf(id), hasLength(2));
      expect(await repo.paymentsOf(id), isEmpty);
      expect(await repo.writeOffsOf(id), isEmpty);

      await repo.discardDraft(id);
      expect((await repo.invoice(id)).status, 'void');
      expect(await repo.consultingInvoices(), isEmpty);
      expect(await repo.expenseInvoice(x), isNull);
      await repo.editEntries([e], minutes: 240);
      final again = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov-2',
        at: at,
      );
      expect(again, isNot(id));
      await expectLater(repo.discardDraft(id), throwsStateError);
    });
  });
}

void validation() {
  final at = DateTime.utc(2026, 11, 2, 9);
  final day = CalendarDate(2026, 11, 2);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int client;
  final bad = throwsA(isA<InvalidAmountError>());

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    client = await repo.addClient(name: 'Sample Client Ltd', at: at);
  });
  tearDown(() => db.close());

  test('clients, rates and expenses refuse bad money inputs', () async {
    await expectLater(repo.addClient(name: ' ', at: at), bad);
    await expectLater(
      repo.addClient(name: 'X', defaultCurrency: 'eur', at: at),
      bad,
    );
    await expectLater(
      repo.addDayRate(
        clientId: client,
        amountMinor: 0,
        currency: 'EUR',
        effectiveFrom: day,
        at: at,
      ),
      bad,
    );
    await expectLater(
      repo.addDayRate(
        clientId: client,
        amountMinor: 6000,
        currency: 'XYZ',
        effectiveFrom: day,
        at: at,
      ),
      bad,
    );
    Future<int> expense({
      String supplier = 'Supplier A',
      int amount = 100,
      String currency = 'USD',
      int tax = 0,
    }) => repo.addExpense(
      clientId: client,
      supplier: supplier,
      spentOn: day,
      amountMinor: amount,
      currency: currency,
      taxMinor: tax,
      at: at,
    );
    await expectLater(expense(supplier: ''), bad);
    await expectLater(expense(amount: -5), bad);
    await expectLater(expense(currency: 'usd'), bad);
    await expectLater(expense(tax: 101), bad);
    final id = await expense(tax: 16);
    await expectLater(
      repo.approveExpense(id, amountMinor: 0, currency: 'EUR'),
      bad,
    );
    await expectLater(
      repo.approveExpense(id, amountMinor: 90, currency: 'EURO'),
      bad,
    );
    await expectLater(
      repo.addPreferredRate(
        clientId: client,
        from: 'EUR',
        to: 'EUR',
        rateMicros: 1000000,
        effectiveFrom: day,
        at: at,
      ),
      throwsA(isA<InvalidCurrencyError>()),
    );
    expect(await db.select(db.reimbursableExpenses).get(), hasLength(1));
  });

  test('paying outside an invoice checks the whole request', () async {
    await repo.addDayRate(
      clientId: client,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    final e = await repo.logTime(
      clientId: client,
      date: day,
      minutes: 60,
      task: 'T',
      at: at,
    );
    Future<int> pay(List<int> ids, {int amount = 750, String c = 'EUR'}) =>
        repo.payOutsideInvoice(
          clientId: client,
          entryIds: ids,
          amountMinor: amount,
          currency: c,
          on: day,
          at: at,
        );
    await expectLater(pay([e], amount: 0), bad);
    await expectLater(pay([e], c: 'EURO'), bad);
    await expectLater(pay([]), bad);
    await expectLater(pay([e, e]), throwsA(isA<DuplicateEntryError>()));
    await pay([e]);
    await expectLater(pay([e]), throwsStateError);
    expect(await db.select(db.clientReceipts).get(), hasLength(1));
  });
}
