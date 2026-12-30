import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';

import '../fixtures.dart';
import 'balance_check_test.dart' show mpesa, opening, pay;

// L-4, D-19 (Phase 2): a balance kept from a balance enquiry is a check.
// One that follows changes nothing; one that does not is a gap closing on
// it. Neither moves a figure, and none is checked before the account has
// a starting figure.
BalanceEnquiry _said(int id, int balance, DateTime at) => (
  observationId: id,
  accountId: mpesa,
  at: at,
  balanceMinor: balance,
);

void main() {
  final mp = opening(mpesa, AccountType.mpesa);
  final entries = [
    pay(1, kes(100), at: eat(2026, 11, 10, 9), balance: kes(5800)),
    pay(2, kes(300), at: eat(2026, 11, 11, 9)),
    pay(3, kes(500), at: eat(2026, 11, 12, 9), balance: kes(5000)),
  ];

  test('an enquiry that follows changes nothing', () {
    final check = checkAccount(
      mp,
      entries,
      enquiries: [_said(7, kes(5500), eat(2026, 11, 11, 13))],
    );
    expect(check.gaps, isEmpty);
    expect(check.status, BalanceStatus.matches);
    expect(check.lastReported!.id, 3);
  });

  test('one that does not follow is a gap closing on it; the later '
      'message still matches, so no figure moved', () {
    final check = checkAccount(
      mp,
      entries,
      enquiries: [_said(7, kes(5400), eat(2026, 11, 11, 13))],
    );
    final gap = check.gaps.single;
    expect(gap.to.isEnquiry, isTrue);
    expect(gap.to.enquiryObservationId, 7);
    expect(gap.claimed, isTrue);
    expect((gap.expectedMinor, gap.reportedMinor), (kes(5500), kes(5400)));
    expect(gap.from.id, 1);
    expect(gap.between.map((e) => e.id), [2]);
    // The message at 12 Nov is still the last balance, and it follows.
    expect(check.lastReported!.id, 3);
    expect(check.status, BalanceStatus.matches);
  });

  test('after the last message, a difference marks the account off', () {
    final check = checkAccount(
      mp,
      entries,
      enquiries: [_said(8, kes(4900), eat(2026, 11, 13, 9))],
    );
    expect(check.gaps.single.to.enquiryObservationId, 8);
    expect(check.gaps.single.between, isEmpty);
    expect(check.status, BalanceStatus.off);
  });

  test('before any balance, with no opening given, it is not checked', () {
    final check = checkAccount(
      mp,
      entries,
      enquiries: [_said(9, kes(1), eat(2026, 11, 2, 9))],
    );
    expect(check.gaps, isEmpty);
  });

  test('an enquiry on another account is not read here', () {
    final check = checkAccount(
      mp,
      entries,
      enquiries: [
        (
          observationId: 10,
          accountId: mpesa + 1,
          at: eat(2026, 11, 11, 13),
          balanceMinor: kes(1),
        ),
      ],
    );
    expect(check.gaps, isEmpty);
  });
}
