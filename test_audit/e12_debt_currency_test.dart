// E12 (prior PF-13): DebtProgress.remainingMinor adds every debt's minor
// units whatever its currency, and Goals subtracts that from KES net worth.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/debt_progress.dart';

import '../test/domain/fixtures.dart';

void main() {
  test('a USD loan is not subtracted from KES net worth as shillings', () {
    final progress = DebtProgress.of([
      Debt(
        id: 1,
        lender: 'Bank KES',
        type: DebtType.bankLoan,
        balanceMinor: kes(10000),
      ),
      // USD 2,000.00 = 200,000 cents.
      Debt(
        id: 2,
        lender: 'Bank USD',
        type: DebtType.bankLoan,
        balanceMinor: 200000,
        currency: 'USD',
      ),
    ], const {});
    expect(
      progress.remainingMinor,
      isNot(kes(10000) + 200000),
      reason:
          'KES 10,000 + USD 2,000 summed as KES '
          '${progress.remainingMinor / 100}',
    );
  });
}
