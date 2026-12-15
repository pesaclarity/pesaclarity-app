// A realistic, fully synthetic multi-project month, modelled on the
// owner's October figures (doc 16 §11) but with more going on: two
// clients in two currencies, three projects, a day-rate change mid-month,
// partial days, non-billable time, reimbursable expenses in three
// currencies, 5% withholding on fees, a part payment, an overdue invoice
// and a write-off. Every name and figure is invented. A real redacted
// invoice from the owner is still wanted (doc 12).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

int cents(int whole, [int fraction = 0]) => whole * 100 + fraction;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 12, 1, 9);
  final monthEnd = CalendarDate(2026, 11, 30);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int analytics; // EUR client, two projects
  late int studio; // USD client, one project

  Future<int> project(int client, String name, String currency) => db
      .into(db.contracts)
      .insert(
        ContractsCompanion.insert(
          client: name,
          currency: currency,
          pricing: 'daily',
          rateMinor: 0,
          partDay: 'prorate',
          invoiceEvery: 'month',
          createdAt: at,
          clientId: Value(client),
        ),
      );

  Future<void> work(
    int client,
    int project,
    List<(int day, int minutes)> days, {
    bool billable = true,
  }) async {
    for (final (d, m) in days) {
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 11, d),
        minutes: m,
        task: 'Project $project, day $d',
        billable: billable,
        contractId: project,
        at: at,
      );
    }
  }

  Future<void> expense(
    int client,
    String supplier,
    int day,
    int amount,
    String currency,
    int approved,
    String approvedIn,
  ) async {
    final id = await repo.addExpense(
      clientId: client,
      supplier: supplier,
      spentOn: CalendarDate(2026, 11, day),
      amountMinor: amount,
      currency: currency,
      at: at,
    );
    await repo.approveExpense(id, amountMinor: approved, currency: approvedIn);
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    analytics = await repo.addClient(
      name: 'Sample Analytics GmbH',
      defaultCurrency: 'EUR',
      at: at,
    );
    studio = await repo.addClient(
      name: 'Sample Studio LLC',
      defaultCurrency: 'USD',
      at: at,
    );
    // EUR 60 a day, then EUR 75 from 16 November.
    for (final (amount, day) in [(cents(60), 1), (cents(75), 16)]) {
      await repo.addDayRate(
        clientId: analytics,
        amountMinor: amount,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, day == 1 ? 1 : 11, day),
        at: at,
      );
    }
    await repo.addDayRate(
      clientId: studio,
      amountMinor: cents(500),
      currency: 'USD',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    final a1 = await project(analytics, 'Data platform', 'EUR');
    final a2 = await project(analytics, 'Reporting', 'EUR');
    final b1 = await project(studio, 'Brand site', 'USD');
    // At EUR 60: 3 full days and 6 h 15 min, then a half day and a day.
    await work(analytics, a1, [(2, 480), (3, 480), (4, 480), (5, 375)]);
    await work(analytics, a2, [(9, 240), (10, 480)]);
    // At EUR 75: two days and 5 hours.
    await work(analytics, a1, [(17, 480), (18, 480)]);
    await work(analytics, a2, [(19, 300)]);
    // Not billed: internal time.
    await work(analytics, a2, [(20, 120)], billable: false);
    await work(studio, b1, [(2, 480), (3, 480), (4, 240), (5, 480), (6, 90)]);
    await work(studio, b1, [(6, 60)], billable: false);
    // Reimbursements, approved in the invoice currency as supplied.
    await expense(
      analytics,
      'Sample Air',
      6,
      cents(120),
      'USD',
      cents(110, 40),
      'EUR',
    );
    await expense(
      analytics,
      'Sample Hotel',
      12,
      cents(45),
      'GBP',
      cents(52, 65),
      'EUR',
    );
    await expense(
      analytics,
      'Sample Taxi',
      18,
      cents(3500),
      'KES',
      cents(23, 10),
      'EUR',
    );
    await expense(
      studio,
      'Sample Print',
      4,
      cents(6450),
      'KES',
      cents(50),
      'USD',
    );
  });
  tearDown(() => db.close());

  Future<int> billMonth(int client, String currency, String rate) async {
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 11, 1),
      to: monthEnd,
      requestId: 'nov-$client',
      at: at,
    );
    await repo.confirmRates(
      id,
      fees: RateChoice.entered(
        from: currency,
        to: 'KES',
        text: rate,
        effectiveFrom: monthEnd,
      ),
      at: at,
    );
    await repo.issue(id, on: monthEnd, dueDays: 14);
    return id;
  }

  test('the month bills both clients exactly, per rate line', () async {
    final a = await billMonth(analytics, 'EUR', '147.34');
    final b = await billMonth(studio, 'USD', '129.5');
    final ia = await repo.invoice(a);
    // 2,535 min at EUR 60 = 316.875 → 316.88; 1,260 min at EUR 75 =
    // 196.875 → 196.88; reimbursements 110.40 + 52.65 + 23.10.
    expect(
      (ia.feesMinor, ia.costsMinor, ia.currency),
      (cents(513, 76), cents(186, 15), 'EUR'),
    );
    final feeLines = [
      for (final l in await repo.linesOf(a))
        if (l.kind == 'fees') (l.minutes, l.rateMinor, l.amountMinor),
    ];
    expect(feeLines, [
      (2535, cents(60), cents(316, 88)),
      (1260, cents(75), cents(196, 88)),
    ]);
    final ib = await repo.invoice(b);
    // 1,770 min at USD 500 = 1,843.75; one reimbursement USD 50.00.
    expect(
      (ib.feesMinor, ib.costsMinor, ib.currency),
      (cents(1843, 75), cents(50), 'USD'),
    );
    // Non-billable time is never billed.
    final unbilled = await (db.select(
      db.hourEntries,
    )..where((h) => h.invoiceId.isNull())).get();
    expect(
      [for (final h in unbilled) (h.minutes, h.billable)],
      [(120, false), (60, false)],
    );
    expect(ia.number, isNot(ib.number));
  });

  test(
    'payments, withholding, overdue and a write-off, as at each date',
    () async {
      final a = await billMonth(analytics, 'EUR', '147.34');
      final b = await billMonth(studio, 'USD', '129.5');

      // Analytics: EUR 400 on 10 December, then the rest less 5% WHT on
      // fees (513.76 × 5% = 25.688 → 25.69) on 20 December.
      await repo.allocate(
        a,
        on: CalendarDate(2026, 12, 10),
        amountMinor: cents(400),
        at: at,
      );
      final dec15 = CalendarDate(2026, 12, 15);
      var account = await repo.account(a);
      expect(
        (account.paymentStatusOn(dec15), account.overdueOn(dec15)),
        (PaymentStatus.partPaid, const Overdue(1)),
      );
      await repo.allocate(
        a,
        on: CalendarDate(2026, 12, 20),
        amountMinor: cents(274, 22),
        at: at,
      );
      await repo.allocate(
        a,
        on: CalendarDate(2026, 12, 20),
        amountMinor: cents(25, 69),
        kind: AllocationKind.withheldTax,
        at: at,
      );
      account = await repo.account(a);
      final dec31 = CalendarDate(2026, 12, 31);
      expect(account.paymentStatusOn(dec31), PaymentStatus.paid);
      // As at 15 December the later payment and WHT are not there.
      expect(account.outstandingMinorOn(dec15), cents(299, 91));

      // Studio: USD 1,000 on 5 December; due 14 December; overdue and part
      // paid at once until the rest is written off on 15 January.
      await repo.allocate(
        b,
        on: CalendarDate(2026, 12, 5),
        amountMinor: cents(1000),
        at: at,
      );
      account = await repo.account(b);
      expect(
        (account.paymentStatusOn(dec31), account.overdueOn(dec31)),
        (PaymentStatus.partPaid, const Overdue(17)),
      );
      await repo.forfeit(
        b,
        on: CalendarDate(2027, 1, 15),
        reason: 'Client stopped trading',
        at: at,
      );
      account = await repo.account(b);
      final jan31 = CalendarDate(2027, 1, 31);
      expect(
        (account.paymentStatusOn(jan31), account.overdueOn(jan31)),
        (PaymentStatus.forfeited, null),
      );
      expect(account.paymentStatusOn(dec31), PaymentStatus.partPaid);

      // Positions per currency, as at the end of December and of January.
      final eur = await repo.position(analytics, 'EUR', asOf: dec31);
      expect(
        (
          eur.earnedMinor,
          eur.invoicedMinor,
          eur.cashReceivedMinor,
          eur.withheldTaxMinor,
          eur.outstandingMinor,
        ),
        (cents(513, 76), cents(699, 91), cents(674, 22), cents(25, 69), 0),
      );
      final usdDec = await repo.position(studio, 'USD', asOf: dec31);
      final usdJan = await repo.position(studio, 'USD', asOf: jan31);
      expect(
        (
          usdDec.cashReceivedMinor,
          usdDec.outstandingMinor,
          usdDec.writtenOffMinor,
        ),
        (cents(1000), cents(893, 75), 0),
      );
      expect(
        (
          usdJan.cashReceivedMinor,
          usdJan.outstandingMinor,
          usdJan.writtenOffMinor,
        ),
        (cents(1000), 0, cents(893, 75)),
      );
      // Revenue never changes with payment or write-off; journals balance.
      for (final id in [a, b]) {
        final journal = await repo.journal(id);
        expect(journal.fold(0, (s, p) => s + p.amountMinor), 0);
      }
      expect(usdJan.invoicedMinor, cents(1893, 75));
    },
  );

  test('entries inherit their invoice status per project', () async {
    final b = await billMonth(studio, 'USD', '129.5');
    final entries = await (db.select(
      db.hourEntries,
    )..where((h) => h.invoiceId.equals(b))).get();
    expect(entries, hasLength(5));
    expect(entries.map((e) => e.contractId).toSet(), hasLength(1));
    await repo.allocate(
      b,
      on: CalendarDate(2026, 12, 5),
      amountMinor: cents(1000),
      at: at,
    );
    expect(
      await repo.entryStatus(entries.first.id),
      EntryPaymentStatus.partPaid,
    );
  });
}
