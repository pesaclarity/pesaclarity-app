// Audit D8: a payment the wallet could not cover is not made a Fuliza
// draw without a Fuliza message. Moved from test_audit/d_fuliza_core_test.dart
// once fixed; the gap's sign corrected as the owner confirmed. Synthetic
// data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  group('D8 a payment the wallet could not cover becomes a Fuliza draw', () {
    // Wallet 140 (reported). A 280 payment reports 0. No Fuliza message.
    // The walk invents a draw of 140 and a 1.40 access fee. The same
    // balances are also what a missing 140 money-in, or a misread amount,
    // would show; nothing confirms Fuliza.
    final entries = [
      msg(
        1,
        eat(2026, 10, 16, 9),
        kes(140),
        into: true,
        kind: TransactionKind.received,
        balance: kes(140),
      ),
      msg(2, eat(2026, 10, 16, 10), kes(280), balance: 0),
    ];
    test('no access fee is recognised without a Fuliza message', () {
      final j = journal(entries);
      expect(
        chargesIn(j),
        0,
        reason: 'a 1.40 access fee was invented from the assumed 1% tariff',
      );
    });
    // The repro expected +140. The wallet paid 140 more than it held, so
    // 140 came from somewhere unrecorded: the journal posts that as -140,
    // a credit to Not yet sorted, as it signs money in. The owner
    // confirmed the sign (21 Dec 2026); the expectation is corrected.
    test('the unexplained 140 stays visible (Not yet sorted) until '
        'confirmed', () {
      final j = journal(entries);
      // Money vanished: a debit gap of 140 (or an explicit, flagged
      // inference awaiting confirmation).
      expect(gapsPosted(j), -kes(140));
    });
  });
}
