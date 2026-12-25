// Exactness: no tolerance decides a posting or a figure. A Fuliza draw
// whose notice comes after a repayment is debt unless the repayment paid
// exactly its total or more. Synthetic data only; the figures are worked
// out by hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../../helpers/fuliza_audit.dart';

/// 2,000 in, a 2,500 payment at 9:40 Fuliza tops up by 500, then 1,000 in
/// at 10:02 that M-Pesa keeps 505 of; the repayment message says so, and
/// the draw's notice (500, fee 5) comes three minutes after it printing
/// [total], too late to be the payment's own.
List<LedgerEntry> lateNotice(int total) => [
  msg(
    1,
    eat(2026, 10, 2, 9),
    kes(2000),
    into: true,
    kind: TransactionKind.received,
    categoryType: CategoryType.income,
    balance: kes(2000),
  ),
  msg(2, eat(2026, 10, 2, 9, 40), kes(2500), balance: 0),
  msg(
    3,
    eat(2026, 10, 2, 10, 2),
    kes(1000),
    into: true,
    kind: TransactionKind.received,
    categoryType: CategoryType.income,
    balance: kes(495),
  ),
  repayment(4, eat(2026, 10, 2, 10, 2, 5), kes(505), balance: kes(495)),
  draw(5, eat(2026, 10, 2, 10, 5), kes(500), kes(5), owed: total),
];

void main() {
  group('a late draw notice after a repayment (exactness)', () {
    test('a total the repayment paid exactly is already repaid', () {
      final walk = WalletWalk.of(mpesa, lateNotice(kes(505)));
      expect(walk.fuliza.owedMinor, 0);
    });

    test('one minor unit more is a new draw, never rounded away', () {
      // 505.01 owed after the draw: 0.01 more than the 505 repaid. With
      // a one-shilling tolerance this read as already repaid, so 505.01
      // of debt vanished. Now M-Pesa's figure stands.
      final entries = lateNotice(kes(505.01));
      expect(WalletWalk.of(mpesa, entries).fuliza.owedMinor, kes(505.01));
      final j = journal(entries);
      expect(owedIn(j), kes(505.01));
      // The 0.01 the total holds beyond the 500 and its 5 fee is not a
      // charge: only the printed fee is.
      expect(chargesIn(j), kes(5));
    });
  });
}
