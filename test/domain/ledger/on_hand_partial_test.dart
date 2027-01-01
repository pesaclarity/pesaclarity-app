// HX-30, D-30: On hand stayed "known" while it left out an account with no
// exchange rate, so Safe to spend and Until next money worked a figure
// from part of the money as if it were the whole. On hand now says it is
// partial, and Until next money gives no daily amount from it. Synthetic
// data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/domain/budget/until_next_money.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/journal_reads.dart';
import '../fixtures.dart';

void main() {
  final opened = eat(2026, 11, 1, 0);
  final mpesa = AccountOpening(
    id: 1,
    type: AccountType.mpesa,
    openingBalanceMinor: kes(5000),
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  );
  final usd = AccountOpening(
    id: 2,
    type: AccountType.bank,
    openingBalanceMinor: 100000,
    openingDate: opened,
    currency: 'USD',
    openingSource: BalanceSource.userSet,
  );
  OnHand onHandOf({CurrencyConverter? converter}) => OnHand.at(
    [mpesa, usd],
    const [],
    balances: journalOf([mpesa, usd], const []),
    today: CalendarDate(2026, 11, 20),
    rainyDayMinor: 0,
    converter: converter,
  );

  test('an account with no rate makes On hand partial, not complete', () {
    final onHand = onHandOf();
    expect(onHand.known, isTrue);
    expect(onHand.partial, isTrue);
    expect(onHand.complete, isFalse);
  });

  test('with a rate On hand is complete', () {
    final onHand = onHandOf(
      converter: const CurrencyConverter(
        base: 'KES',
        ownRates: {'USD': 1 / 129},
      ),
    );
    expect(onHand.partial, isFalse);
    expect(onHand.complete, isTrue);
  });

  test('an unknown balance is neither partial nor complete', () {
    const onHand = OnHand(
      byAccount: {},
      rainyDayMinor: 0,
      fulizaOwedMinor: 0,
      unknownAccountIds: {3},
      leftOutAccountIds: {2},
    );
    expect(onHand.known, isFalse);
    expect(onHand.partial, isFalse);
    expect(onHand.complete, isFalse);
  });

  UntilNextMoney plan({List<LeftOutAccount> withoutRate = const []}) =>
      UntilNextMoney.calculate(
        today: CalendarDate(2026, 11, 20),
        basis: NextMoneyBasis.rhythm,
        onHandAtStartMinor: kes(5000),
        billsMinor: 0,
        spentTodayMinor: 0,
        paceMinor: kes(200),
        usualTodayMinor: kes(200),
        historyDays: 60,
        nextMoney: CalendarDate(2026, 11, 30),
        withoutRate: withoutRate,
      );

  test('Until next money gives no daily amount from a partial On hand', () {
    expect(plan().dailyMinor, greaterThan(0));
    expect(plan().noFigure, isFalse);
    const dollars = LeftOutAccount(
      id: 2,
      name: 'Dollar account',
      currency: 'USD',
    );
    final withheld = plan(withoutRate: const [dollars]);
    expect(withheld.noFigure, isTrue);
    expect(withheld.dailyMinor, 0);
    expect(withheld.leftTodayMinor, 0);
    expect(withheld.withoutRate, [dollars]);
    // The part is still On hand's figure, shown with what it leaves out.
    expect(withheld.onHandMinor, kes(5000));
    expect(withheld.balanceUnknown, isFalse);
  });
}
