// Audit D: property test with lost draw notices. The simulator in
// test/helpers/fuliza_simulator.dart produces the messages a phone would
// receive; the app's journal must agree with its wallet, Fuliza owed and
// charges. P1-P3 pass and live in test/domain/ledger.
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/fuliza_simulator.dart';

void main() {
  // Not adopted as written (owner, 20 Dec 2026): Fuliza owed worked out
  // from balances alone never counts and charges come only from evidence,
  // so with a draw notice lost the journal cannot hold that draw exactly;
  // it stays in Not yet sorted. What the rules allow is in
  // test/domain/ledger/fuliza_lost_notice_property_test.dart: never a
  // charge or debt made up. Kept as the reviewer wrote it.
  test('P4 half the draw notices lost (balances still printed)', () {
    check(300, repaymentMessages: true, dropNotices: true);
  });
  test('P5 lost draw notices and no repayment messages', () {
    check(300, repaymentMessages: false, dropNotices: true);
  });
}
