// Audit D3, D4, D5: a Fuliza repayment message pairs with the money in
// M-Pesa took it from only on proof: one receipt code on both, or the
// money in's balance short by exactly the repayment. Being near in time
// with the same balance only suggests it. Synthetic data only; every
// figure is worked out by hand in the comments.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  test('an unrelated money in with the same balance, nearer in time, is '
      'not the one the repayment came from', () {
    // Wallet 0 owing 303 (300 + 3). A gets 500 at 9:59 and shows 197:
    // 500 - 197 = 303 kept for Fuliza. A 100 payment leaves 97; B brings
    // 100 back to 197. The repayment message, stamped late at 10:20,
    // prints 197: B is 10 minutes from it, A 21, but only A's balance is
    // short by the 303.
    final entries = [
      msg(1, eat(2026, 10, 2, 9), kes(300), balance: 0),
      draw(2, eat(2026, 10, 2, 9, 0, 20), kes(300), kes(3), owed: kes(303)),
      msg(
        3,
        eat(2026, 10, 2, 9, 59),
        kes(500),
        into: true,
        kind: TransactionKind.received,
        categoryType: CategoryType.income,
        balance: kes(197),
      ),
      msg(4, eat(2026, 10, 2, 10, 5), kes(100), balance: kes(97)),
      msg(
        5,
        eat(2026, 10, 2, 10, 10),
        kes(100),
        into: true,
        kind: TransactionKind.received,
        categoryType: CategoryType.income,
        balance: kes(197),
      ),
      repayment(6, eat(2026, 10, 2, 10, 20), kes(303), balance: kes(197)),
    ];
    final walk = WalletWalk.of(mpesa, entries);
    expect(walk.repaidWith(entries[2])?.id, 6);
    expect(walk.repaidWith(entries[4]), isNull);

    final j = journal(entries);
    expect(posted(j, const BookAccount.money(1)), kes(197));
    expect(owedIn(j), 0);
    expect(chargesIn(j), kes(3));
    expect(notYetSortedIn(j), 0);
  });

  test('one receipt code pairs them even when the repayment prints no '
      'balance', () {
    // Owing 505 (500 + 5). 2,000 arrives showing 1,495: 505 kept. The
    // repayment message carries the money in's code and no balance.
    final entries = [
      msg(1, eat(2026, 10, 2, 9), kes(500), balance: 0),
      draw(2, eat(2026, 10, 2, 9, 0, 20), kes(500), kes(5), owed: kes(505)),
      msg(
        3,
        eat(2026, 10, 3, 8),
        kes(2000),
        into: true,
        kind: TransactionKind.received,
        categoryType: CategoryType.income,
        balance: kes(1495),
        receipt: 'TKA0000003',
      ),
      repayment(
        4,
        eat(2026, 10, 3, 8, 0, 5),
        kes(505),
        owed: 0,
        receipt: 'TKA0000003',
      ),
    ];
    final walk = WalletWalk.of(mpesa, entries);
    expect(walk.repaidWith(entries[2])?.id, 4);
    final j = journal(entries);
    expect(posted(j, const BookAccount.money(1)), kes(1495));
    expect(owedIn(j), 0);
    // 2,000 in, 505 of it to Fuliza: nothing counted twice.
    expect(notYetSortedIn(j), 0);
  });

  test('the same balance and time alone only suggest the pair', () {
    // Owing 505. 1,000 arrives showing 700: 300 kept, not the 505 the
    // repayment message says, so nothing proves they are one event.
    final entries = [
      msg(1, eat(2026, 10, 2, 9), kes(500), balance: 0),
      draw(2, eat(2026, 10, 2, 9, 0, 20), kes(500), kes(5), owed: kes(505)),
      msg(
        3,
        eat(2026, 10, 3, 8),
        kes(1000),
        into: true,
        kind: TransactionKind.received,
        categoryType: CategoryType.income,
        balance: kes(700),
      ),
      repayment(4, eat(2026, 10, 3, 8, 0, 5), kes(505), balance: kes(700)),
    ];
    final walk = WalletWalk.of(mpesa, entries);
    expect(walk.repaidWith(entries[2]), isNull);
    expect(walk.suggestedRepaymentFor(entries[3])?.id, 3);
    // Each counts on its own. The money in finds 505 owed and its balance
    // 300 short: 300 off Fuliza, 205 left. The message pays 505 against
    // the 205: 205 off Fuliza and 300 beyond it unexplained (Not yet
    // sorted +300). On paper it takes 505 from the wallet, but the 700 it
    // prints says nothing left: a 505 gap (Not yet sorted -505). What the
    // two disagree by waits there: 300 - 505 = -205.
    final j = journal(entries);
    expect(posted(j, const BookAccount.money(1)), kes(700));
    expect(owedIn(j), 0);
    expect(notYetSortedIn(j), -kes(205));
  });
}
