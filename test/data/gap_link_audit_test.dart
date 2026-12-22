// Audit B8: an entry the person adds for a gap (Add what's missing) is
// linked to the gap's item, never a guess from the gap's size. Synthetic
// data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/period_close.dart';

import '../helpers/test_app.dart';

int kes(int s) => s * 100;

void main() {
  late AppDatabase db;
  late LedgerControlsRepository controls;
  late int mpesa;
  late BalanceGap gap;
  final a = DateTime.utc(2026, 11, 10, 6);
  final c = DateTime.utc(2026, 11, 12, 6);

  Future<int> tx(DateTime at, {int? balance, bool manual = false}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: at,
          amountMinor: kes(100),
          direction: TransactionDirection.outflow,
          source: manual ? TransactionSource.manual : TransactionSource.sms,
          balanceAfterMinor: Value(balance),
        ),
      );

  LedgerEntry entry(int id, DateTime at, int balance) => LedgerEntry(
    id: id,
    accountId: mpesa,
    occurredAt: at,
    amountMinor: kes(100),
    direction: TransactionDirection.outflow,
    kind: TransactionKind.till,
    balanceAfterMinor: balance,
  );

  setUp(() async {
    db = openTestDatabase();
    controls = LedgerControlsRepository(db);
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
          ),
        );
    final first = await tx(a, balance: kes(5000));
    final last = await tx(c, balance: kes(3900));
    final to = entry(last, c, kes(3900));
    gap = BalanceGap(
      accountId: mpesa,
      from: entry(first, a, kes(5000)),
      to: to,
      expectedMinor: kes(4900),
      reportedMinor: kes(3900),
      between: [to],
      hints: const [GapHint(GapCause.missed)],
    );
  });

  test('an added entry explains the item it was added for', () async {
    final added = await tx(DateTime.utc(2026, 11, 11), manual: true);
    await controls.linkAdded(gap, currency: 'KES', transactionId: added, at: c);
    final row = (await controls.exceptions()).single;
    expect(row.status, 'explained');
    expect(row.resolutionTransactionId, added);
    expect(row.checkpointId, gap.to.id);
    expect(row.reason, isNull, reason: 'the person gave none');
    expect(
      await controls.exceptionFor(gap),
      isNull,
      reason: 'explained by an entry is not a "still waiting" or "ignore"',
    );
  });

  test("the person's answer stays; taking the entry back leaves it", () async {
    await controls.keepException(
      gap,
      currency: 'KES',
      choice: ExceptionChoice.stillWaiting,
      reason: 'Asked Safaricom',
      at: c,
    );
    final added = await tx(DateTime.utc(2026, 11, 11), manual: true);
    await controls.linkAdded(gap, currency: 'KES', transactionId: added, at: c);
    var row = (await controls.exceptions()).single;
    expect(row.status, 'open');
    expect(row.reason, 'Asked Safaricom');
    expect(row.resolutionTransactionId, added);

    await TransactionEdits(db, DriftTransactionsRepository(db)).delete(added);
    row = (await controls.exceptions()).single;
    expect(row.resolutionTransactionId, isNull);
    expect((await controls.exceptionFor(gap))?.reason, 'Asked Safaricom');
  });

  test(
    'an answer after the entry is taken back updates the same item',
    () async {
      final added = await tx(DateTime.utc(2026, 11, 11), manual: true);
      await controls.linkAdded(
        gap,
        currency: 'KES',
        transactionId: added,
        at: c,
      );
      await TransactionEdits(db, DriftTransactionsRepository(db)).delete(added);
      await controls.keepException(
        gap,
        currency: 'KES',
        choice: ExceptionChoice.ignored,
        reason: 'Small, not worth chasing',
        at: c,
      );
      final rows = await controls.exceptions();
      expect(rows, hasLength(1));
      expect(rows.single.status, 'written_off');
      expect(
        (await controls.exceptionFor(gap))?.reason,
        'Small, not worth chasing',
      );
    },
  );
}
