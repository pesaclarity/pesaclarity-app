import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/hours/hours.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';

import 'wrap_ledger.dart';

/// A made-up person's year and the one before: pay on the 1st, rent by
/// paybill, money home to Mum, groceries weekly, a December spike, a few
/// Fuliza draws. Synthetic: no real names or figures.
YearReview sampleYearReview({
  int year = 2026,
  CalendarDate? today,
  String? name = 'Amani',
  List<WrapBusinessLine> businesses = const [],
}) {
  var id = 0;
  LedgerEntry e(
    CalendarDate day,
    int shillings, {
    TransactionKind kind = TransactionKind.till,
    bool inflow = false,
    String? payee,
    int? categoryId,
    CategoryType? type = CategoryType.expense,
    LeakType leak = LeakType.none,
    int fee = 0,
  }) => LedgerEntry(
    id: ++id,
    accountId: 1,
    occurredAt: day.startInstant.add(const Duration(hours: 10)),
    amountMinor: shillings * 100,
    direction: inflow
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: kind,
    payeeName: payee,
    payeeId: payee?.hashCode,
    categoryId: categoryId,
    categoryType: type,
    leakType: leak,
    feeMinor: fee * 100,
  );
  final entries = [
    for (final y in [year - 1, year])
      for (var m = 1; m <= 12; m++) ...[
        e(
          CalendarDate(y, m, 1),
          y == year ? 120000 : 100000,
          inflow: true,
          kind: TransactionKind.received,
          payee: 'Employer',
          type: CategoryType.income,
        ),
        e(
          CalendarDate(y, m, 2),
          30000,
          kind: TransactionKind.paybill,
          payee: 'Rent paybill',
          categoryId: 2,
        ),
        e(
          CalendarDate(y, m, 5),
          y == year ? 12000 : 9000,
          kind: TransactionKind.sent,
          payee: 'Mum',
          leak: LeakType.family,
          fee: 110,
        ),
        for (final d in [6, 13, 20, 27])
          e(CalendarDate(y, m, d), 4000, payee: 'Naivas', categoryId: 1),
        e(CalendarDate(y, m, 18), 2500, payee: 'Shell', categoryId: 3),
        if (m == 4)
          e(
            CalendarDate(y, m, 9),
            45000,
            kind: TransactionKind.paybill,
            payee: 'School fees',
            categoryId: 4,
          ),
        if (m.isOdd && y == year - 1)
          e(
            CalendarDate(y, m, 28),
            500,
            kind: TransactionKind.fulizaDraw,
            inflow: true,
            type: null,
            fee: 5,
          ),
      ],
  ];
  return wrapReview(
    entries,
    year: year,
    today: today ?? CalendarDate(year, 12, 5),
    categoryKeys: const {
      1: 'groceries',
      2: 'rent',
      3: 'fuel',
      4: 'school_fees',
    },
    businesses: businesses,
    name: name,
  );
}

/// A made-up services business, as Personal's story lists it.
const sampleBusinessLine = (
  name: 'Amani Studio',
  currency: 'KES',
  profitMinor: 54000000,
);

/// A made-up services business's year and the one before: a client's
/// monthly payment filed as income, desk rent with its fee, a laptop in
/// June, hours worked in March and three invoices (one paid on time, one
/// late, one in US dollars still unpaid past its due date).
YearReview sampleBusinessReview({int year = 2026, CalendarDate? today}) {
  var id = 0;
  LedgerEntry e(
    CalendarDate day,
    int shillings, {
    bool inflow = false,
    CategoryType type = CategoryType.expense,
    int fee = 0,
    String? payee,
  }) => LedgerEntry(
    id: ++id,
    accountId: 1,
    occurredAt: day.startInstant.add(const Duration(hours: 10)),
    amountMinor: shillings * 100,
    direction: inflow
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: inflow ? TransactionKind.received : TransactionKind.paybill,
    payeeName: payee,
    payeeId: payee?.hashCode,
    categoryType: type,
    feeMinor: fee * 100,
  );
  return wrapReview(
    [
      for (final y in [year - 1, year])
        for (var m = 1; m <= 12; m++) ...[
          e(
            CalendarDate(y, m, 3),
            y == year ? 90000 : 70000,
            inflow: true,
            type: CategoryType.income,
            payee: 'Sample Client',
          ),
          e(CalendarDate(y, m, 6), 15000, payee: 'Desk rent', fee: 50),
          if (m == 6) e(CalendarDate(y, m, 20), 40000, payee: 'Laptop'),
        ],
    ],
    year: year,
    today: today ?? CalendarDate(year, 12, 5),
    space: wrapStudio,
    hours: [
      for (var d = 1; d <= 20; d++)
        HourEntry(
          id: d,
          client: 'Sample Client',
          project: 'Website',
          what: 'Build',
          day: CalendarDate(year, 3, d),
          minutes: 360,
        ),
    ],
    invoices: [
      (
        issuedOn: CalendarDate(year, 2, 1),
        dueOn: CalendarDate(year, 3, 1),
        amountMinor: 9000000,
        currency: 'KES',
        client: 'Sample Client',
        paidOn: CalendarDate(year, 2, 20),
      ),
      (
        issuedOn: CalendarDate(year, 4, 1),
        dueOn: CalendarDate(year, 5, 1),
        amountMinor: 9000000,
        currency: 'KES',
        client: 'Sample Client',
        paidOn: CalendarDate(year, 5, 15),
      ),
      (
        issuedOn: CalendarDate(year, 9, 1),
        dueOn: CalendarDate(year, 10, 1),
        amountMinor: 120000,
        currency: 'USD',
        client: 'Sample Agency',
        paidOn: null,
      ),
    ],
    name: 'Amani',
  );
}
