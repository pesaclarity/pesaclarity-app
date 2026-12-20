// E6: money into an outside savings product (filed under Savings) debits
// the Savings asset, but money taken back out of it (also filed under
// Savings) credits Money in transit instead, so the Savings asset never
// comes down and transit never clears.
// E7: a tax refund filed under Tax counts as income instead of reducing
// tax paid. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/domain/fixtures.dart';

void main() {
  final opened = eat(2026, 10, 1, 0);
  final mpesa = AccountOpening(
    id: 1,
    type: AccountType.mpesa,
    openingBalanceMinor: kes(50000),
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  );
  const savingsCat = 10;
  const taxCat = 11;
  final categories = {
    savingsCat: (key: 'savings', type: CategoryType.savings),
    taxCat: (key: 'tax', type: CategoryType.tax),
  };

  test('E6: a withdrawal from outside savings lowers the Savings asset', () {
    final history = [
      // Paid 10,000 to an outside savings product, filed under Savings.
      entry(
        at: eat(2026, 10, 5),
        amount: kes(10000),
        kind: TransactionKind.paybill,
        categoryId: savingsCat,
        categoryType: CategoryType.savings,
        inPersonalSpace: true,
      ),
      // Took all 10,000 back, also filed under Savings.
      inflow(
        at: eat(2026, 10, 25),
        amount: kes(10000),
        categoryId: savingsCat,
        categoryType: CategoryType.savings,
        inPersonalSpace: true,
      ),
    ];
    final journal = JournalBalances.ofRecords(
      [mpesa],
      history,
      categories: categories,
    );
    final savings = journal.balanceOf(BookAccount.savings, currency: 'KES');
    final transit = journal.balanceOf(
      BookAccount.ownTransfers,
      currency: 'KES',
    );
    expect(
      (savings, transit),
      (0, 0),
      reason:
          'Savings asset ${savings / 100}, Money in transit '
          '${transit / 100} after putting in and taking out the same 10,000',
    );
  });

  test('E7: a KRA refund filed under Tax lowers tax paid, not income', () {
    final history = [
      entry(
        at: eat(2026, 11, 3),
        amount: kes(10000),
        kind: TransactionKind.paybill,
        categoryId: taxCat,
        categoryType: CategoryType.tax,
        inPersonalSpace: true,
      ),
      inflow(
        at: eat(2026, 11, 20),
        amount: kes(3000),
        kind: TransactionKind.bank,
        categoryId: taxCat,
        categoryType: CategoryType.tax,
        inPersonalSpace: true,
      ),
    ];
    final month = YearMonth(2026, 11);
    final role = LedgerTotals.of(
      history,
      from: month.startInstant,
      to: month.endInstant,
    );
    final posted = LedgerTotals.of(
      history,
      from: month.startInstant,
      to: month.endInstant,
      journal: JournalBalances.ofRecords(
        [mpesa],
        history,
        categories: categories,
      ),
    );
    final seen = [
      for (final (name, t) in [('role path', role), ('journal path', posted)])
        '$name: income ${t.incomeMinor / 100}, tax ${t.taxMinor / 100}',
    ].join('; ');
    expect(
      [
        (role.incomeMinor, role.taxMinor),
        (posted.incomeMinor, posted.taxMinor),
      ],
      [(0, kes(7000)), (0, kes(7000))],
      reason: seen,
    );
  });
}
