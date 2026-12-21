import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/home/home_health.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/review/review_item_info.dart';

import '../fixtures.dart';

ReviewItemInfo _item(String institution, String? body) => ReviewItemInfo(
  id: 1,
  institutionId: institution,
  sender: 'MPESA',
  receivedAt: eat(2026, 11, 14, 9),
  messageHash: 'h',
  reason: 'no rule matched',
  body: body,
);

LedgerEntry _e(int id, int amount, {int? balance}) => LedgerEntry(
  id: id,
  accountId: 1,
  occurredAt: eat(2026, 11, 10 + id, 9),
  amountMinor: amount,
  direction: TransactionDirection.outflow,
  kind: TransactionKind.till,
  balanceAfterMinor: balance,
);

BalanceGap _gap(
  int gap, {
  int reported = 0,
  List<LedgerEntry> between = const [],
  GapCause cause = GapCause.missed,
  bool proven = false,
}) => BalanceGap(
  accountId: 1,
  from: _e(1, 0, balance: 0),
  to: _e(2, 0, balance: reported),
  expectedMinor: reported - gap,
  reportedMinor: reported,
  between: between,
  hints: [GapHint(cause, proven: proven)],
);

void main() {
  group('significanceOf', () {
    test('one unit or less is rounding, in the currency precision', () {
      expect(significanceOf(_gap(100), 'KES'), GapSignificance.rounding);
      expect(significanceOf(_gap(101), 'KES'), GapSignificance.minor);
      // No minor units: one shilling is 1.
      expect(significanceOf(_gap(1), 'UGX'), GapSignificance.rounding);
    });

    test('a pattern a record proves is explained, whatever its size', () {
      for (final c in [
        GapCause.countedTwice,
        GapCause.unpairedTransfer,
        GapCause.fuliza,
        GapCause.wrongAccount,
      ]) {
        expect(
          significanceOf(_gap(kes(50000), cause: c, proven: true), 'KES'),
          GapSignificance.explained,
        );
      }
    });

    test('a pattern that only fits the amount is weighed by size (B10)', () {
      for (final c in [
        GapCause.countedTwice,
        GapCause.unpairedTransfer,
        GapCause.wrongAccount,
        GapCause.wrongDirection,
      ]) {
        expect(
          significanceOf(_gap(kes(50000), cause: c), 'KES'),
          GapSignificance.significant,
        );
        expect(
          significanceOf(_gap(kes(99), cause: c), 'KES'),
          GapSignificance.minor,
        );
      }
    });

    test('below 100 units minor, from 1,000 units significant', () {
      expect(significanceOf(_gap(kes(99)), 'KES'), GapSignificance.minor);
      expect(
        significanceOf(_gap(kes(1000), reported: kes(900000)), 'KES'),
        GapSignificance.significant,
      );
    });

    test('in between, by share of the balance or flow (5 %)', () {
      // KES 500 of a KES 3,000 balance: 16 %.
      expect(
        significanceOf(_gap(-kes(500), reported: kes(3000)), 'KES'),
        GapSignificance.significant,
      );
      // KES 500 of a KES 50,000 balance: 1 %.
      expect(
        significanceOf(_gap(-kes(500), reported: kes(50000)), 'KES'),
        GapSignificance.minor,
      );
      // Flow counts when it is larger than the balance.
      expect(
        significanceOf(
          _gap(kes(500), reported: kes(1000), between: [_e(3, kes(40000))]),
          'KES',
        ),
        GapSignificance.minor,
      );
    });
  });

  test('an unreadable M-Pesa confirmation is told apart from adverts and '
      'other senders', () {
    expect(
      isUnreadMpesaTransaction(
        _item('mpesa', 'TLA1 Confirmed. New M-PESA balance is Ksh##'),
      ),
      isTrue,
    );
    expect(isUnreadMpesaTransaction(_item('mpesa', 'Dial *334#')), isFalse);
    expect(
      isUnreadMpesaTransaction(_item('kcb', 'Confirmed. Balance KES 1')),
      isFalse,
    );
    expect(isUnreadMpesaTransaction(_item('mpesa', null)), isFalse);
  });
}
