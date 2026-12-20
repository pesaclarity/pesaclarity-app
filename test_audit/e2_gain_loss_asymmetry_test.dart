// E2: a rise in a typed balance is income ("returns"), a fall is a
// "correction" that is never a loss or expense. For an invested product
// whose value goes up and down, income is overstated by every fall.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/savings/savings_pockets.dart';

import '../test/domain/fixtures.dart';

void main() {
  test('a unit-trust value that rises then falls back shows no net income', () {
    final pocket = settlePocket(
      flows: [PocketFlow(eat(2026, 8, 1), kes(100000))],
      readings: [
        PocketReading(at: eat(2026, 8, 2), balanceMinor: kes(100000)),
        PocketReading(at: eat(2026, 9, 30), balanceMinor: kes(103000)),
        PocketReading(at: eat(2026, 10, 31), balanceMinor: kes(100000)),
      ],
    );
    // Value is exactly what was paid in: net return 0.
    expect(pocket.balanceMinor, kes(100000));
    expect(
      pocket.interestMinor + pocket.otherChangesMinor,
      0,
      reason: 'sanity: gaps add up to zero',
    );
    expect(
      pocket.interestMinor,
      0,
      reason:
          'income recognised ${pocket.interestMinor / 100}; the fall of '
          '${pocket.otherChangesMinor / 100} is a correction, not a loss',
    );
  });
}
