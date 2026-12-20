// Audit B: how gaps are "explained" and whether repairs keep a trail.
// Synthetic data only. Each test asserts the CORRECT behaviour.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/balances_repair.dart';
import 'package:pesaclarity/src/domain/home/home_health.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/gap_leads.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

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
  direction: inflow ? TransactionDirection.inflow : TransactionDirection.outflow,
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

  test('B10 a coincidental hint does not make a large unexplained gap '
      '"explained" in Financial health', () {
    // An unrecorded KES 10,000 receipt. An unrelated KES 5,000 payment in
    // between happens to be half the gap, so "recorded the wrong way
    // round" matches arithmetically.
    final history = [
      e(1, eat(2026, 11, 10, 9), kes(100), balance: kes(20000)),
      e(2, eat(2026, 11, 11, 9), kes(5000)),
      e(3, eat(2026, 11, 12, 9), kes(100), balance: kes(24900)),
    ];
    final gap = checkAccount(account, history).latestGap!;
    expect(gap.gapMinor, kes(10000));
    expect(gap.hints.first.cause, GapCause.wrongDirection);
    expect(
      significanceOf(gap, 'KES'),
      GapSignificance.significant,
      reason: 'a KES 10,000 gap is called explained on arithmetic alone',
    );
  });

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
      e(4, eat(2026, 11, 11, 9), kes(2000), inflow: true,
          kind: TransactionKind.received),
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

  test('B11 repairs that remove stored transactions keep a trail', () async {
    final db = openTestDatabase();
    final acct = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
          ),
        );
    for (var i = 0; i < 2; i++) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: acct,
              occurredAt: DateTime.utc(2026, 11, 10, 6),
              amountMinor: kes(700),
              direction: TransactionDirection.outflow,
              source: TransactionSource.sms,
              receiptNo: const Value('TST0000001'),
              messageHash: const Value('hash-1'),
            ),
          );
    }
    final removed = await removeMessageCopies(db);
    expect(removed, 1);
    final kept = await db.select(db.deletedTransactions).get();
    expect(
      kept,
      isNotEmpty,
      reason: 'a stored transaction was hard-deleted by an automatic repair '
          'with no record of what was removed or why',
    );
  });
}
