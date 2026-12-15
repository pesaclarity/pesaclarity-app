// The owner's October acceptance fixture (doc 16 §11) end to end against
// the real database and repository: time entries → monthly draft → atomic
// issue → part payment → the rest with withholding tax, and the forfeit /
// reversal path. Synthetic data; figures as the owner gave them.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/billing.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/consulting/billing/ledger.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import 'consulting_october_fixture_test.dart' show cents, octoberEntries;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 11, 1, 9);
  final issueDay = CalendarDate(2026, 10, 31);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int client;
  late List<int> entryIds;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    client = await repo.addClient(
      name: 'Example Client GmbH',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: cents(60),
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    entryIds = [
      for (final e in octoberEntries())
        await repo.logTime(
          clientId: client,
          date: e.date,
          minutes: e.minutes,
          task: e.task,
          at: at,
        ),
    ];
    // Owner default 2: the reimbursement is supplied per expense in EUR;
    // no USD/EUR rate is derived. The two parts add up to EUR 249.39.
    for (final (supplier, day, usd, eur) in [
      ('Supplier A', 6, cents(116), cents(109, 86)),
      ('Supplier B', 20, cents(147, 35), cents(139, 53)),
    ]) {
      final id = await repo.addExpense(
        clientId: client,
        supplier: supplier,
        spentOn: CalendarDate(2026, 10, day),
        amountMinor: usd,
        currency: 'USD',
        at: at,
      );
      await repo.approveExpense(id, amountMinor: eur, currency: 'EUR');
    }
  });
  tearDown(() => db.close());

  Future<int> draft([String request = 'october-2026']) => repo.draftForPeriod(
    clientId: client,
    from: CalendarDate(2026, 10, 1),
    to: issueDay,
    requestId: request,
    at: at,
  );

  /// The consultant's own rate, typed and confirmed before issue.
  Future<void> confirm(int id) => repo.confirmRates(
    id,
    fees: RateChoice.entered(
      from: 'EUR',
      to: 'KES',
      text: '147.34',
      effectiveFrom: issueDay,
    ),
    at: at,
  );

  Future<void> issue(int id) async {
    await confirm(id);
    await repo.issue(id, on: issueDay);
  }

  void expectBalanced(List<BillingPosting> postings) {
    expect(postings.fold(0, (s, p) => s + p.amountMinor), 0);
  }

  test('draft: 22 days, EUR 1,569.39, entries locked, idempotent', () async {
    final id = await draft();
    expect(await draft(), id);
    expect(await db.select(db.invoices).get(), hasLength(1));
    final inv = await (db.select(
      db.invoices,
    )..where((i) => i.id.equals(id))).getSingle();
    expect(inv.status, 'draft');
    expect(inv.feesMinor, cents(1320));
    expect(inv.costsMinor, cents(249, 39));
    final lines = await db.select(db.invoiceLines).get();
    final fee = lines.singleWhere((l) => l.kind == 'fees');
    expect(fee.minutes, 176 * 60);
    expect(fee.minutesPerDay, 480);
    expect(fee.rateMinor, cents(60));
    expect(await db.select(db.expenseAllocations).get(), hasLength(2));
    final hours = await db.select(db.hourEntries).get();
    expect(hours.every((h) => h.invoiceId == id), isTrue);
    expect(await repo.entryStatus(entryIds.first), EntryPaymentStatus.billed);
    expect((await repo.account(id)).statusOn(issueDay), InvoiceStatus.draft);
    expect(await repo.journal(id), isEmpty);
    // Earned before invoiced.
    final p = await repo.position(
      client,
      'EUR',
      asOf: CalendarDate(2027, 12, 31),
    );
    expect(p.earnedMinor, cents(1320));
    expect(p.invoicedMinor, 0);
  });

  test('issue: series number, KES reference, journal balanced', () async {
    final id = await draft();
    await confirm(id);
    final inv = await repo.issue(id, on: issueDay);
    expect(inv.number, 'INV-2026-001');
    expect(inv.status, 'issued');
    expect(inv.fxRateMicros, 147340000);
    expect(inv.fxSource, 'manual');
    expect((await repo.issue(id, on: issueDay)).number, 'INV-2026-001');
    final figures = await repo.figuresOf(id);
    expect(figures.feesReferenceMinor, cents(194488, 80));
    expect(figures.reimbursedReferenceMinor, cents(36745, 12));
    expect(figures.totalReferenceMinor, cents(231233, 92));
    final journal = await repo.journal(id);
    expectBalanced(journal);
    final b = balances(journal);
    expect(b[BillingAccount.receivable], cents(1569, 39));
    expect(b[BillingAccount.professionalFees], -cents(1320));
    expect(b[BillingAccount.recoveries], -cents(249, 39));
    // The eTIMS invoice reconciles to fees and adds no revenue.
    final etims = await repo.attachEtims(
      id,
      reference: 'ETIMS-TEST-REF',
      on: issueDay,
      amountMinor: cents(194488, 80),
      currency: 'KES',
      at: at,
    );
    final doc = await (db.select(
      db.etimsDocuments,
    )..where((d) => d.id.equals(etims))).getSingle();
    expect(doc.matchedComponent, 'professionalFees');
    expect(balances(await repo.journal(id)), b);
    // The next invoice of the year takes the next number.
    final next = await draft('november');
    await confirm(next);
    expect((await repo.issue(next, on: issueDay)).number, 'INV-2026-002');
  });

  test('an unconfirmed rate stops issue and leaves the draft', () async {
    final id = await draft();
    await expectLater(
      repo.issue(id, on: CalendarDate(2026, 11, 2)),
      throwsA(isA<MissingRateError>()),
    );
    final inv = await (db.select(
      db.invoices,
    )..where((i) => i.id.equals(id))).getSingle();
    expect(inv.status, 'draft');
    expect(await db.select(db.invoiceSeries).get(), isEmpty);
  });

  test('part payment, then the rest with withholding tax: paid', () async {
    final id = await draft();
    await issue(id);
    final day = CalendarDate(2026, 11, 5);
    await repo.allocate(id, on: day, amountMinor: cents(1000), at: at);
    expect((await repo.account(id)).statusOn(day), InvoiceStatus.partPaid);
    expect(await repo.entryStatus(entryIds.last), EntryPaymentStatus.partPaid);
    var p = await repo.position(
      client,
      'EUR',
      asOf: CalendarDate(2027, 12, 31),
    );
    expect(
      (p.earnedMinor, p.invoicedMinor, p.cashReceivedMinor, p.outstandingMinor),
      (cents(1320), cents(1569, 39), cents(1000), cents(569, 39)),
    );
    // 5% of the fees withheld, recorded: short only by it counts as paid.
    await repo.allocate(id, on: day, amountMinor: cents(503, 39), at: at);
    await repo.allocate(
      id,
      on: day,
      amountMinor: cents(66),
      kind: AllocationKind.withheldTax,
      at: at,
    );
    expect((await repo.account(id)).statusOn(day), InvoiceStatus.paid);
    expect(await repo.entryStatus(entryIds.first), EntryPaymentStatus.paid);
    p = await repo.position(client, 'EUR', asOf: CalendarDate(2027, 12, 31));
    expect(p.outstandingMinor, 0);
    // Cash received excludes the EUR 66.00 withheld (5% of fees).
    expect(p.cashReceivedMinor, cents(1503, 39));
    expect(p.withheldTaxMinor, cents(66));
    expect(p.bankChargesMinor, 0);
    expect(p.writtenOffMinor, 0);
    expect(p.settledMinor, cents(1569, 39));
    final journal = await repo.journal(id);
    expectBalanced(journal);
    final b = balances(journal);
    expect(b[BillingAccount.receivable], 0);
    expect(b[BillingAccount.withholdingTaxCredit], cents(66));
    expect(b[BillingAccount.cashReceived], cents(1503, 39));
    expect(b[BillingAccount.professionalFees], -cents(1320));
    // Nothing more can be applied.
    await expectLater(
      repo.allocate(id, on: day, amountMinor: 1, at: at),
      throwsStateError,
    );
  });

  test('forfeit the rest, reverse it, and reverse a payment', () async {
    final id = await draft();
    await issue(id);
    final day = CalendarDate(2026, 11, 5);
    final paid = await repo.allocate(
      id,
      on: day,
      amountMinor: cents(1000),
      at: at,
    );
    final late = CalendarDate(2027, 2, 1);
    final w = await repo.forfeit(id, on: late, reason: 'Client closed', at: at);
    var account = await repo.account(id);
    expect(account.badDebtMinor, cents(569, 39));
    expect(account.statusOn(late), InvoiceStatus.forfeited);
    expect(account.remindOn(late), isFalse);
    expect(
      await repo.entryStatus(entryIds.first),
      EntryPaymentStatus.forfeited,
    );
    var journal = await repo.journal(id);
    expectBalanced(journal);
    expect(balances(journal)[BillingAccount.badDebt], cents(569, 39));
    expect(balances(journal)[BillingAccount.receivable], 0);
    // Revenue earned and invoiced unchanged.
    expect(balances(journal)[BillingAccount.professionalFees], -cents(1320));
    expect(
      (await repo.position(
        client,
        'EUR',
        asOf: CalendarDate(2027, 12, 31),
      )).invoicedMinor,
      cents(1569, 39),
    );

    await repo.reverseWriteOff(w, on: late, reason: 'Client paid after all');
    account = await repo.account(id);
    expect(account.outstandingMinor, cents(569, 39));
    expect(account.statusOn(late), InvoiceStatus.overdue);
    expect(await db.select(db.invoiceWriteOffs).get(), hasLength(1));

    await repo.reverseAllocation(paid, on: late, reason: 'Bounced', at: at);
    account = await repo.account(id);
    expect(account.outstandingMinor, cents(1569, 39));
    expect(await db.select(db.invoicePayments).get(), hasLength(2));
    journal = await repo.journal(id);
    expectBalanced(journal);
    expect(balances(journal)[BillingAccount.receivable], cents(1569, 39));
    await expectLater(
      repo.reverseAllocation(paid, on: late, reason: 'Again', at: at),
      throwsStateError,
    );
  });

  test('a report as at 30 November ignores a December reversal', () async {
    final id = await draft();
    await issue(id);
    final paid = await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 5),
      amountMinor: cents(1569, 39),
      at: at,
    );
    final nov30 = CalendarDate(2026, 11, 30);
    var account = await repo.account(id);
    final before = (
      account.paidMinorOn(nov30),
      account.outstandingMinorOn(nov30),
      account.statusOn(nov30),
    );
    expect(before, (cents(1569, 39), 0, InvoiceStatus.paid));
    await repo.reverseAllocation(
      paid,
      on: CalendarDate(2026, 12, 3),
      reason: 'Bounced',
      at: at,
    );
    account = await repo.account(id);
    expect((
      account.paidMinorOn(nov30),
      account.outstandingMinorOn(nov30),
      account.statusOn(nov30),
    ), before);
    expect(account.outstandingMinor, cents(1569, 39));
    // Back-dated to a day it was already settled: refused, so no day
    // ever shows more paid than invoiced.
    await expectLater(
      repo.allocate(id, on: nov30, amountMinor: cents(1), at: at),
      throwsStateError,
    );
  });

  test('write-off dates: not before issue, reversal not before it', () async {
    final id = await draft();
    await issue(id);
    await expectLater(
      repo.forfeit(id, on: CalendarDate(2026, 10, 30), reason: 'X', at: at),
      throwsStateError,
    );
    final w = await repo.forfeit(
      id,
      on: CalendarDate(2026, 12, 1),
      reason: 'Client closed',
      at: at,
    );
    await expectLater(
      repo.reverseWriteOff(w, on: CalendarDate(2026, 11, 30)),
      throwsStateError,
    );
    expect((await repo.account(id)).badDebtMinor, cents(1569, 39));
  });

  test('the position as at 30 November ignores later events', () async {
    final id = await draft();
    await issue(id);
    final paid = await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 5),
      amountMinor: cents(1000),
      at: at,
    );
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 5),
      amountMinor: cents(66),
      kind: AllocationKind.withheldTax,
      at: at,
    );
    final nov30 = CalendarDate(2026, 11, 30);
    (int, int, int, int, int, int, int) figures(BillingPosition p) => (
      p.earnedMinor,
      p.invoicedMinor,
      p.cashReceivedMinor,
      p.withheldTaxMinor,
      p.outstandingMinor,
      p.writtenOffMinor,
      p.fxDifferenceReferenceMinor,
    );
    final before = figures(await repo.position(client, 'EUR', asOf: nov30));
    expect(before, (
      cents(1320),
      cents(1569, 39),
      cents(1000),
      cents(66),
      cents(503, 39),
      0,
      0,
    ));
    // December: more work, the payment reversed, the rest written off.
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 12, 1),
      minutes: 480,
      task: 'December',
      at: at,
    );
    await repo.reverseAllocation(
      paid,
      on: CalendarDate(2026, 12, 2),
      reason: 'Bounced',
      at: at,
    );
    await repo.forfeit(
      id,
      on: CalendarDate(2026, 12, 3),
      reason: 'Client closed',
      at: at,
    );
    expect(figures(await repo.position(client, 'EUR', asOf: nov30)), before);
    // Before issue nothing was invoiced; work was already earned.
    final oct15 = await repo.position(
      client,
      'EUR',
      asOf: CalendarDate(2026, 10, 15),
    );
    expect((oct15.invoicedMinor, oct15.outstandingMinor), (0, 0));
    final later = await repo.position(
      client,
      'EUR',
      asOf: CalendarDate(2026, 12, 31),
    );
    expect(
      (later.earnedMinor, later.cashReceivedMinor, later.writtenOffMinor),
      (cents(1380), 0, cents(1503, 39)),
    );
  });

  test('a later rate change leaves logged and billed work alone', () async {
    final id = await draft();
    await issue(id);
    await repo.addDayRate(
      clientId: client,
      amountMinor: cents(75),
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 10, 15),
      at: at,
    );
    expect((await repo.figuresOf(id)).feesMinor, cents(1320));
    await expectLater(
      db.customStatement('UPDATE billing_rates SET amount_minor = 1'),
      throwsA(anything),
    );
  });

  test('work paid outside an invoice is never billed', () async {
    await repo.payOutsideInvoice(
      clientId: client,
      entryIds: [entryIds.first],
      amountMinor: cents(52, 50),
      currency: 'EUR',
      on: CalendarDate(2026, 10, 2),
      at: at,
    );
    expect(await repo.entryStatus(entryIds.first), EntryPaymentStatus.paid);
    final id = await draft();
    final inv = await (db.select(
      db.invoices,
    )..where((i) => i.id.equals(id))).getSingle();
    expect(inv.feesMinor, cents(1320) - cents(52, 50));
    await expectLater(
      repo.payOutsideInvoice(
        clientId: client,
        entryIds: [entryIds.last],
        amountMinor: 1,
        currency: 'EUR',
        on: issueDay,
        at: at,
      ),
      throwsStateError,
    );
  });
}
