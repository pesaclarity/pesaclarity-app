// Owner's mandatory consulting acceptance fixture (doc 16): one October
// of daily-rate work billed in EUR with supplied reimbursements, a EUR/KES
// snapshot and an attached eTIMS invoice. Synthetic data; figures as the
// owner gave them.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/billing.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// EUR / USD / KES in cents.
int cents(int whole, [int fraction = 0]) => whole * 100 + fraction;

/// 26 entries, 176 hours: 18 of 7 h and 8 of 6 h 15 min, on October's
/// weekdays, two on some days.
List<TimeEntry> octoberEntries() {
  final days = [
    for (var d = 1; d <= 31; d++)
      if (CalendarDate(2026, 10, d).weekday <= DateTime.friday)
        CalendarDate(2026, 10, d),
  ];
  return [
    for (var i = 0; i < 26; i++)
      TimeEntry(
        id: i + 1,
        date: days[i % days.length],
        minutes: i < 18 ? 7 * 60 : 6 * 60 + 15,
        task: 'Task ${i + 1}',
      ),
  ];
}

void main() {
  final rate = DayRate(
    amountMinor: cents(60),
    currency: 'EUR',
    effectiveFrom: CalendarDate(2026, 1, 1),
  );
  final eurKes = FxSnapshot(
    from: 'EUR',
    to: 'KES',
    rateMicros: 147340000, // 147.34
    date: CalendarDate(2026, 10, 31),
    source: 'Owner supplied (test)',
  );

  InvoiceFigures october({BillingRegister? register}) {
    final lines = (register ?? BillingRegister()).bill(
      invoiceKey: 1,
      entries: octoberEntries(),
      schedule: RateSchedule([rate]),
    );
    return InvoiceFigures(
      fees: lines,
      reimbursements: [
        Reimbursement(
          amountMinor: cents(249, 39),
          currency: 'EUR',
          costs: [
            SupplierCost(
              supplier: 'Supplier A',
              date: CalendarDate(2026, 10, 6),
              amountMinor: cents(116),
              currency: 'USD',
            ),
            SupplierCost(
              supplier: 'Supplier B',
              date: CalendarDate(2026, 10, 20),
              amountMinor: cents(147, 35),
              currency: 'USD',
            ),
          ],
        ),
      ],
      reference: eurKes,
    );
  }

  test('time: 26 entries, 176 hours, 22 days exactly', () {
    final entries = octoberEntries();
    expect(entries, hasLength(26));
    expect(entries.every((e) => e.date.month == 10), isTrue);
    final minutes = entries.fold(0, (s, e) => s + e.minutes);
    expect(minutes, 176 * 60);
    final lines = october().fees;
    expect(lines, hasLength(1));
    expect(lines.single.days, Fraction(22, 1));
  });

  test('fees, reimbursement and total in EUR', () {
    final invoice = october();
    expect(invoice.currency, 'EUR');
    expect(invoice.feesMinor, cents(1320));
    expect(invoice.reimbursements.single.costTotals, {'USD': cents(263, 35)});
    expect(invoice.reimbursements.single.source, AmountSource.supplied);
    expect(invoice.reimbursedMinor, cents(249, 39));
    expect(invoice.totalMinor, cents(1569, 39));
    expect(invoice.revenueMinor, cents(1320));
  });

  test('KES at the 147.34 snapshot', () {
    final invoice = october();
    expect(invoice.feesReferenceMinor, cents(194488, 80));
    expect(invoice.reimbursedReferenceMinor, cents(36745, 12));
    expect(invoice.totalReferenceMinor, cents(231233, 92));
  });

  test('the eTIMS invoice reconciles to fees and adds no revenue', () {
    final invoice = october();
    final before = invoice.revenueMinor;
    final etims = EtimsDocument(
      reference: 'SYNTHETIC-ETIMS-001',
      date: CalendarDate(2026, 10, 31),
      amountMinor: cents(194488, 80),
      currency: 'KES',
    );
    expect(etims.reconcile(invoice), EtimsMatch.professionalFees);
    expect(invoice.revenueMinor, before);
    expect(invoice.totalReferenceMinor, cents(231233, 92));
  });

  test('a later rate change leaves the snapshot alone', () {
    final schedule = RateSchedule([rate]);
    final lines = BillingRegister().bill(
      invoiceKey: 1,
      entries: octoberEntries(),
      schedule: schedule,
    );
    schedule.add(
      DayRate(
        amountMinor: cents(75),
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 10, 1),
      ),
    );
    expect(lines.single.amountMinor, cents(1320));
    expect(lines.single.rate.amountMinor, cents(60));
    expect(schedule.rateOn(CalendarDate(2026, 10, 15)).amountMinor, cents(75));
  });

  test('an entry is never billed twice', () {
    final register = BillingRegister();
    october(register: register);
    expect(() => october(register: register), throwsStateError);
    expect(
      () => register.payOutsideInvoice([1]),
      throwsStateError,
      reason: 'a billed entry is paid through its invoice',
    );
  });

  test('a request naming an entry twice is refused before anything', () {
    final register = BillingRegister();
    final entries = octoberEntries();
    expect(
      () => register.bill(
        invoiceKey: 1,
        entries: [...entries, entries.first],
        schedule: RateSchedule([rate]),
      ),
      throwsA(isA<DuplicateEntryError>().having((e) => e.entryIds, 'ids', [1])),
    );
    // Nothing was recorded: the same entries bill cleanly after.
    expect(register.invoiceOf(1), isNull);
    expect(
      register.bill(
        invoiceKey: 1,
        entries: entries,
        schedule: RateSchedule([rate]),
      ),
      isNotEmpty,
    );
  });

  test('paying outside an invoice is all or nothing', () {
    final register = BillingRegister();
    register.bill(
      invoiceKey: 1,
      entries: [octoberEntries()[2]],
      schedule: RateSchedule([rate]),
    );
    // Entry 3 is billed: the whole request is refused, 1 and 2 untouched.
    expect(() => register.payOutsideInvoice([1, 2, 3]), throwsStateError);
    expect(
      (register.isPaidOutside(1), register.isPaidOutside(2)),
      (false, false),
    );
    expect(
      () => register.payOutsideInvoice([4, 4]),
      throwsA(isA<DuplicateEntryError>()),
    );
    expect(register.isPaidOutside(4), isFalse);
    register.payOutsideInvoice([1, 2]);
    expect(() => register.payOutsideInvoice([2]), throwsStateError);
  });

  test('work paid outside an invoice cannot be billed later', () {
    final register = BillingRegister()..payOutsideInvoice([5]);
    expect(
      () => register.bill(
        invoiceKey: 2,
        entries: [octoberEntries()[4]],
        schedule: RateSchedule([rate]),
      ),
      throwsStateError,
    );
    expect(
      entryPaymentStatus(paidOutsideInvoice: register.isPaidOutside(5)),
      EntryPaymentStatus.paid,
    );
  });

  test('a partial day is prorated exactly', () {
    final lines = BillingRegister().bill(
      invoiceKey: 3,
      entries: [
        TimeEntry(
          id: 99,
          date: CalendarDate(2026, 10, 2),
          minutes: 4 * 60,
          task: 'Half day',
        ),
      ],
      schedule: RateSchedule([rate]),
    );
    expect(lines.single.days, Fraction(1, 2));
    expect(lines.single.amountMinor, cents(30));
  });

  test('a missing rate is an error, never substituted', () {
    final rates = FxRates([eurKes]);
    expect(
      rates.snapshot('EUR', 'KES', CalendarDate(2026, 10, 31)).rateMicros,
      147340000,
    );
    expect(
      () => rates.snapshot('USD', 'KES', CalendarDate(2026, 10, 31)),
      throwsA(isA<MissingRateError>()),
    );
    expect(
      () => rates.snapshot('EUR', 'KES', CalendarDate(2026, 11, 1)),
      throwsA(isA<MissingRateError>()),
    );
    final noSnapshot = InvoiceFigures(fees: october().fees);
    expect(() => noSnapshot.totalReferenceMinor, throwsStateError);
  });

  group('payment status', () {
    InvoiceAccount issued() => InvoiceAccount(
      totalMinor: cents(1569, 39),
      issuedOn: CalendarDate(2026, 11, 1),
      dueOn: CalendarDate(2026, 11, 15),
    );

    test('draft, issued, part paid, then paid', () {
      expect(
        InvoiceAccount(totalMinor: 1).statusOn(CalendarDate(2026, 11, 1)),
        InvoiceStatus.draft,
      );
      final account = issued();
      final day = CalendarDate(2026, 11, 5);
      expect(account.statusOn(day), InvoiceStatus.issued);
      expect(account.entryStatus(), EntryPaymentStatus.billed);
      account.pay(Allocation(on: day, amountMinor: cents(1000)));
      expect(account.statusOn(day), InvoiceStatus.partPaid);
      expect(account.entryStatus(), EntryPaymentStatus.partPaid);
      account.pay(Allocation(on: day, amountMinor: cents(569, 39)));
      expect(account.statusOn(day), InvoiceStatus.paid);
      expect(account.entryStatus(), EntryPaymentStatus.paid);
      expect(account.outstandingMinor, 0);
    });

    test('overdue is derived from the due date', () {
      final account = issued();
      expect(
        account.statusOn(CalendarDate(2026, 11, 15)),
        InvoiceStatus.issued,
      );
      expect(
        account.statusOn(CalendarDate(2026, 11, 16)),
        InvoiceStatus.overdue,
      );
      expect(account.remindOn(CalendarDate(2026, 11, 16)), isTrue);
    });

    test('forfeit the rest after a part payment, then reverse it', () {
      final account = issued()
        ..pay(
          Allocation(on: CalendarDate(2026, 11, 5), amountMinor: cents(1000)),
        );
      final late = CalendarDate(2027, 1, 10);
      final writeOff = account.forfeit(on: late, reason: 'Client closed');
      expect(writeOff.amountMinor, cents(569, 39));
      expect(account.badDebtMinor, cents(569, 39));
      expect(account.outstandingMinor, 0);
      expect(account.statusOn(late), InvoiceStatus.forfeited);
      expect(account.remindOn(late), isFalse);
      expect(account.entryStatus(), EntryPaymentStatus.forfeited);
      expect(account.totalMinor, cents(1569, 39), reason: 'revenue unchanged');
      expect(() => account.forfeit(on: late, reason: ' '), throwsArgumentError);

      account.reverse(writeOff, on: CalendarDate(2027, 1, 12), reason: 'Paid');
      expect(account.writeOffs, hasLength(1), reason: 'nothing deleted');
      expect(account.badDebtMinor, 0);
      expect(account.outstandingMinor, cents(569, 39));
      // From the reversal on it is overdue again; as at 10 January it
      // stays forfeited, because a later event never rewrites the past.
      expect(
        account.statusOn(CalendarDate(2027, 1, 12)),
        InvoiceStatus.overdue,
      );
      expect(account.statusOn(late), InvoiceStatus.forfeited);
      expect(account.entryStatus(), EntryPaymentStatus.partPaid);
    });

    test('short only by recorded WHT and a bank charge is Paid', () {
      final account = issued();
      final day = CalendarDate(2026, 11, 20);
      account
        ..pay(Allocation(on: day, amountMinor: cents(1490, 39)))
        ..pay(
          Allocation(
            on: day,
            amountMinor: cents(75),
            kind: AllocationKind.withheldTax,
          ),
        )
        ..pay(
          Allocation(
            on: day,
            amountMinor: cents(4),
            kind: AllocationKind.bankCharge,
          ),
        );
      expect(account.statusOn(day), InvoiceStatus.paid);
      // Settled in full, but only the payment is cash.
      expect(account.cashReceivedMinor, cents(1490, 39));
      expect(account.withheldTaxMinor, cents(75));
      expect(account.bankChargesMinor, cents(4));
      expect(account.paidMinor, cents(1569, 39));
    });

    test('a per-client grace period delays overdue', () {
      final account = InvoiceAccount(
        totalMinor: 100,
        issuedOn: CalendarDate(2026, 11, 1),
        dueOn: CalendarDate(2026, 11, 15),
        graceDays: 5,
      );
      expect(
        account.statusOn(CalendarDate(2026, 11, 20)),
        InvoiceStatus.issued,
      );
      expect(
        account.statusOn(CalendarDate(2026, 11, 21)),
        InvoiceStatus.overdue,
      );
    });

    test('entries inherit their invoice status', () {
      expect(entryPaymentStatus(), EntryPaymentStatus.unbilled);
      expect(entryPaymentStatus(invoice: issued()), EntryPaymentStatus.billed);
    });
  });
}
