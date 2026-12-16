import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/insights/leakage_assessment.dart';
import 'package:pesaclarity/src/domain/insights/leakage_rules.dart';

// Synthetic data only.
LeakageEvidence _row(
  int id,
  DateTime at,
  int amount, {
  String kind = 'till',
  int fee = 0,
  String? payee = 'p1',
  String? receipt,
}) => LeakageEvidence(
  id: id,
  occurredAt: at,
  amountMinor: amount,
  currency: 'KES',
  kind: kind,
  feeMinor: fee,
  payeeKey: payee,
  payeeName: 'Duka Moja',
  receiptNo: receipt ?? 'RCPT$id',
);

void main() {
  final now = DateTime(2026, 11, 20, 12);

  group('R1 duplicate charge', () {
    test('the same amount to one payee within 10 minutes is raised once', () {
      final found = detectLeakage([
        _row(1, DateTime(2026, 11, 9, 14, 2), 125000),
        _row(2, DateTime(2026, 11, 9, 14, 5), 125000),
      ], now: now);
      expect(found, hasLength(1));
      final f = found.single;
      expect(f.rule, 'R1');
      expect(f.targets.single.transactionId, 2);
      expect(f.targets.single.component, LeakageComponent.whole);
      expect(f.amountMinor, 125000);
    });

    test('eleven minutes apart, one receipt, or another payee is not', () {
      expect(
        detectLeakage([
          _row(1, DateTime(2026, 11, 9, 14), 125000),
          _row(2, DateTime(2026, 11, 9, 14, 11), 125000),
        ], now: now),
        isEmpty,
      );
      expect(
        detectLeakage([
          _row(1, DateTime(2026, 11, 9, 14), 125000, receipt: 'SAME'),
          _row(2, DateTime(2026, 11, 9, 14, 3), 125000, receipt: 'SAME'),
        ], now: now),
        isEmpty,
      );
      expect(
        detectLeakage([
          _row(1, DateTime(2026, 11, 9, 14), 125000),
          _row(2, DateTime(2026, 11, 9, 14, 3), 125000, payee: 'p2'),
        ], now: now),
        isEmpty,
      );
    });

    test('withdrawals are never duplicate charges', () {
      expect(
        detectLeakage([
          _row(1, DateTime(2026, 11, 9, 14), 100000, kind: 'withdrawal'),
          _row(2, DateTime(2026, 11, 9, 14, 3), 100000, kind: 'withdrawal'),
        ], now: now),
        isEmpty,
      );
    });
  });

  group('R4 withdrawal frequency', () {
    test('only the fees beyond one withdrawal are raised, capped per fee', () {
      final found = detectLeakage([
        for (var i = 0; i < 6; i++)
          _row(
            10 + i,
            DateTime(2026, 11, 2 + i * 3, 10),
            i == 5 ? 500000 : 100000,
            kind: 'withdrawal',
            fee: i == 5 ? 8700 : 1740,
            payee: 'agent$i',
          ),
      ], now: now);
      final f = found.single;
      expect(f.rule, 'R4');
      // Fees 5 x 17.40 + 87 = 174; one withdrawal would cost 87.
      expect(f.comparedMinor, 8700);
      expect(f.amountMinor, 17400 - 8700);
      for (final t in f.targets) {
        expect(t.component, LeakageComponent.fee);
        final fee = f.evidence.firstWhere((e) => e.id == t.transactionId);
        expect(t.amountMinor, lessThanOrEqualTo(fee.feeMinor));
      }
    });

    test('three withdrawals in a month are not raised', () {
      expect(
        detectLeakage([
          for (var i = 0; i < 3; i++)
            _row(
              i,
              DateTime(2026, 11, 2 + i, 10),
              100000,
              kind: 'withdrawal',
              fee: 2900,
            ),
        ], now: now),
        isEmpty,
      );
    });
  });

  group('R5 recurring Fuliza', () {
    LeakageEvidence draw(int id, int month) => _row(
      id,
      DateTime(2026, month, 5, 9),
      50000,
      kind: 'fulizaDraw',
      fee: 500,
      payee: null,
    );

    test('charges in 3 of the last 4 months are raised', () {
      final f = detectLeakage([
        draw(1, 8),
        draw(2, 9),
        draw(3, 11),
      ], now: now).single;
      expect(f.rule, 'R5');
      expect(f.targets.map((t) => t.component).toSet(), {
        LeakageComponent.fulizaCharge,
      });
      expect(f.amountMinor, 1500);
    });

    test('2 of 4 months, or charges older than 4 months, are not', () {
      expect(detectLeakage([draw(1, 9), draw(2, 11)], now: now), isEmpty);
      expect(
        detectLeakage([draw(1, 5), draw(2, 6), draw(3, 11)], now: now),
        isEmpty,
      );
    });
  });

  test('the evidence fingerprint changes when the evidence does', () {
    LeakageFinding one(int amount) => detectLeakage([
      _row(1, DateTime(2026, 11, 9, 14), amount),
      _row(2, DateTime(2026, 11, 9, 14, 3), amount),
    ], now: now).single;
    expect(one(1000).evidenceHash, one(1000).evidenceHash);
    expect(one(1000).evidenceHash, isNot(one(2000).evidenceHash));
  });
}
