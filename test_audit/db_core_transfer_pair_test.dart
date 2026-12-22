// DB architecture review T1 (core tables): own-transfer pair integrity.
//
// `transactions.transfer_pair_id` is a self-reference with no rule that
// the partner points back, nor that one row is the partner of only one
// other. `saveTransferPairs` (transactions_repository.dart:780-786) writes
// both sides of the new pair and never clears the old partner, so one
// inflow can become the other side of two outflows: a single economic
// event (money arriving once) represented as two own transfers.
//
// Each test asserts the CORRECT behaviour; a failure proves a defect.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

Future<int> _account(AppDatabase db, String name, AccountType type) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: name,
        type: type,
        openingDate: eat(2026, 10, 1),
      ),
    );

Future<int> _move(
  AppDatabase db,
  int account,
  int amount, {
  required bool inflow,
  required String receipt,
}) => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: eat(2026, 11, 20, 10),
        amountMinor: kes(amount),
        direction: inflow
            ? TransactionDirection.inflow
            : TransactionDirection.outflow,
        source: TransactionSource.sms,
        receiptNo: Value(receipt),
      ),
    );

/// Rows whose partner does not point back at them.
Future<List<int>> _oneSided(AppDatabase db) async => [
  for (final row
      in await db
          .customSelect(
            'SELECT t.id AS id FROM transactions t '
            'LEFT JOIN transactions p ON p.id = t.transfer_pair_id '
            'WHERE t.transfer_pair_id IS NOT NULL '
            'AND (p.id IS NULL OR p.transfer_pair_id IS NOT t.id)',
          )
          .get())
    row.read<int>('id'),
];

void main() {
  test('matching an inflow that is already paired never leaves the old '
      'partner pointing at it', () async {
    final db = openTestDatabase();
    final repo = DriftTransactionsRepository(db);
    final bank = await _account(db, 'EXAMPLE Bank', AccountType.bank);
    final sacco = await _account(db, 'EXAMPLE Sacco', AccountType.bank);
    final mpesa = await _account(db, 'EXAMPLE M-Pesa', AccountType.mpesa);
    final fromBank = await _move(
      db,
      bank,
      1000,
      inflow: false,
      receipt: 'TST0000001',
    );
    final fromSacco = await _move(
      db,
      sacco,
      1000,
      inflow: false,
      receipt: 'TST0000002',
    );
    final arrived = await _move(
      db,
      mpesa,
      1000,
      inflow: true,
      receipt: 'TST0000003',
    );

    await repo.match(fromBank, arrived);
    // The person picks the other outflow for the same arrival.
    await repo.match(fromSacco, arrived);

    expect(
      await _oneSided(db),
      isEmpty,
      reason:
          'one KES 1,000 arrival is now the other side of two outflows; '
          'the bank outflow still reads as an own transfer',
    );
  });

  test('the schema refuses a transfer pair that does not point back', () async {
    final db = openTestDatabase();
    final bank = await _account(db, 'EXAMPLE Bank', AccountType.bank);
    final mpesa = await _account(db, 'EXAMPLE M-Pesa', AccountType.mpesa);
    final a = await _move(db, bank, 500, inflow: false, receipt: 'TST1');
    final b = await _move(db, mpesa, 500, inflow: true, receipt: 'TST2');
    final c = await _move(db, bank, 500, inflow: false, receipt: 'TST3');
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [b, a],
    );
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [a, b],
    );
    // A second row claiming the same partner.
    await expectLater(
      db.customStatement(
        'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
        [b, c],
      ),
      throwsA(anything),
      reason:
          'no unique index on transfer_pair_id: two rows can share one '
          'partner',
    );
  });
}
