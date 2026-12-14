// Invoice balances and status "as at" a date: later events never change
// an earlier report. Synthetic values only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

int cents(int whole, [int fraction = 0]) => whole * 100 + fraction;

void main() {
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
