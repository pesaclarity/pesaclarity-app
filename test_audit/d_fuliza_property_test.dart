// Audit D: property test. A tiny M-Pesa + Fuliza simulator (no daily
// charges; 1% access fee as the repo's own terms state) produces the
// messages a phone would receive; the app's journal must agree with the
// simulator's independently kept wallet, Fuliza owed and charges.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import 'audit_helpers.dart';

class Truth {
  int wallet = 0;
  int owed = 0;
  int fees = 0;
}

int accessFee(int drawn) => (drawn * 100 + 5000) ~/ 10000;

/// One random day-spread sequence. [repaymentMessages]: M-Pesa also sends
/// "used to repay Fuliza" after money in that repaid it. [drawFirst]: the
/// draw notice is stamped a few seconds before the payment (clock skew).
({List<LedgerEntry> msgs, Truth truth}) simulate(
  Random rnd, {
  required bool repaymentMessages,
  bool drawFirst = false,
  bool dropNotices = false,
  int events = 12,
}) {
  final t = Truth();
  final out = <LedgerEntry>[];
  var id = 1;
  var at = eat(2026, 10, 2, 8);
  // A known start: the first message reports a balance with money in it.
  t.wallet = kes(100);
  out.add(
    msg(
      id++,
      at,
      kes(100),
      into: true,
      kind: TransactionKind.received,
      balance: t.wallet,
    ),
  );
  for (var i = 0; i < events; i++) {
    at = at.add(
      Duration(
        minutes: rnd.nextInt(10) < 3
            ? 1 + rnd.nextInt(9)
            : 15 + rnd.nextInt(600),
      ),
    );
    if (rnd.nextBool()) {
      final x = kes(50 + rnd.nextInt(3000));
      final repay = min(t.owed, x);
      t.owed -= repay;
      t.wallet += x - repay;
      out.add(
        msg(
          id++,
          at,
          x,
          into: true,
          kind: TransactionKind.received,
          balance: t.wallet,
        ),
      );
      if (repay > 0 && repaymentMessages) {
        out.add(
          msg(
            id++,
            at.add(const Duration(seconds: 5)),
            repay,
            kind: TransactionKind.fulizaRepayment,
            balance: t.wallet,
            owed: t.owed,
          ),
        );
      }
    } else {
      final y = kes(20 + rnd.nextInt(2500));
      if (t.wallet >= y) {
        t.wallet -= y;
        out.add(msg(id++, at, y, balance: t.wallet));
      } else {
        final drawn = y - t.wallet;
        final fee = accessFee(drawn);
        t.wallet = 0;
        t.owed += drawn + fee;
        t.fees += fee;
        final noticeAt = at.add(
          Duration(seconds: drawFirst ? -(1 + rnd.nextInt(30)) : 20),
        );
        out.add(msg(id++, at, y, balance: 0));
        if (!(dropNotices && rnd.nextBool())) {
          out.add(draw(id++, noticeAt, drawn, fee, owed: t.owed));
        } else {
          id++;
        }
      }
    }
  }
  return (msgs: out, truth: t);
}

void check(
  int seeds, {
  required bool repaymentMessages,
  bool drawFirst = false,
  bool dropNotices = false,
}) {
  final failures = <String>[];
  for (var s = 0; s < seeds; s++) {
    final sim = simulate(
      Random(s),
      repaymentMessages: repaymentMessages,
      drawFirst: drawFirst,
      dropNotices: dropNotices,
    );
    final j = journal(sim.msgs);
    final wallet = posted(j, const BookAccount.money(1));
    const truthOpening = 0;
    final owed = owedIn(j);
    final charges = chargesIn(j);
    if (wallet != sim.truth.wallet ||
        owed != sim.truth.owed ||
        charges != sim.truth.fees ||
        openingOf(j) != truthOpening ||
        gapsPosted(j) != 0) {
      failures.add(
        'seed $s: wallet $wallet/${sim.truth.wallet} owed '
        '$owed/${sim.truth.owed} charges $charges/${sim.truth.fees} '
        'opening ${openingOf(j)} gaps ${gapsPosted(j)}',
      );
    }
  }
  expect(failures, isEmpty, reason: failures.take(8).join('\n'));
}

void main() {
  test('P1 every message, notices after payments', () {
    check(300, repaymentMessages: true);
  });
  test('P2 no repayment messages (M-Pesa balance only)', () {
    check(300, repaymentMessages: false);
  });
  test('P4 half the draw notices lost (balances still printed)', () {
    check(300, repaymentMessages: true, dropNotices: true);
  });
  test('P5 lost draw notices and no repayment messages', () {
    check(300, repaymentMessages: false, dropNotices: true);
  });
  test('P3 every message, draw notice stamped seconds before its payment', () {
    check(300, repaymentMessages: true, drawFirst: true);
  });
}
