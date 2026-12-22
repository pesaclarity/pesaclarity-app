// Step 12a: net worth counts every currency at a rate, or says what it
// leaves out (E4, E12), and counts money saved outside the tracked
// accounts (E8). Moved from test_audit/e4_net_worth_test.dart,
// e8_net_worth_saving_test.dart and e12_debt_currency_test.dart. The E4
// repros gain the inputs the old NetWorth had no way to take (the entries,
// and a rate); their expectations are unchanged. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/debt_progress.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';

import '../../helpers/journal_reads.dart';
import '../fixtures.dart';

/// 1 USD = 129 KES: how much USD one shilling buys.
const usdAt129 = CurrencyConverter(base: 'KES', ownRates: {'USD': 1 / 129});

void main() {
  group('E4', () {
    final opened = eat(2026, 10, 1, 0);
    final now = eat(2026, 11, 20);

    test('a bank with an unknown opening does not lower net worth by its '
        'spending (PF-06)', () {
      final mpesa = AccountOpening(
        id: 1,
        type: AccountType.mpesa,
        openingBalanceMinor: kes(10000),
        openingDate: opened,
        openingSource: BalanceSource.userSet,
      );
      // Bank: messages carry no balance and nobody set one.
      final bank = AccountOpening(
        id: 2,
        type: AccountType.bank,
        openingBalanceMinor: 0,
        openingDate: opened,
        openingSource: BalanceSource.unknown,
      );
      final entries = [
        entry(at: eat(2026, 10, 5), amount: kes(30000), accountId: 2),
      ];
      final accounts = [mpesa, bank];
      final nw = NetWorth.at(
        now: now,
        accounts: accounts,
        balances: journalOf(accounts, entries),
        // The entries show nothing anchors the bank (input added in step 12).
        entries: entries,
        debtsOwedMinor: 0,
        debtsRepaidThisMonthMinor: 0,
        debtsTakenThisMonthMinor: 0,
        lentOutstandingMinor: 0,
        lentOutstandingAtMonthStartMinor: 0,
      );
      expect(
        nw.valueMinor,
        isNot(kes(10000 - 30000)),
        reason:
            'net worth shows ${nw.valueMinor / 100}: the unknown bank '
            'reads as 30,000 below zero',
      );
    });

    test('a USD savings account is not silently dropped (PF-07)', () {
      final mpesa = AccountOpening(
        id: 1,
        type: AccountType.mpesa,
        openingBalanceMinor: kes(10000),
        openingDate: opened,
        openingSource: BalanceSource.userSet,
      );
      final usd = AccountOpening(
        id: 2,
        type: AccountType.moneyMarket,
        openingBalanceMinor: 500000, // USD 5,000.00
        openingDate: opened,
        currency: 'USD',
        openingSource: BalanceSource.userSet,
      );
      final accounts = [mpesa, usd];
      final nw = NetWorth.at(
        now: now,
        accounts: accounts,
        balances: journalOf(accounts, const []),
        // A rate to count it by (input added in step 12): 1 USD = 129 KES.
        converter: usdAt129,
        debtsOwedMinor: 0,
        debtsRepaidThisMonthMinor: 0,
        debtsTakenThisMonthMinor: 0,
        lentOutstandingMinor: 0,
        lentOutstandingAtMonthStartMinor: 0,
      );
      expect(
        nw.valueMinor,
        greaterThan(kes(10000)),
        reason: 'USD 5,000 contributes nothing: ${nw.valueMinor / 100}',
      );
    });
  });

  group('E8', () {
    test('saving 10,000 into an outside savings product leaves net worth '
        'unchanged', () {
      final mpesa = AccountOpening(
        id: 1,
        type: AccountType.mpesa,
        openingBalanceMinor: kes(50000),
        openingDate: eat(2026, 10, 1, 0),
        openingSource: BalanceSource.userSet,
      );
      final history = [
        entry(
          at: eat(2026, 11, 5),
          amount: kes(10000),
          kind: TransactionKind.paybill,
          categoryId: 10,
          categoryType: CategoryType.savings,
          inPersonalSpace: true,
        ),
      ];
      final journal = JournalBalances.ofRecords(
        [mpesa],
        history,
        categories: {10: (key: 'savings', type: CategoryType.savings)},
      );
      expect(
        journal.balanceOf(BookAccount.savings, currency: 'KES'),
        kes(10000),
      );
      final nw = NetWorth.at(
        now: eat(2026, 11, 20),
        accounts: [mpesa],
        balances: journal,
        debtsOwedMinor: 0,
        debtsRepaidThisMonthMinor: 0,
        debtsTakenThisMonthMinor: 0,
        lentOutstandingMinor: 0,
        lentOutstandingAtMonthStartMinor: 0,
      );
      expect(
        (nw.valueMinor, nw.changeThisMonthMinor),
        (kes(50000), 0),
        reason:
            'net worth ${nw.valueMinor / 100}, change this month '
            '${nw.changeThisMonthMinor / 100}',
      );
    });
  });

  group('E12', () {
    test('a USD loan is not subtracted from KES net worth as shillings', () {
      final progress = DebtProgress.of([
        Debt(
          id: 1,
          lender: 'Bank KES',
          type: DebtType.bankLoan,
          balanceMinor: kes(10000),
        ),
        // USD 2,000.00 = 200,000 cents.
        Debt(
          id: 2,
          lender: 'Bank USD',
          type: DebtType.bankLoan,
          balanceMinor: 200000,
          currency: 'USD',
        ),
      ], const {});
      expect(
        progress.remainingMinor,
        isNot(kes(10000) + 200000),
        reason:
            'KES 10,000 + USD 2,000 summed as KES '
            '${progress.remainingMinor / 100}',
      );
    });
  });

  group('step 12a guards', () {
    final opened = eat(2026, 10, 1, 0);
    final now = eat(2026, 11, 20);
    final mpesa = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(10000),
      openingDate: opened,
      openingSource: BalanceSource.userSet,
    );
    final usd = AccountOpening(
      id: 2,
      type: AccountType.moneyMarket,
      openingBalanceMinor: 500000,
      openingDate: opened,
      currency: 'USD',
      openingSource: BalanceSource.userSet,
    );
    NetWorth of(
      List<AccountOpening> accounts, {
      CurrencyConverter? converter,
      Map<String, int> debtsElsewhere = const {},
      Map<String, int> repaidElsewhere = const {},
    }) => NetWorth.at(
      now: now,
      accounts: accounts,
      balances: journalOf(accounts, const []),
      converter: converter,
      debtsOwedElsewhere: debtsElsewhere,
      debtsRepaidThisMonthElsewhere: repaidElsewhere,
      debtsOwedMinor: 0,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );

    test('an account with no rate is left out and named, not added as '
        'shillings', () {
      final nw = of([mpesa, usd]);
      expect(nw.valueMinor, kes(10000));
      expect(nw.leftOutAccountIds, {2});
      expect(nw.isComplete, isFalse);
    });

    test('at a rate it counts at its value, and nothing is left out', () {
      final nw = of([mpesa, usd], converter: usdAt129);
      expect(nw.valueMinor, kes(10000) + 5000 * 129 * 100);
      expect(nw.isComplete, isTrue);
      expect(nw.changeThisMonthMinor, 0);
    });

    test('a debt in another currency counts at a rate, or is named', () {
      final at = of([mpesa], converter: usdAt129, debtsElsewhere: {'USD': 100});
      expect(at.debtsMinor, 129 * 100);
      final none = of([mpesa], debtsElsewhere: {'USD': 100});
      expect(none.debtsMinor, 0);
      expect(none.leftOutDebtCurrencies, {'USD'});
    });

    test('repaying a debt in another currency is no change in net worth '
        'by itself', () {
      // USD 1 owed now; USD 1 repaid this month, so USD 2 at the start.
      final nw = of(
        [mpesa],
        converter: usdAt129,
        debtsElsewhere: {'USD': 100},
        repaidElsewhere: {'USD': 100},
      );
      expect(nw.startOfMonthMinor, kes(10000) - 2 * 129 * 100);
    });

    test('debts in another currency are kept apart in DebtProgress', () {
      final progress = DebtProgress.of([
        Debt(id: 1, lender: 'A', type: DebtType.bankLoan, balanceMinor: 100),
        Debt(
          id: 2,
          lender: 'B',
          type: DebtType.bankLoan,
          balanceMinor: 200,
          currency: 'USD',
        ),
        Debt(
          id: 3,
          lender: 'C',
          type: DebtType.bankLoan,
          balanceMinor: 0,
          currency: 'USD',
        ),
      ], const {});
      expect(progress.remainingMinor, 100);
      expect(progress.remainingElsewhere, {'USD': 200});
      expect(progress.allCleared, isFalse);
    });
  });
}
