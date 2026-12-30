// Audit B: property tests over random bank-account histories with an
// independently computed true position. Synthetic data only.
//
// The generator keeps a TRUE ledger (every movement that really happened)
// and an APP ledger (what the app was told: some movements are missing,
// as with an SMS that never arrived). Reported balances are the TRUE
// running balance. The journal must then:
//  P1 balance every entry, and end at the true balance (it trusts the bank);
//  P2 keep the typed opening, putting what is missing before the first
//     reported balance into an unexplained difference, never into the
//     opening;
//  P3 post one unexplained difference per segment whose missing movements
//     do not net to zero, of exactly that net;
//  P4 agree with the balance check: same number of gaps.
//
// Moved from test_audit (T-1, D-9, 29 Dec 2026). Two expectations there
// were the test's own, not the app's, and are changed:
//  - P3b, a control, left out the segment before the first balance, so it
//    failed whenever P3 passed with that segment missing money. It now
//    leaves out that segment's difference too.
//  - P4 asked for the same number of gaps, but the balance check treats a
//    difference of at most one unit as rounding in fees and charges, and
//    names such differences once they add up to more than a unit in a
//    month (B3, audit 19). It now asks that every difference over a unit
//    is a gap of exactly that amount, in order, and that each rounding
//    gap is over a unit. What stays under a unit is in Not yet sorted, as
//    the books keep it.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

const bank = 7;

class Scenario {
  Scenario(this.opening, this.app, this.trueEnd, this.segments);
  final int opening;
  final List<LedgerEntry> app;
  final int trueEnd;

  /// Net missing per segment ending at a checkpoint (first segment is from
  /// the opening to the first checkpoint).
  final List<int> segments;
}

Scenario generate(int seed) {
  final r = Random(seed);
  final start = DateTime.utc(2026, 9);
  final opening = r.nextInt(50000) * 100;
  var trueBal = opening;
  var t = start;
  final app = <LedgerEntry>[];
  final segments = <int>[];
  var missingHere = 0;
  for (var id = 1; id <= 40; id++) {
    t = t.add(Duration(hours: 1 + r.nextInt(30)));
    final inflow = r.nextInt(3) == 0;
    // Mostly whole shillings, sometimes cents (fees, interest).
    final amount = r.nextInt(8) == 0
        ? 1 + r.nextInt(99)
        : (1 + r.nextInt(5000)) * 100;
    final fee = !inflow && r.nextInt(4) == 0 ? (1 + r.nextInt(50)) * 100 : 0;
    trueBal += inflow ? amount : -(amount + fee);
    final missing = r.nextInt(7) == 0;
    final reported = !missing && r.nextInt(3) == 0;
    if (missing) {
      missingHere += inflow ? amount : -(amount + fee);
      continue;
    }
    app.add(
      LedgerEntry(
        id: id,
        accountId: bank,
        occurredAt: t,
        amountMinor: amount,
        direction: inflow
            ? TransactionDirection.inflow
            : TransactionDirection.outflow,
        kind: inflow ? TransactionKind.received : TransactionKind.paybill,
        feeMinor: fee,
        balanceAfterMinor: reported ? trueBal : null,
      ),
    );
    if (reported) {
      segments.add(missingHere);
      missingHere = 0;
    }
  }
  // Leave the run with a final reported balance so the end is known.
  t = t.add(const Duration(hours: 1));
  trueBal -= 100;
  app.add(
    LedgerEntry(
      id: 99,
      accountId: bank,
      occurredAt: t,
      amountMinor: 100,
      direction: TransactionDirection.outflow,
      kind: TransactionKind.paybill,
      balanceAfterMinor: trueBal,
    ),
  );
  segments.add(missingHere);
  return Scenario(opening, app, trueBal, segments);
}

void main() {
  const seeds = 300;
  final fails = <String, List<int>>{
    'P1': [],
    'P2': [],
    'P3': [],
    'P3b': [],
    'P4': [],
  };
  for (var seed = 1; seed <= seeds; seed++) {
    final s = generate(seed);
    final account = AccountOpening(
      id: bank,
      type: AccountType.bank,
      openingBalanceMinor: s.opening,
      openingDate: DateTime.utc(2026, 9),
      openingSource: BalanceSource.userSet,
    );
    final journal = postJournal(
      accounts: [account],
      history: s.app,
      categories: const {},
    );
    const money = BookAccount.money(bank);
    // P1
    final allBalanced = journal.every((e) => e.isBalanced);
    final end = journalBalance(journal, money, currency: 'KES');
    if (!allBalanced || end != s.trueEnd) fails['P1']!.add(seed);
    // P2
    final opening = journal
        .singleWhere((e) => e.source == JournalSource.opening)
        .lines
        .where((l) => l.account == money)
        .fold(0, (a, l) => a + l.amountMinor);
    if (opening != s.opening) fails['P2']!.add(seed);
    // P3
    final diffs = [
      for (final e in journal)
        if (e.source == JournalSource.balanceDifference)
          e.lines
              .where((l) => l.account == money)
              .fold(0, (a, l) => a + l.amountMinor),
    ];
    final expected = [
      for (final m in s.segments)
        if (m != 0) m,
    ];
    if (diffs.join(',') != expected.join(',')) fails['P3']!.add(seed);
    // P3b: the same, leaving out the segment before the first balance.
    final later = [
      for (final m in s.segments.skip(1))
        if (m != 0) m,
    ];
    final afterFirst = diffs.skip(s.segments.first != 0 ? 1 : 0);
    if (afterFirst.join(',') != later.join(',')) fails['P3b']!.add(seed);
    // P4
    final check = checkAccount(account, s.app);
    final unit = claimToleranceMinor('KES');
    bool rounding(BalanceGap g) =>
        g.hints.any((h) => h.cause == GapCause.rounding);
    final found = [
      for (final g in check.gaps)
        if (!rounding(g)) g.reportedMinor - g.expectedMinor,
    ];
    final over = [
      for (final d in diffs)
        if (d.abs() > unit) d,
    ];
    final roundingOver = check.gaps
        .where(rounding)
        .every((g) => (g.reportedMinor - g.expectedMinor).abs() > unit);
    if (found.join(',') != over.join(',') || !roundingOver) {
      fails['P4']!.add(seed);
    }
  }

  test('P1 every entry balances and the journal ends at the true balance', () {
    expect(fails['P1'], isEmpty);
  });
  test('P2 the typed opening is kept (missing history is not absorbed)', () {
    expect(
      fails['P2'],
      isEmpty,
      reason: '${fails['P2']!.length}/$seeds seeds replaced the opening',
    );
  });
  test('P3 one unexplained difference per segment, of exactly the missing '
      'net', () {
    expect(
      fails['P3'],
      isEmpty,
      reason: '${fails['P3']!.length}/$seeds seeds differ',
    );
  });
  test('P3b (control) segments after the first balance post exactly', () {
    expect(fails['P3b'], isEmpty, reason: '${fails['P3b']!.length} differ');
  });
  test('P4 the balance check finds every gap over a unit the journal '
      'posts', () {
    expect(
      fails['P4'],
      isEmpty,
      reason: '${fails['P4']!.length}/$seeds seeds disagree',
    );
  });
}
