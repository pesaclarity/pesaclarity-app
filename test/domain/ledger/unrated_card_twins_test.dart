// Phase 2, L-9: a card payment left in another currency, with no rate for
// its day, and a debit near it on the same account are asked about as one
// payment; their amounts cannot be compared. Made-up amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/ledger/message_twins.dart';

import '../fixtures.dart';

void main() {
  const accounts = {1: 'KES', 2: 'KES'};
  final card = entry(
    at: eat(2026, 12, 9, 21, 4),
    amount: 1549,
    currency: 'USD',
  );
  bool none(int a, int b) => false;

  test('a card payment with no rate and a debit two minutes on are one '
      'pair', () {
    final debit = entry(at: eat(2026, 12, 9, 21, 6), amount: 205000);
    final pairs = unratedCardPairs(
      [card, debit],
      accountCurrency: accounts,
      answered: none,
    );
    expect(pairs, hasLength(1));
    expect((pairs.single.card.id, pairs.single.debit.id), (card.id, debit.id));
  });

  test('a debit past the window, on another account or money in is not '
      'asked about', () {
    final late = entry(at: eat(2026, 12, 9, 21, 30), amount: 205000);
    final elsewhere = entry(
      at: eat(2026, 12, 9, 21, 5),
      amount: 205000,
      accountId: 2,
    );
    final money = inflow(at: eat(2026, 12, 9, 21, 5), amount: 205000);
    expect(
      unratedCardPairs(
        [card, late, elsewhere, money],
        accountCurrency: accounts,
        answered: none,
      ),
      isEmpty,
    );
  });

  test('the nearest debit is asked about, once, and a pair kept as two is '
      'not asked again', () {
    final near = entry(at: eat(2026, 12, 9, 21, 5), amount: 205000);
    final far = entry(at: eat(2026, 12, 9, 21, 15), amount: 99000);
    final pairs = unratedCardPairs(
      [far, card, near],
      accountCurrency: accounts,
      answered: none,
    );
    expect(pairs.single.debit.id, near.id);

    final next = unratedCardPairs(
      [far, card, near],
      accountCurrency: accounts,
      answered: (a, b) => {a, b}.containsAll({card.id, near.id}),
    );
    expect(next.single.debit.id, far.id);
  });

  test('two card payments never share one debit', () {
    final second = entry(
      at: eat(2026, 12, 9, 21, 7),
      amount: 999,
      currency: 'USD',
    );
    final debit = entry(at: eat(2026, 12, 9, 21, 6), amount: 205000);
    final pairs = unratedCardPairs(
      [card, second, debit],
      accountCurrency: accounts,
      answered: none,
    );
    expect(pairs, hasLength(1));
  });

  test('an own move is never one side, and an account not known is '
      'skipped', () {
    final moved = entry(
      at: eat(2026, 12, 9, 21, 5),
      amount: 205000,
      transferPairId: 99,
    );
    expect(
      unratedCardPairs(
        [card, moved],
        accountCurrency: accounts,
        answered: none,
      ),
      isEmpty,
    );
    final debit = entry(at: eat(2026, 12, 9, 21, 5), amount: 205000);
    expect(
      unratedCardPairs(
        [card, debit],
        accountCurrency: const {2: 'KES'},
        answered: none,
      ),
      isEmpty,
    );
  });
}
