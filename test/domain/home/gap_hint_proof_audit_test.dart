// Audit B10: a reason that only fits the amount does not make a gap
// "explained"; a record has to prove it. The B10 test is the audit repro,
// unchanged. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/domain/home/home_health.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../fixtures.dart';

const mpesa = 2;

LedgerEntry e(
  int id,
  DateTime at,
  int amount, {
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  int fee = 0,
  int? balance,
  int? owed,
  String? receipt,
}) => LedgerEntry(
  id: id,
  accountId: mpesa,
  occurredAt: at,
  amountMinor: amount,
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  feeMinor: fee,
  balanceAfterMinor: balance,
  owedAfterMinor: owed,
  receiptNo: receipt,
);

void main() {
  final account = AccountOpening(
    id: mpesa,
    type: AccountType.mpesa,
    openingBalanceMinor: 0,
    openingDate: eat(2026, 11, 1, 0),
  );

  test('B10 a coincidental hint does not make a large unexplained gap '
      '"explained" in Financial health', () {
    // An unrecorded KES 10,000 receipt. An unrelated KES 5,000 payment in
    // between happens to be half the gap, so "recorded the wrong way
    // round" matches arithmetically.
    final history = [
      e(1, eat(2026, 11, 10, 9), kes(100), balance: kes(20000)),
      e(2, eat(2026, 11, 11, 9), kes(5000)),
      e(3, eat(2026, 11, 12, 9), kes(100), balance: kes(24900)),
    ];
    final gap = checkAccount(account, history).latestGap!;
    expect(gap.gapMinor, kes(10000));
    expect(gap.hints.first.cause, GapCause.wrongDirection);
    expect(
      significanceOf(gap, 'KES'),
      GapSignificance.significant,
      reason: 'a KES 10,000 gap is called explained on arithmetic alone',
    );
  });

  group('B10 guards', () {
    // KES 500 counted twice between two balances: the gap is -500.
    List<LedgerEntry> twice({String? a, String? b, int minutes = 0}) => [
      e(1, eat(2026, 11, 10, 9), kes(100), balance: kes(20000)),
      e(2, eat(2026, 11, 11, 9), kes(500), receipt: a),
      e(3, eat(2026, 11, 11, 9, minutes), kes(500), receipt: b),
      e(4, eat(2026, 11, 12, 9), kes(100), balance: kes(19400)),
    ];

    test('the same message twice is proven: explained', () {
      final gap = checkAccount(account, twice()).latestGap!;
      expect(gap.hints.first.cause, GapCause.countedTwice);
      expect(gap.hints.first.proven, isTrue);
      expect(significanceOf(gap, 'KES'), GapSignificance.explained);
    });

    test('the same receipt code twice is proven: explained', () {
      final gap = checkAccount(
        account,
        twice(a: 'TST0000001', b: 'tst0000001 ', minutes: 5),
      ).latestGap!;
      expect(gap.hints.first.proven, isTrue);
      expect(significanceOf(gap, 'KES'), GapSignificance.explained);
    });

    test('two payments of the same amount with their own codes are not', () {
      final gap = checkAccount(
        account,
        twice(a: 'TST0000001', b: 'TST0000002', minutes: 5),
      ).latestGap!;
      expect(gap.hints.first.cause, GapCause.countedTwice);
      expect(gap.hints.first.proven, isFalse);
      expect(significanceOf(gap, 'KES'), isNot(GapSignificance.explained));
    });
  });
}
