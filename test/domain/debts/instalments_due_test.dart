import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/debts/instalments_due.dart';
import 'package:pesaclarity/src/domain/debts/next_due.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Audit SB-8, made-up money: today Thursday 10 December 2026, next money
// on Friday 25 December. A debt's instalment due before then is set aside
// even when no Plan bill names it.

final _today = CalendarDate(2026, 12, 10);
final _horizon = CalendarDate(2026, 12, 25);

Debt _bankLoan({
  int balance = 20000000,
  int minimum = 500000,
  NextDue? next,
  String? currency,
}) => Debt(
  id: 1,
  lender: 'Example Bank',
  type: DebtType.bankLoan,
  balanceMinor: balance,
  minimumPaymentMinor: minimum,
  nextDue: next,
  currency: currency,
);

Debt _family({
  List<DebtInstalment> instalments = const [],
  List<DebtPayment> payments = const [],
  int balance = 3000000,
}) => Debt(
  id: 2,
  lender: 'Example Relative',
  type: DebtType.family,
  balanceMinor: balance,
  instalments: instalments,
  payments: payments,
);

List<(String, CalendarDate, int, bool)> _due(
  List<Debt> debts, {
  Set<int> covered = const {},
}) => [
  for (final b in debtInstalmentsDue(
    debts,
    today: _today,
    horizon: _horizon,
    coveredDebtIds: covered,
  ))
    (b.name, b.due, b.amountMinor, b.amountKnown),
];

void main() {
  test('minimum 5,000 due on the 15th is set aside', () {
    expect(_due([_bankLoan(next: NextDue(date: CalendarDate(2026, 12, 15)))]), [
      ('Example Bank', CalendarDate(2026, 12, 15), 500000, true),
    ]);
  });

  test('a Plan bill naming the debt covers it: not set aside twice', () {
    expect(
      _due(
        [_bankLoan(next: NextDue(date: CalendarDate(2026, 12, 15)))],
        covered: {1},
      ),
      isEmpty,
    );
  });

  test('due after the next money, or already repaid: nothing', () {
    expect(
      _due([_bankLoan(next: NextDue(date: CalendarDate(2026, 12, 28)))]),
      isEmpty,
    );
    expect(
      _due([
        _bankLoan(
          next: NextDue(date: CalendarDate(2026, 12, 5), paidSince: true),
        ),
      ]),
      isEmpty,
    );
  });

  test('a missed instalment is still owed and set aside today', () {
    expect(_due([_bankLoan(next: NextDue(date: CalendarDate(2026, 12, 5)))]), [
      ('Example Bank', _today, 500000, true),
    ]);
  });

  test('no minimum recorded: listed with the amount not known, not 0', () {
    expect(
      _due([
        _bankLoan(minimum: 0, next: NextDue(date: CalendarDate(2026, 12, 15))),
      ]),
      [('Example Bank', CalendarDate(2026, 12, 15), 0, false)],
    );
  });

  test('never more than the balance', () {
    expect(
      _due([
        _bankLoan(
          balance: 200000,
          next: NextDue(date: CalendarDate(2026, 12, 15)),
        ),
      ]),
      [('Example Bank', CalendarDate(2026, 12, 15), 200000, true)],
    );
  });

  test('Fuliza and overdrafts: already off On hand, nothing', () {
    for (final type in [DebtType.fuliza, DebtType.overdraft]) {
      expect(
        debtInstalmentsDue(
          [
            Debt(
              id: 3,
              lender: 'Example',
              type: type,
              balanceMinor: 100000,
              minimumPaymentMinor: 100000,
              nextDue: NextDue(date: CalendarDate(2026, 12, 15)),
            ),
          ],
          today: _today,
          horizon: _horizon,
        ),
        isEmpty,
      );
    }
  });

  test('another currency or paid off: nothing', () {
    expect(
      _due([
        _bankLoan(
          currency: 'USD',
          next: NextDue(date: CalendarDate(2026, 12, 15)),
        ),
        _bankLoan(balance: 0, next: NextDue(date: CalendarDate(2026, 12, 15))),
      ]),
      isEmpty,
    );
  });

  group('agreed instalments', () {
    final schedule = [
      DebtInstalment(dueDate: CalendarDate(2026, 11, 20), amountMinor: 1000000),
      DebtInstalment(dueDate: CalendarDate(2026, 12, 20), amountMinor: 1000000),
      DebtInstalment(dueDate: CalendarDate(2027, 1, 20), amountMinor: 1000000),
    ];

    test('the one due before the next money is set aside', () {
      expect(_due([_family(instalments: schedule)]), [
        ('Example Relative', CalendarDate(2026, 12, 20), 1000000, true),
      ]);
    });

    test('repaid early since the last one: counts towards it', () {
      expect(
        _due([
          _family(
            instalments: schedule,
            payments: [(date: CalendarDate(2026, 12, 2), amountMinor: 400000)],
          ),
        ]),
        [('Example Relative', CalendarDate(2026, 12, 20), 600000, true)],
      );
      expect(
        _due([
          _family(
            instalments: schedule,
            payments: [(date: CalendarDate(2026, 12, 2), amountMinor: 1000000)],
          ),
        ]),
        isEmpty,
      );
    });

    test('a payment for the last instalment does not count again', () {
      expect(
        _due([
          _family(
            instalments: schedule,
            payments: [
              (date: CalendarDate(2026, 11, 19), amountMinor: 1000000),
            ],
          ),
        ]),
        [('Example Relative', CalendarDate(2026, 12, 20), 1000000, true)],
      );
    });
  });
}
