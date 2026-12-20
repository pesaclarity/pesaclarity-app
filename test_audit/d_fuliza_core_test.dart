// Audit D: Fuliza defects. Each test asserts the CORRECT behaviour, so a
// failure proves the defect. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';

import '../test/helpers/fuliza_audit.dart';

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
    // Step 11 (20 Dec 2026): no draw or fee is made up any more, and the
    // 140 is a gap. It posts as -140: the wallet paid 140 more than it
    // held, so 140 came from somewhere unrecorded (a credit to Not yet
    // sorted, as the journal signs money in). This expects +140; the sign
    // is for the owner to confirm before the test moves.
    test('the unexplained 140 stays visible (Not yet sorted) until '
        'confirmed', () {
      final j = journal(entries);
      // Money vanished: a debit gap of 140 (or an explicit, flagged
      // inference awaiting confirmation).
      expect(gapsPosted(j), kes(140));
    });
  });
}
