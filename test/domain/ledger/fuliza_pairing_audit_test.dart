// Fuliza draws pair with the payment they funded by evidence (D3, D4):
// moved from test_audit once fixed, with a receipt-code case and the
// simulator runs that hold every message. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';

import '../../helpers/fuliza_audit.dart';
import '../../helpers/fuliza_simulator.dart';

void main() {
  group('D3 draw message stamped before the payment it funded', () {
    // 100 in. A 500 payment leaves the wallet at 0; Fuliza lent 400 (+4).
    // The draw notice is stamped 20 s BEFORE the payment's message
    // (payment SMS delayed; notices use the receive time).
    final pay = eat(2026, 10, 5, 10, 5);
    final entries = [
      msg(
        1,
        eat(2026, 10, 5, 10),
        kes(100),
        into: true,
        kind: TransactionKind.received,
        balance: kes(100),
      ),
      draw(
        2,
        pay.subtract(const Duration(seconds: 20)),
        kes(400),
        kes(4),
        owed: kes(404),
      ),
      msg(3, pay, kes(500), kind: TransactionKind.paybill, balance: 0),
    ];
    test('Fuliza owed is 404, not counted twice (walk)', () {
      expect(FulizaDebt.of(entries).owedMinor, kes(404));
    });
    test('Fuliza owed is 404, not counted twice (journal)', () {
      expect(owedIn(journal(entries)), kes(404));
    });
    test('M-Pesa opening balance stays 0 (no negative opening invented)', () {
      expect(openingOf(journal(entries)), 0);
    });
    test('only the 4.00 access fee is a charge', () {
      expect(chargesIn(journal(entries)), kes(4));
    });
    test('no balance gap', () {
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
    });
  });

  group('D3b statement order: draw line before its payment, same instant', () {
    // 100 in at 10:02. At 10:05 a statement lists the Fuliza draw line
    // (400 + 4) before the 500 payment line, both stamped 10:05:00.
    final pay = eat(2026, 10, 5, 10, 5);
    final entries = [
      msg(
        1,
        eat(2026, 10, 5, 10, 2),
        kes(100),
        into: true,
        kind: TransactionKind.received,
        balance: kes(100),
      ),
      draw(2, pay, kes(400), kes(4), owed: kes(404)),
      msg(3, pay, kes(500), kind: TransactionKind.paybill, balance: 0),
    ];
    test('opening stays 0 and there is no balance gap', () {
      final j = journal(entries);
      expect(openingOf(j), 0);
      expect(gapsPosted(j), 0);
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
    });
  });

  group('D4 a genuine new draw soon after a repayment is dropped', () {
    // Owed 1,010; money in 1,010 repays it (wallet 0). 25 minutes later
    // a new draw of 500 (+5), owed 505. Its payment's message is missing.
    final t = eat(2026, 10, 6, 10);
    final entries = [
      msg(1, eat(2026, 10, 5, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 5, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        t,
        kes(1010),
        into: true,
        kind: TransactionKind.received,
        balance: 0,
      ),
      repayment(4, t.add(const Duration(seconds: 5)), kes(1010), balance: 0),
      draw(
        5,
        t.add(const Duration(minutes: 25)),
        kes(500),
        kes(5),
        owed: kes(505),
      ),
    ];
    test('Fuliza owed is the 505 the new draw message states', () {
      expect(FulizaDebt.of(entries).owedMinor, kes(505));
      expect(owedIn(journal(entries)), kes(505));
    });
  });

  group('the code a draw prints decides its payment', () {
    // Two payments of 500 each leave the wallet at 0, six minutes apart.
    // The first draw's notice is stamped next to the second payment, but
    // prints the first one's code. By time alone the draws would cross
    // and leave a gap at each payment.
    final entries = [
      msg(
        1,
        eat(2026, 10, 5, 10),
        kes(100),
        into: true,
        kind: TransactionKind.received,
        balance: kes(100),
      ),
      msg(
        2,
        eat(2026, 10, 5, 10, 5),
        kes(500),
        kind: TransactionKind.paybill,
        balance: 0,
        receipt: 'TST0000001',
      ),
      msg(
        3,
        eat(2026, 10, 5, 10, 11),
        kes(500),
        kind: TransactionKind.paybill,
        balance: 0,
        receipt: 'TST0000002',
      ),
      draw(
        4,
        eat(2026, 10, 5, 10, 11, 5),
        kes(400),
        kes(4),
        owed: kes(404),
        receipt: 'TST0000001',
      ),
      draw(
        5,
        eat(2026, 10, 5, 10, 11, 30),
        kes(500),
        kes(5),
        owed: kes(909),
        receipt: 'TST0000002',
      ),
    ];
    test('each draw funds its own payment', () {
      final j = journal(entries);
      expect(FulizaDebt.of(entries).owedMinor, kes(909));
      expect(owedIn(j), kes(909));
      expect(openingOf(j), 0);
      expect(chargesIn(j), kes(9));
      expect(gapsPosted(j), 0);
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
    });
  });

  group('simulated M-Pesa with every message', () {
    test('P1 notices after payments', () {
      check(300, repaymentMessages: true);
    });
    test('P2 no repayment messages (M-Pesa balance only)', () {
      check(300, repaymentMessages: false);
    });
    test('P3 draw notice stamped seconds before its payment', () {
      check(300, repaymentMessages: true, drawFirst: true);
    });
  });
}
