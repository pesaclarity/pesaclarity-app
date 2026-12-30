// Audit P4/P5, as the owner's rules allow (20 Dec 2026) and decision D-9
// (28 Dec 2026): Fuliza owed worked out from balances alone never counts,
// and charges come only from evidence. So with draw notices lost the
// journal cannot know every draw, and the reviewer's exact owed and
// charges would have to be made up. What it must do instead: keep the
// wallet exact, never make up a charge or a debt, and leave each lost
// draw as an explicit item, the money that appeared on the payment it
// paid for, in Not yet sorted. Synthetic data.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/enums.dart';

import '../../helpers/fuliza_audit.dart';
import '../../helpers/fuliza_rules.dart';
import '../../helpers/fuliza_simulator.dart';

/// Not yet sorted from each balance difference, by the message it is on
/// (credit negative: money appeared).
Map<int, int> _items(List<JournalEntry> j) => {
  for (final e in j)
    if (e.source == JournalSource.balanceDifference)
      e.sourceId: e.lines
          .where((l) => l.account == BookAccount.notYetSorted)
          .fold(0, (s, l) => s + l.amountMinor),
};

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
    final items = _items(j);
    final appeared = {
      for (final MapEntry(:key, :value) in items.entries)
        if (value < 0) key: -value,
    };
    final byId = {for (final m in sim.msgs) m.id: m};
    // Money that vanished is only ever money in that M-Pesa kept, with no
    // message saying it repaid Fuliza, and never more than came in.
    final vanished = [
      for (final MapEntry(:key, :value) in items.entries)
        if (value > 0 &&
            (repaymentMessages ||
                byId[key]!.direction != TransactionDirection.inflow ||
                value > byId[key]!.amountMinor))
          key,
    ];
    if (wallet != sim.truth.wallet ||
        owed < 0 ||
        owed > sim.truth.owed ||
        charges < 0 ||
        charges > sim.truth.fees ||
        !_sameMap(appeared, sim.truth.lostDraws) ||
        vanished.isNotEmpty ||
        openingOf(j) != 0) {
      failures.add(
        'seed $s: wallet $wallet/${sim.truth.wallet} owed '
        '$owed/${sim.truth.owed} charges $charges/${sim.truth.fees} '
        'appeared $appeared/${sim.truth.lostDraws} vanished $vanished',
      );
    }
  }
  expect(failures, isEmpty, reason: failures.take(8).join('\n'));
}

bool _sameMap(Map<int, int> a, Map<int, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

void main() {
  test(
    'P4: lost draw notices never make up charges or debt; each lost '
    'draw is an item on the payment it paid for',
    () => _never(true),
  );

  test('P5: nor with no repayment messages either', () => _never(false));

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
