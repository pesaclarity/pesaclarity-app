// Phase 3 (doc 26, D-23, R-3): what each Fuliza repayment paid off, by
// what the records show, and a repayment read before the money in it came
// from. Every figure is worked out by hand in the comments. Synthetic
// data only: partial-repayment wording waits on a real sample, so these
// build entries directly and claim nothing about message formats.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  DateTime at(int day, int hour, [int minute = 0]) =>
      eat(2026, 10, day, hour, minute);

  group('two draws, then a partial repayment, then the rest', () {
    // 500 paid with 0 in the wallet: Fuliza 500 + 5.00. Then 300 + 3.00:
    // 808.00 owed. 600 comes in and M-Pesa keeps 600: the draws first,
    // oldest first (500, then 100 of the 300). Then 300 comes in and
    // M-Pesa keeps 208: the other 200, then the 8.00 of fees.
    final entries = [
      msg(1, at(2, 9), kes(500), balance: 0),
      draw(2, at(2, 9, 1), kes(500), kes(5), owed: kes(505)),
      msg(3, at(3, 9), kes(300), balance: 0),
      draw(4, at(3, 9, 1), kes(300), kes(3), owed: kes(808)),
      msg(
        5,
        at(4, 9),
        kes(600),
        into: true,
        kind: TransactionKind.received,
        balance: kes(600),
      ),
      repayment(6, at(4, 9, 1), kes(600), balance: 0),
      msg(
        7,
        at(5, 9),
        kes(300),
        into: true,
        kind: TransactionKind.received,
        balance: kes(300),
      ),
      repayment(8, at(5, 9, 1), kes(208), balance: kes(92)),
    ];
    final ledger = FulizaLedger.of(entries);

    test('the first pays the draws, oldest first, and no fee', () {
      final split = ledger.splitOf(entries[5])!;
      expect(split.draws.map((d) => (d.$1.id, d.$2)), [
        (2, kes(500)),
        (4, kes(100)),
      ]);
      expect(split.accessFeesMinor, 0);
      expect(split.totalMinor, kes(600));
    });

    test('the second pays the rest of the second draw, then the fees', () {
      final split = ledger.splitOf(entries[7])!;
      expect(split.draws.map((d) => (d.$1.id, d.$2)), [(4, kes(200))]);
      expect(split.accessFeesMinor, kes(8));
      expect(split.beforeRecordsMinor, 0);
      expect(split.unexplainedMinor, 0);
      expect(split.totalMinor, kes(208));
    });

    test('nothing owed, no gap, and only the draws count as repaid', () {
      expect(ledger.outstandingMinor, 0);
      expect(FulizaDebt.of(entries).owedMinor, 0);
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
      expect(ledger.principalOf(entries[5]), kes(600));
      expect(ledger.principalOf(entries[7]), kes(200));
    });
  });

  group('a partial repayment leaves the rest owed', () {
    // 400 + 4.00 owed. 150 comes in and M-Pesa keeps 150: 250 of the draw
    // and the 4.00 fee still owed.
    final entries = [
      msg(1, at(2, 9), kes(400), balance: 0),
      draw(2, at(2, 9, 1), kes(400), kes(4), owed: kes(404)),
      msg(
        3,
        at(3, 9),
        kes(150),
        into: true,
        kind: TransactionKind.received,
        balance: kes(150),
      ),
      repayment(4, at(3, 9, 1), kes(150), balance: 0),
    ];

    test('254.00 still owed, 150 of the draw repaid', () {
      final ledger = FulizaLedger.of(entries);
      expect(ledger.outstandingMinor, kes(254));
      expect(FulizaDebt.of(entries).owedMinor, kes(254));
      final split = ledger.splitOf(entries[3])!;
      expect(split.drawsMinor, kes(150));
      expect(split.accessFeesMinor, 0);
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
    });
  });

  group('money in printing the balance before the repayment', () {
    // 400 + 4.00 owed, the wallet at 0. 1,000 comes in, printing 1,000;
    // M-Pesa keeps 404, leaving 596.
    List<LedgerEntry> sequence({
      required DateTime moneyAt,
      required DateTime repaidAt,
      String? moneyCode,
      String? repaidCode,
    }) => [
      msg(1, at(2, 9), kes(400), balance: 0),
      draw(2, at(2, 9, 1), kes(400), kes(4), owed: kes(404)),
      msg(
        3,
        moneyAt,
        kes(1000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(1000),
        receipt: moneyCode,
      ),
      repayment(4, repaidAt, kes(404), balance: kes(596), receipt: repaidCode),
    ];

    void expectRight(List<LedgerEntry> entries) {
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
      expect(FulizaDebt.of(entries).owedMinor, 0);
      final split = FulizaLedger.of(entries).splitOf(entries[3])!;
      expect(split.drawsMinor, kes(400));
      expect(split.accessFeesMinor, kes(4));
      expect(split.totalMinor, kes(404));
    }

    test('read in order, different references', () {
      expectRight(
        sequence(
          moneyAt: at(3, 9),
          repaidAt: at(3, 9, 1),
          moneyCode: 'TJA0000201',
          repaidCode: 'TJA0000202',
        ),
      );
    });

    test('the repayment read first, different references', () {
      expectRight(
        sequence(
          moneyAt: at(3, 9, 1),
          repaidAt: at(3, 9),
          moneyCode: 'TJA0000201',
          repaidCode: 'TJA0000202',
        ),
      );
    });

    test('the repayment read first, one reference on both', () {
      expectRight(
        sequence(
          moneyAt: at(3, 9, 1),
          repaidAt: at(3, 9),
          moneyCode: 'TJA0000203',
          repaidCode: 'TJA0000203',
        ),
      );
    });

    test('read in order, one reference on both', () {
      expectRight(
        sequence(
          moneyAt: at(3, 9),
          repaidAt: at(3, 9, 1),
          moneyCode: 'TJA0000203',
          repaidCode: 'TJA0000203',
        ),
      );
    });

    test('a balance printed between them keeps the order as read', () {
      // A 100 payment between them, printing 496: the repayment, read
      // first, cannot have come after it.
      final entries = [
        msg(1, at(2, 9), kes(400), balance: 0),
        draw(2, at(2, 9, 1), kes(400), kes(4), owed: kes(404)),
        repayment(4, at(3, 9), kes(404), balance: kes(596)),
        msg(5, at(3, 9, 1), kes(100), balance: kes(496)),
        msg(
          3,
          at(3, 9, 2),
          kes(1000),
          into: true,
          kind: TransactionKind.received,
          balance: kes(1000),
        ),
      ];
      expect(checkAccount(mpesa, entries).gaps, isNotEmpty);
    });
  });
}
