// Invoice balances and status "as at" a date: later events never change
// an earlier report. Synthetic values only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

int cents(int whole, [int fraction = 0]) => whole * 100 + fraction;

void main() {
  group('payment status and overdue apart', paymentAndOverdue);
  group('back-dated events', backdated);
  final oct31 = CalendarDate(2026, 10, 31);
  InvoiceAccount issued() => InvoiceAccount(
    totalMinor: cents(1569, 39),
    issuedOn: CalendarDate(2026, 10, 1),
    dueOn: CalendarDate(2026, 10, 15),
  );

  test('a November payment leaves the 31 October report alone', () {
    final a = issued()
      ..pay(
        Allocation(on: CalendarDate(2026, 10, 20), amountMinor: cents(1000)),
      );
    final before = (
      a.paidMinorOn(oct31),
      a.outstandingMinorOn(oct31),
      a.statusOn(oct31),
    );
    a.pay(
      Allocation(on: CalendarDate(2026, 11, 10), amountMinor: cents(569, 39)),
    );
    expect((
      a.paidMinorOn(oct31),
      a.outstandingMinorOn(oct31),
      a.statusOn(oct31),
    ), before);
    expect(before, (cents(1000), cents(569, 39), InvoiceStatus.overdue));
    expect(a.statusOn(CalendarDate(2026, 11, 30)), InvoiceStatus.paid);
  });

  test('a November reversal leaves the 31 October report alone', () {
    final payment = Allocation(
      on: CalendarDate(2026, 10, 20),
      amountMinor: cents(1569, 39),
    );
    final a = issued()..pay(payment);
    expect(a.statusOn(oct31), InvoiceStatus.paid);
    a.reverseAllocation(payment, on: CalendarDate(2026, 11, 5));
    expect(a.paidMinorOn(oct31), cents(1569, 39));
    expect(a.outstandingMinorOn(oct31), 0);
    expect(a.statusOn(oct31), InvoiceStatus.paid);
    // From the reversal on, it is owed again.
    final nov6 = CalendarDate(2026, 11, 6);
    expect(a.outstandingMinorOn(nov6), cents(1569, 39));
    expect(a.statusOn(nov6), InvoiceStatus.overdue);
    expect(a.outstandingMinor, cents(1569, 39));
  });

  test('a write-off and its reversal count only from their dates', () {
    final a = issued();
    final w = a.forfeit(on: CalendarDate(2026, 11, 20), reason: 'Closed');
    a.reverse(w, on: CalendarDate(2026, 11, 25));
    expect(a.badDebtMinorOn(oct31), 0);
    expect(a.badDebtMinorOn(CalendarDate(2026, 11, 22)), cents(1569, 39));
    expect(a.statusOn(CalendarDate(2026, 11, 22)), InvoiceStatus.forfeited);
    expect(a.badDebtMinorOn(CalendarDate(2026, 11, 26)), 0);
  });

  test('before it was issued an invoice is a draft', () {
    expect(issued().statusOn(CalendarDate(2026, 9, 30)), InvoiceStatus.draft);
  });
}

void paymentAndOverdue() {
  final due = CalendarDate(2026, 10, 15);
  InvoiceAccount issued({int grace = 0}) => InvoiceAccount(
    totalMinor: cents(1569, 39),
    issuedOn: CalendarDate(2026, 10, 1),
    dueOn: due,
    graceDays: grace,
  );

  test('part paid and overdue at once', () {
    final a = issued()
      ..pay(
        Allocation(on: CalendarDate(2026, 10, 10), amountMinor: cents(500)),
      );
    final day = CalendarDate(2026, 10, 31);
    expect(a.paymentStatusOn(day), PaymentStatus.partPaid);
    expect(a.overdueOn(day)?.daysLate, 16);
    expect(a.remindOn(day), isTrue);
  });

  test('unpaid and not yet due; then overdue with days late', () {
    final a = issued();
    expect(a.paymentStatusOn(due), PaymentStatus.unpaid);
    expect(a.overdueOn(due), isNull);
    expect(a.overdueOn(due.addDays(1))?.daysLate, 1);
  });

  test('grace delays overdue; days late still count from the due date', () {
    final a = issued(grace: 5);
    expect(a.overdueOn(due.addDays(5)), isNull);
    expect(a.overdueOn(due.addDays(6))?.daysLate, 6);
  });

  test('paid, forfeited and draft are never overdue', () {
    final late = CalendarDate(2026, 12, 1);
    final paid = issued()
      ..pay(Allocation(on: due, amountMinor: cents(1569, 39)));
    expect(
      (paid.paymentStatusOn(late), paid.overdueOn(late)),
      (PaymentStatus.paid, null),
    );
    final gone = issued()..forfeit(on: late, reason: 'Closed');
    expect(
      (gone.paymentStatusOn(late), gone.overdueOn(late)),
      (PaymentStatus.forfeited, null),
    );
    final draft = InvoiceAccount(totalMinor: 1);
    expect(
      (draft.paymentStatusOn(late), draft.overdueOn(late)),
      (PaymentStatus.draft, null),
    );
  });
}

void backdated() {
  InvoiceAccount issued() => InvoiceAccount(
    totalMinor: 10000,
    issuedOn: CalendarDate(2026, 10, 1),
    dueOn: CalendarDate(2026, 10, 15),
  );
  const refused = throwsStateError;

  test('a write-off takes what was outstanding on its own date', () {
    final a = issued()
      ..pay(Allocation(on: CalendarDate(2026, 11, 1), amountMinor: 3000));
    final w = a.forfeit(on: CalendarDate(2026, 11, 10), reason: 'Closed');
    expect(w.amountMinor, 7000);
  });

  test('a back-dated write-off must fit every later day', () {
    // On 20 October all 100.00 was owed, but 30.00 was paid on 1 November:
    // writing off 100.00 from 20 October would settle 130.00.
    final a = issued()
      ..pay(Allocation(on: CalendarDate(2026, 11, 1), amountMinor: 3000));
    expect(
      () => a.forfeit(on: CalendarDate(2026, 10, 20), reason: 'Closed'),
      refused,
    );
    expect(a.writeOffs, isEmpty);
  });

  test('a back-dated payment must fit every later day', () {
    final paid = Allocation(on: CalendarDate(2026, 11, 5), amountMinor: 10000);
    final a = issued()..pay(paid);
    a.reverseAllocation(paid, on: CalendarDate(2026, 12, 1));
    // Owed in full now, but from 5 November to 1 December it was settled.
    expect(
      () =>
          a.pay(Allocation(on: CalendarDate(2026, 10, 20), amountMinor: 5000)),
      refused,
    );
    a.pay(Allocation(on: CalendarDate(2026, 12, 2), amountMinor: 5000));
    expect(a.outstandingMinor, 5000);
  });

  test('nothing is paid or written off before the invoice was issued', () {
    final a = issued();
    expect(
      () => a.pay(Allocation(on: CalendarDate(2026, 9, 30), amountMinor: 1)),
      refused,
    );
    expect(
      () => a.forfeit(on: CalendarDate(2026, 9, 30), reason: 'Closed'),
      refused,
    );
  });

  test('a write-off is not reversed before it was made', () {
    final a = issued();
    final w = a.forfeit(on: CalendarDate(2026, 11, 20), reason: 'Closed');
    expect(() => a.reverse(w, on: CalendarDate(2026, 11, 19)), refused);
    a.reverse(w, on: CalendarDate(2026, 11, 20));
    expect(a.badDebtMinor, 0);
  });
}
