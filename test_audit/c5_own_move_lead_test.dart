// Audit C5: the balance check's "It went to <account>" lead (OwnMoveLead,
// from GapCause.unpairedTransfer) is offered as an exact explanation for
// any unpaired bank-kind row of the gap's size on another account, even
// one the person filed as Salary or Rent. One tap (addOwnMoveSide) adds a
// side and pairs them, turning income/spending into an own transfer.
// Synthetic data. Each test asserts the CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/gap_leads.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../test/domain/fixtures.dart';

const mpesa = 41;
const bank = 42;

final mp = AccountOpening(
  id: mpesa,
  type: AccountType.mpesa,
  openingBalanceMinor: 0,
  openingDate: eat(2026, 11, 1, 0),
);

LedgerEntry e(
  int id,
  int amount, {
  required DateTime at,
  int accountId = mpesa,
  bool into = false,
  TransactionKind kind = TransactionKind.till,
  int? balance,
  int? categoryId,
  CategoryType? categoryType,
}) => LedgerEntry(
  id: id,
  accountId: accountId,
  occurredAt: at,
  amountMinor: amount,
  direction: into ? TransactionDirection.inflow : TransactionDirection.outflow,
  kind: kind,
  balanceAfterMinor: balance,
  categoryId: categoryId,
  categoryType: categoryType,
);

/// M-Pesa said 5,800 then 3,800 with nothing recorded between: 2,000 out
/// is missing on M-Pesa.
List<LedgerEntry> twoBalances() => [
  e(1, kes(100), at: eat(2026, 11, 10, 9), balance: kes(5800)),
  e(2, kes(0), at: eat(2026, 11, 12, 9), balance: kes(3800)),
];

void main() {
  test('C5a: salary the person filed as income is not offered as the '
      'other side of an own move', () {
    final salary = e(
      10,
      kes(2000),
      at: eat(2026, 11, 11, 9),
      accountId: bank,
      into: true,
      kind: TransactionKind.bank,
      categoryId: 7,
      categoryType: CategoryType.income,
    );
    final all = [...twoBalances(), salary];
    final gap = checkAccount(mp, all).gaps.single;
    final leads = gapPicture(mp, gap, all).leads;
    printOnFailure('leads=$leads hints=${gap.hints.map((h) => h.cause)}');
    expect(
      leads.whereType<OwnMoveLead>(),
      isEmpty,
      reason: 'income offered as "It went to your other account", exact',
    );
  });

  test('C5b: an equal amount alone is never an exact explanation', () {
    // Unfiled bank credit of the same size: a lead at most, never exact.
    final credit = e(
      10,
      kes(2000),
      at: eat(2026, 11, 11, 9),
      accountId: bank,
      into: true,
      kind: TransactionKind.bank,
    );
    final all = [...twoBalances(), credit];
    final gap = checkAccount(mp, all).gaps.single;
    final leads = gapPicture(mp, gap, all).leads.whereType<OwnMoveLead>();
    expect(leads.every((l) => !l.exact), isTrue);
  });
}
