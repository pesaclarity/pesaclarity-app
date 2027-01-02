// Phase 1, SB-11 (doc 23): a part of On hand that could not be read makes
// it not known, so no total stands for the whole. Synthetic amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';

void main() {
  const read = OnHand(
    byAccount: {1: 1000000},
    rainyDayMinor: 0,
    fulizaOwedMinor: 0,
  );

  test('everything read: known', () => expect(read.known, isTrue));

  for (final gap in OnHandGap.values) {
    test('$gap not read: not known, whatever the accounts add up to', () {
      final partial = OnHand(
        byAccount: read.byAccount,
        rainyDayMinor: 0,
        fulizaOwedMinor: 0,
        notRead: {gap},
      );
      expect(partial.known, isFalse);
      expect(partial.totalMinor, read.totalMinor);
    });
  }
}
