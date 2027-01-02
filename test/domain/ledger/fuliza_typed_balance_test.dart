// Phase 1, FZ-2 (doc 22): a balance typed above zero never clears Fuliza.
// 1,010 owed, wallet 0; the person types 500: the wallet is 500 and 1,010
// stays owed until a repayment message or the person's own "Fuliza is
// paid". M-Pesa's own balance on money in, lower by what it kept, still
// repays (owner, 29 Dec 2026). Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';

import '../../helpers/fuliza_audit.dart' as h;

void main() {
  final drawn = [
    h.msg(1, h.eat(2026, 11, 3, 9), h.kes(1000), balance: 0),
    h.draw(
      2,
      h.eat(2026, 11, 3, 9, 0, 20),
      h.kes(1000),
      h.kes(10),
      owed: h.kes(1010),
    ),
  ];
  final at = h.eat(2026, 11, 20);

  JournalBalances read(List<dynamic> more) =>
      JournalBalances.ofRecords([h.mpesa], [...drawn, ...more.cast()]);

  test('FZ-2: typed 500 leaves 1,010 owed and the wallet at 500', () {
    final b = read([
      h.msg(
        3,
        h.eat(2026, 11, 10, 9),
        0,
        kind: TransactionKind.correction,
        balance: h.kes(500),
      ),
    ]);
    expect(b.fulizaOwedCountedAt(h.mpesa, at: at), h.kes(1010));
    expect(b.walletAt(h.mpesa, at: at), h.kes(500));
  });

  test('"Fuliza is paid" with a balance still clears it', () {
    final b = read([
      h.msg(
        3,
        h.eat(2026, 11, 10, 9),
        0,
        kind: TransactionKind.correction,
        balance: h.kes(500),
        note: fulizaPaidNote,
      ),
    ]);
    expect(b.fulizaOwedCountedAt(h.mpesa, at: at), 0);
  });

  test('a balance typed below zero is what Fuliza is owed', () {
    final b = read([
      h.msg(
        3,
        h.eat(2026, 11, 10, 9),
        0,
        kind: TransactionKind.correction,
        balance: -h.kes(800),
      ),
    ]);
    expect(b.fulizaOwedCountedAt(h.mpesa, at: at), h.kes(800));
  });

  test('money in with M-Pesa keeping 1,010 still repays it', () {
    final b = read([
      h.msg(
        3,
        h.eat(2026, 11, 10, 9),
        h.kes(2000),
        into: true,
        kind: TransactionKind.received,
        balance: h.kes(990),
      ),
    ]);
    expect(b.fulizaOwedCountedAt(h.mpesa, at: at), 0);
  });
}
