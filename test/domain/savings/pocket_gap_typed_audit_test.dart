// E1: an unexplained positive gap between a typed savings balance and the
// records becomes interest income. Each test asserts the correct
// behaviour; a failure reproduces the defect. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/savings/savings_pockets.dart';

import '../fixtures.dart';

PocketFlow _in(DateTime at, int sh) => PocketFlow(at, kes(sh));
PocketFlow _out(DateTime at, int sh) => PocketFlow(at, -kes(sh));
PocketReading _typed(DateTime at, int sh) =>
    PocketReading(at: at, balanceMinor: kes(sh));

void main() {
  test('a deposit whose message was missed is not interest income', () {
    // Seen: 10,000 in on 1 Sep. Typed 10,000 on 15 Oct (exact).
    // A 5,000 deposit on 20 Oct produced no SMS. Real interest to 15 Nov
    // was 50. Typed 15,050 on 15 Nov.
    final pocket = settlePocket(
      flows: [_in(eat(2026, 9, 1), 10000)],
      readings: [
        _typed(eat(2026, 10, 15), 10000),
        _typed(eat(2026, 11, 15), 15050),
      ],
    );
    // Correct: the app cannot know how much of the 5,050 is interest; it
    // must not post more than a bounded/evidenced amount as income. At the
    // very least 5,000 (a whole missing deposit, 50% of the balance in a
    // month) must not be income.
    expect(
      pocket.interestMinor,
      lessThanOrEqualTo(kes(50)),
      reason: 'actual interest recognised: ${pocket.interestMinor / 100}',
    );
  });

  test('a withdrawal stamped a minute after the typed balance invents '
      'interest and an offsetting correction', () {
    final pocket = settlePocket(
      flows: [
        _in(eat(2026, 9, 1), 10000),
        // The savings app took 2,000 out at 09:00; the M-Pesa message that
        // records it is stamped 09:05.
        _out(eat(2026, 10, 10, 9, 5), 2000),
      ],
      readings: [
        _typed(eat(2026, 10, 1), 10000),
        // Typed at 09:02 from the savings app, which already shows 8,000.
        _typed(eat(2026, 10, 10, 9, 2), 8000),
        // A month later with 40 of real interest, as the person says.
        // Owner decision (23 Dec 2026): unexplained rise is not interest until confirmed
        PocketReading(
          at: eat(2026, 11, 10),
          balanceMinor: kes(8040),
          gapIsInterest: true,
        ),
      ],
    );
    expect(
      pocket.interestMinor,
      kes(40),
      reason:
          'actual interest: ${pocket.interestMinor / 100}; '
          'corrections: ${pocket.otherChangesMinor / 100}',
    );
  });

  test('before the person answers, the same rise is no interest; the '
      'question is the 40 a Yes would make interest', () {
    final pocket = settlePocket(
      flows: [_in(eat(2026, 9, 1), 10000), _out(eat(2026, 10, 10, 9, 5), 2000)],
      readings: [
        _typed(eat(2026, 10, 1), 10000),
        _typed(eat(2026, 10, 10, 9, 2), 8000),
        _typed(eat(2026, 11, 10), 8040),
      ],
    );
    expect(pocket.interestMinor, 0);
    // 8,040 held: 10,000 in, 2,000 out, 40 nothing explains yet.
    expect(pocket.balanceMinor, kes(8040));
    expect(pocket.otherChangesMinor, kes(40));
    expect(pocket.outcomes.last.unansweredRiseMinor, kes(40));
    expect(pocket.outcomes.last.withinInterestCeiling, isTrue);
  });
}
