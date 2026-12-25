// A12: a card payment in another currency and an account debit near it
// were taken as one payment when their amounts were within 10% at the
// day's rate, so an unrelated debit could vanish into a card payment. They
// now merge only when the debit is the card amount at the day's rate to
// the cent; anything close stays two and is asked about as a likely
// duplicate. Synthetic accounts, merchants and amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/message_twins.dart';
import 'package:pesaclarity/src/features/review/application/skip_providers.dart';

import '../fixtures.dart';

LedgerEntry _row(
  int id, {
  required DateTime at,
  required int kesMinor,
  int? usdMinor,
  int accountId = 1,
  TransactionSource source = TransactionSource.sms,
  String? receipt,
}) => LedgerEntry(
  id: id,
  accountId: accountId,
  occurredAt: at,
  amountMinor: kesMinor,
  direction: TransactionDirection.outflow,
  kind: TransactionKind.bank,
  currency: 'KES',
  originalAmountMinor: usdMinor,
  originalCurrency: usdMinor == null ? null : 'USD',
  source: source,
  receiptNo: receipt,
);

void main() {
  group('cardAmountsAgree is exact', () {
    test('USD 50 at 129 a dollar is KES 6,450.00: one payment', () {
      // 5,000 US cents x 129 = 645,000 KES cents.
      expect(
        cardAmountsAgree(foreignInBase: 645000, accountInBase: 645000),
        isTrue,
      );
    });

    test('an unrelated KES 6,000 debit is not USD 50 (KES 6,450)', () {
      expect(
        cardAmountsAgree(foreignInBase: 645000, accountInBase: 600000),
        isFalse,
      );
      // Within the old 10%: 45,000 off 600,000 is 7.5%.
      expect(
        cardAmountsClose(foreignInBase: 645000, accountInBase: 600000),
        isTrue,
      );
    });

    test('one cent off is not the same money', () {
      expect(
        cardAmountsAgree(foreignInBase: 645000, accountInBase: 645001),
        isFalse,
      );
    });

    test('the warning stops at 10%', () {
      // 10% of 600,000 is 60,000: 660,000 is close, 660,001 is not.
      expect(
        cardAmountsClose(foreignInBase: 660000, accountInBase: 600000),
        isTrue,
      );
      expect(
        cardAmountsClose(foreignInBase: 660001, accountInBase: 600000),
        isFalse,
      );
    });
  });

  group('kept as two, asked about as a likely duplicate', () {
    final card = _row(
      1,
      at: eat(2026, 11, 10, 9),
      kesMinor: 645000,
      usdMinor: 5000,
    );
    final debit = _row(2, at: eat(2026, 11, 10, 9, 5), kesMinor: 600000);

    test('a USD 50 payment and a KES 6,000 debit 5 minutes later', () {
      expect(mayBeCardTwins(card, debit), isTrue);
      expect(likelyDuplicates([card, debit], const {}), {1: 2, 2: 1});
    });

    test('"Keep both" stops asking', () {
      expect(
        likelyDuplicates([card, debit], {KeptBothController.pairKey(1, 2)}),
        isEmpty,
      );
    });

    test('not when 16 minutes apart, on another account, both in '
        'shillings, or with references that differ', () {
      expect(
        mayBeCardTwins(
          card,
          _row(3, at: eat(2026, 11, 10, 9, 16), kesMinor: 600000),
        ),
        isFalse,
      );
      expect(
        mayBeCardTwins(
          card,
          _row(4, at: eat(2026, 11, 10, 9, 5), kesMinor: 600000, accountId: 2),
        ),
        isFalse,
      );
      expect(
        mayBeCardTwins(
          _row(5, at: eat(2026, 11, 10, 9), kesMinor: 645000),
          debit,
        ),
        isFalse,
      );
      expect(
        mayBeCardTwins(
          _row(
            6,
            at: eat(2026, 11, 10, 9),
            kesMinor: 645000,
            usdMinor: 5000,
            receipt: 'FT0000000001',
          ),
          _row(
            7,
            at: eat(2026, 11, 10, 9, 5),
            kesMinor: 600000,
            receipt: 'FT0000000002',
          ),
        ),
        isFalse,
      );
    });

    test('a statement line on the same day is asked about', () {
      final line = _row(
        8,
        at: eat(2026, 11, 10),
        kesMinor: 640000,
        source: TransactionSource.statement,
      );
      expect(mayBeCardTwins(card, line), isTrue);
    });

    test('a debit more than 10% away is not asked about', () {
      expect(
        mayBeCardTwins(
          card,
          _row(9, at: eat(2026, 11, 10, 9, 5), kesMinor: 500000),
        ),
        isFalse,
      );
    });
  });
}
