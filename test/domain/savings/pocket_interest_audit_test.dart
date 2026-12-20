// E1 (fixed): opposing pocket gaps and a first balance never become
// interest income. Moved from test_audit. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/savings/savings_pockets.dart';

import '../fixtures.dart';

PocketFlow _in(DateTime at, int sh) => PocketFlow(at, kes(sh));
PocketReading _typed(DateTime at, int sh) =>
    PocketReading(at: at, balanceMinor: kes(sh));

void main() {
  test('opposing gaps in two pockets of one update do not create income', () {
    // Pocket 1: the app filed a 500 deposit to pocket 1 that the person
    // made into pocket 2 (two pockets open, so "money in" landed in the
    // wrong one). Neither pocket earned anything.
    final settled = settleAccount(
      flows: {
        1: [_in(eat(2026, 9, 1), 1000), _in(eat(2026, 10, 5), 500)],
        2: [_in(eat(2026, 9, 1), 1000)],
      },
      readings: {
        1: [_typed(eat(2026, 9, 2), 1000), _typed(eat(2026, 11, 1), 1000)],
        2: [_typed(eat(2026, 9, 2), 1000), _typed(eat(2026, 11, 1), 1500)],
      },
    );
    final update = settled.updates.last;
    expect(update.changeMinor, 0, reason: 'account total did not change');
    expect(
      update.interestMinor,
      0,
      reason:
          'interest income posted: ${update.interestMinor / 100}, '
          'correction: ${update.correctionMinor / 100}',
    );
  });

  test('the first-balance 2%/month rule turns money that was there before '
      'into income', () {
    // Records start in Nov (the app was installed); 100,000 was paid in
    // on 1 Nov. The pocket really held 4,000 from before installation.
    // Typed 104,000 on 25 Dec (2 months by the 30-day rule).
    final pocket = settlePocket(
      flows: [_in(eat(2026, 11, 1), 100000)],
      readings: [_typed(eat(2026, 12, 25), 104000)],
    );
    // 4,000 is at or under 100,000 x 2% x 2 = 4,000, so it is income.
    expect(
      pocket.interestMinor,
      0,
      reason:
          'an unevidenced pre-existing balance became income '
          '(${pocket.interestMinor / 100})',
    );
  });
}
