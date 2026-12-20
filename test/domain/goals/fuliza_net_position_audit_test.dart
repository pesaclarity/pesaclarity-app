// Audit D12 (P0.8): "Track Fuliza" off hides Fuliza from view, never from
// net position. Synthetic data only.
//
// The reviewer's repro read heldAt, which also feeds On hand. The owner
// chose to keep On hand following the switch, so the repro reads net
// position (worthAt and NetWorth); its expected -1,010 is unchanged.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';

import '../../helpers/fuliza_audit.dart' as h;

void main() {
  final withMessage = [
    h.msg(1, h.eat(2026, 10, 3, 9), h.kes(1000), balance: 0),
    h.draw(
      2,
      h.eat(2026, 10, 3, 9, 0, 20),
      h.kes(1000),
      h.kes(10),
      owed: h.kes(1010),
    ),
  ];
  final at = h.eat(2026, 10, 4);

  test('"Track Fuliza" off hides a real liability from net position', () {
    final hidden = JournalBalances.ofRecords([
      h.mpesa,
    ], withMessage).withFuliza(shown: false);
    expect(
      hidden.worthAt(h.mpesa, at: at),
      -h.kes(1010),
      reason: 'display may hide Fuliza, net position must not',
    );
    // On hand and Balances follow the switch: M-Pesa at what it reports.
    expect(hidden.heldAt(h.mpesa, at: at), 0);
  });

  test('net worth counts it with the switch off', () {
    final hidden = JournalBalances.ofRecords([
      h.mpesa,
    ], withMessage).withFuliza(shown: false);
    final worth = NetWorth.at(
      now: at,
      accounts: [h.mpesa],
      balances: hidden,
      debtsOwedMinor: 0,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    expect(worth.valueMinor, -h.kes(1010));
  });

  test('with no recent Fuliza message nothing is counted anywhere', () {
    final untracked = JournalBalances.ofRecords([
      h.mpesa,
    ], withMessage).withFuliza(shown: false, counted: false);
    expect(untracked.worthAt(h.mpesa, at: at), 0);
    expect(untracked.heldAt(h.mpesa, at: at), 0);
  });
}
