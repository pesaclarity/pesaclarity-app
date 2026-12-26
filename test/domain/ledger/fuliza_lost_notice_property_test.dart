// Audit P4/P5, as the owner's rules allow (20 Dec 2026): Fuliza owed
// worked out from balances alone never counts, and charges come only from
// evidence. So with draw notices lost the journal cannot know every draw,
// but it must never make up a charge or a debt: the wallet is exact, and
// Fuliza owed and charges never exceed what really happened. What it
// cannot explain stays in Not yet sorted. Synthetic data.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';

import '../../helpers/fuliza_audit.dart';
import '../../helpers/fuliza_rules.dart';
import '../../helpers/fuliza_simulator.dart';

void _never(bool repaymentMessages) {
  final failures = <String>[];
  for (var s = 0; s < 300; s++) {
    final sim = simulate(
      Random(s),
      repaymentMessages: repaymentMessages,
      dropNotices: true,
    );
    final j = journal(sim.msgs);
    final wallet = posted(j, const BookAccount.money(1));
    final owed = owedIn(j);
    final charges = chargesIn(j);
    if (wallet != sim.truth.wallet ||
        owed < 0 ||
        owed > sim.truth.owed ||
        charges < 0 ||
        charges > sim.truth.fees) {
      failures.add(
        'seed $s: wallet $wallet/${sim.truth.wallet} owed '
        '$owed/${sim.truth.owed} charges $charges/${sim.truth.fees}',
      );
    }
  }
  expect(failures, isEmpty, reason: failures.take(8).join('\n'));
}

void main() {
  test('lost draw notices never make up charges or debt', () => _never(true));

  test('nor with no repayment messages either', () => _never(false));

  test('a lost draw is not daily charges on the next total', () {
    // 42,789 owed; a 178 payment leaves the wallet at 0 and its draw
    // notice (178 + 1.78 fee) never comes; the next draw of 1,890 prints
    // 2,516.57 owed. 179.78 of the jump is the lost draw, not 4.27 of
    // daily charges on the debt before. Under a verified price list, as
    // the 1.78 left over is daily charges only by one (audit D2).
    final j = journal(rules: verifiedTestRules, [
      msg(1, eat(2026, 10, 2, 8), kes(100), into: true, balance: kes(100)),
      msg(2, eat(2026, 10, 2, 17), kes(527.89), balance: 0),
      draw(
        3,
        eat(2026, 10, 2, 17, 0, 20),
        kes(427.89),
        kes(4.28),
        owed: kes(432.17),
      ),
      msg(4, eat(2026, 10, 4, 15, 26), kes(178), balance: 0),
      msg(5, eat(2026, 10, 4, 18, 8), kes(1890), balance: 0),
      draw(
        6,
        eat(2026, 10, 4, 18, 8, 20),
        kes(1890),
        kes(18.90),
        owed: kes(432.17 + 178 + 1.78 + 1890 + 18.90),
      ),
    ]);
    expect(chargesIn(j), kes(4.28 + 1.78 + 18.90));
    expect(owedIn(j), kes(432.17 + 178 + 1.78 + 1890 + 18.90));
    expect(posted(j, const BookAccount.money(1)), 0);
  });
}
