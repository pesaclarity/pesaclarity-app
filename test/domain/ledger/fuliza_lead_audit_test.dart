// Audit B12: "It went to Fuliza" is a candidate, never exact.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/gap_leads.dart';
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
);

void main() {
  final account = AccountOpening(
    id: mpesa,
    type: AccountType.mpesa,
    openingBalanceMinor: 0,
    openingDate: eat(2026, 11, 1, 0),
  );

  test('B12 "It went to Fuliza" is a guess from the gap size, not exact', () {
    final history = [
      e(1, eat(2026, 11, 10, 9), kes(500), balance: 0),
      // Paid 1,500 with 500: Fuliza drew 1,000 (fee 10).
      e(2, eat(2026, 11, 10, 9, 5), kes(1500), balance: 0),
      e(
        3,
        eat(2026, 11, 10, 9, 5).add(const Duration(seconds: 20)),
        kes(1000),
        inflow: true,
        kind: TransactionKind.fulizaDraw,
        fee: kes(10),
        owed: kes(1010),
      ),
      // 2,000 in, no balance printed.
      e(
        4,
        eat(2026, 11, 11, 9),
        kes(2000),
        inflow: true,
        kind: TransactionKind.received,
      ),
      // 100 out; M-Pesa says 1,300 (records: 1,900). 600 unexplained.
      e(5, eat(2026, 11, 12, 9), kes(100), balance: kes(1300)),
    ];
    final check = checkAccount(account, history);
    final gap = check.latestGap!;
    expect(gap.gapMinor, -kes(600));
    final leads = gapPicture(account, gap, history).leads;
    final fuliza = leads.whereType<FulizaLead>().toList();
    expect(fuliza, isNotEmpty, reason: 'offered');
    expect(
      fuliza.first.exact,
      isFalse,
      reason: 'offered as exact though only the size of the gap supports it',
    );
  });
}
