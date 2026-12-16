import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:ujumbe/ujumbe.dart';

import '../fixtures.dart';

// Tests for docs/audit/experience/02-mpesa-reconciliation-rca.md. RCA-1
// now asserts the corrected split between the current gap and earlier
// differences (08 M1/M2); RCA-3's KCB test still characterises today's
// parser until the owner supplies a redacted sample. Anonymised, synthetic
// messages and amounts only: receipts, names and balances are invented.

const _mpesa = 41;

final _opening = AccountOpening(
  id: _mpesa,
  type: AccountType.mpesa,
  openingBalanceMinor: 0,
  openingDate: eat(2026, 11, 1, 0),
);

LedgerEntry _e(
  int id,
  int amount, {
  required DateTime at,
  int? balance,
  TransactionKind kind = TransactionKind.till,
  TransactionDirection direction = TransactionDirection.outflow,
  int fee = 0,
}) => LedgerEntry(
  id: id,
  accountId: _mpesa,
  occurredAt: at,
  amountMinor: amount,
  direction: direction,
  kind: kind,
  feeMinor: fee,
  balanceAfterMinor: balance,
);

SmsMessage _sms(String body, DateTime at) => SmsMessage(
  sender: 'MPESA',
  body: body,
  receivedAt: at.add(const Duration(seconds: 5)),
);

void main() {
  group('RCA-1: a historical gap stays a Home warning after later '
      'checkpoints reconcile', () {
    // 10 Nov opening checkpoint; one movement of KES 500 between the 11th
    // and 12th was never recorded (its message did not become an entry);
    // every later checkpoint reconciles exactly.
    final entries = [
      _e(
        1,
        kes(5000),
        at: eat(2026, 11, 10, 9),
        balance: kes(5000),
        kind: TransactionKind.received,
        direction: TransactionDirection.inflow,
      ),
      _e(2, kes(1200), at: eat(2026, 11, 11, 9), balance: kes(3800)),
      // (unrecorded KES 500 out here)
      _e(3, kes(300), at: eat(2026, 11, 12, 9), balance: kes(3000)),
      _e(4, kes(200), at: eat(2026, 11, 14, 9), balance: kes(2800)),
      _e(
        5,
        kes(1000),
        at: eat(2026, 11, 15, 9),
        balance: kes(3800),
        kind: TransactionKind.received,
        direction: TransactionDirection.inflow,
      ),
    ];

    test('the latest reported balance is authoritative and reconciles', () {
      final check = checkAccount(_opening, entries);
      expect(check.status, BalanceStatus.matches);
      expect(check.lastReported!.id, 5);
    });

    test('the gap is not carried into later checkpoints', () {
      final check = checkAccount(_opening, entries);
      expect(check.gaps, hasLength(1));
      final gap = check.gaps.single;
      expect(gap.to.id, 3);
      expect(gap.gapMinor, -kes(500));
      expect(gap.hints.first.cause, GapCause.missed);
    });

    test('the earlier gap is history, not a current warning', () {
      final check = checkAccount(_opening, entries);
      // M1: the gap stays listed for the balance check, but nothing about
      // today's balance is off, so Home has nothing to warn about.
      expect(check.currentGap, isNull);
      expect(check.earlierGaps, hasLength(1));
      expect(check.earlierGaps.single.to.id, 3);
      expect(check.status, isNot(BalanceStatus.off));
      expect(check.sinceLastCheckpoint, isEmpty);
    });

    test('a latest checkpoint that is off is the current gap', () {
      // M2: the 15 Nov balance is KES 500 short of what the entries say.
      final off = [
        ...entries.take(4),
        _e(
          5,
          kes(1000),
          at: eat(2026, 11, 15, 9),
          balance: kes(3300),
          kind: TransactionKind.received,
          direction: TransactionDirection.inflow,
        ),
        _e(6, kes(100), at: eat(2026, 11, 16, 9)),
      ];
      final check = checkAccount(_opening, off);
      expect(check.status, BalanceStatus.off);
      expect(check.currentGap!.to.id, 5);
      expect(check.currentGap!.gapMinor, -kes(500));
      expect(check.earlierGaps.single.to.id, 3);
      expect(check.sinceLastCheckpoint.map((e) => e.id), [6]);
    });
  });

  group('RCA-2: own-account transfers and Fuliza around merchant payments', () {
    test('an M-Shwari transfer between merchant payments reconciles: the '
        'wallet walk does not depend on transfer pairing', () {
      final check = checkAccount(_opening, [
        _e(
          1,
          kes(2000),
          at: eat(2026, 11, 10, 8),
          balance: kes(2000),
          kind: TransactionKind.received,
          direction: TransactionDirection.inflow,
        ),
        // Own transfer to M-Shwari (paybill-typed), wallet goes down.
        _e(
          2,
          kes(500),
          at: eat(2026, 11, 10, 9),
          balance: kes(1500),
          kind: TransactionKind.paybill,
        ),
        // Merchant payment.
        _e(3, kes(1400), at: eat(2026, 11, 10, 13), balance: kes(100)),
        // Back from M-Shwari.
        _e(
          4,
          kes(300),
          at: eat(2026, 11, 11, 9),
          balance: kes(400),
          kind: TransactionKind.received,
          direction: TransactionDirection.inflow,
        ),
      ]);
      expect(check.gaps, isEmpty);
      expect(check.status, BalanceStatus.matches);
    });

    test('a Fuliza-funded merchant payment, then money in that M-Pesa keeps '
        'to repay Fuliza, reconciles without a repayment message', () {
      final check = checkAccount(_opening, [
        _e(
          1,
          kes(100),
          at: eat(2026, 11, 10, 8),
          balance: kes(100),
          kind: TransactionKind.received,
          direction: TransactionDirection.inflow,
        ),
        _e(2, kes(400), at: eat(2026, 11, 10, 13), balance: 0),
        _e(
          3,
          kes(300),
          at: eat(2026, 11, 10, 13, 1),
          kind: TransactionKind.fulizaDraw,
          direction: TransactionDirection.inflow,
          fee: kes(3),
        ),
        _e(
          4,
          kes(1000),
          at: eat(2026, 11, 11, 9),
          balance: kes(697),
          kind: TransactionKind.received,
          direction: TransactionDirection.inflow,
        ),
      ]);
      expect(check.gaps, isEmpty);
      expect(check.status, BalanceStatus.matches);
    });
  });

  group('RCA-3: message coverage', () {
    final parser = SmsParser(loadBundledPacks());

    test('control: an M-Shwari transfer parses with the M-PESA balance, not '
        'the M-Shwari one, in a two-balance message', () {
      final r = parser.parse(
        _sms(
          'TLA0000100 Confirmed.Ksh500.00 transferred to M-Shwari account on '
          '12/11/26 at 10:15 AM. M-PESA balance is Ksh3,000.00 .New M-Shwari '
          'saving account balance is Ksh2,500.00. Transaction cost Ksh.0.00',
          eat(2026, 11, 12, 10, 15),
        ),
      );
      expect(r, isA<ParsedTransaction>());
      expect((r as ParsedTransaction).balanceMinor, kes(3000));
    });

    // HYPOTHESIS for the wording: KCB M-PESA uses the M-Shwari layout with
    // "KCB M-PESA". The owner should confirm against a redacted real
    // message before a parser rule is written.
    test('characterisation: a KCB M-PESA transfer in the M-Shwari layout is '
        'not read by any bundled rule', () {
      final r = parser.parse(
        _sms(
          'TLA0000101 Confirmed.Ksh500.00 transferred to KCB M-PESA account '
          'on 12/11/26 at 10:20 AM. M-PESA balance is Ksh2,500.00 .New KCB '
          'M-PESA saving account balance is Ksh500.00. Transaction cost '
          'Ksh.0.00',
          eat(2026, 11, 12, 10, 20),
        ),
      );
      expect(r, isNot(isA<ParsedTransaction>()));
    });
  });
}
