// Exactness: a claimed balance (one the reader found, or the person typed
// while checking a message) is a checkpoint only when it matches what the
// entries add up to, to the minor unit; any difference stays visible as a
// gap, never absorbed by a tolerance. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  group('claimed balances', () {
    final bank = AccountOpening(
      id: 1,
      type: AccountType.bank,
      openingBalanceMinor: kes(1000),
      openingDate: eat(2026, 10, 1, 0),
      openingSource: BalanceSource.userSet,
    );
    LedgerEntry spend(int id, DateTime at, int amount, {int? claimed}) =>
        LedgerEntry(
          id: id,
          accountId: 1,
          occurredAt: at,
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          kind: TransactionKind.paybill,
          claimedBalanceMinor: claimed,
          categoryType: CategoryType.expense,
        );

    test('a claim that matches to the minor unit is a checkpoint', () {
      // 1,000 - 200 = 800.00, as claimed.
      final e = spend(1, eat(2026, 10, 3), kes(200), claimed: kes(800));
      final walk = WalletWalk.of(bank, [e]);
      expect(walk.isCheckpoint(e), isTrue);
      expect(walk.checkpoints[e.id], kes(800));
    });

    test('a claim one minor unit off is left out: the gap stays visible', () {
      // 1,000 - 200 = 800.00; the claim says 799.99. A one-unit tolerance
      // took 799.99 as the balance and hid the 0.01.
      final e = spend(1, eat(2026, 10, 3), kes(200), claimed: kes(799.99));
      final walk = WalletWalk.of(bank, [e]);
      expect(walk.isCheckpoint(e), isFalse);
      final j = journal([e], account: bank);
      expect(posted(j, const BookAccount.money(1)), kes(800));
      expect(notYetSortedIn(j), 0);
    });
  });
}
