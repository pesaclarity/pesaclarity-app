// E11: a contribution paid to a SACCO before the SACCO was added is money
// put into savings, in the journal as in totals, once the SACCO is added.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/sacco_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/payees/payee_identifier.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  test('the journal reposts the payment as savings when the SACCO is '
      'added', () async {
    final db = openTestDatabase();
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 1, 1),
            openingBalanceMinor: Value(kes(50000)),
            institutionId: const Value('mpesa'),
          ),
        );
    await DriftTransactionsRepository(db).addNew([
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: eat(2026, 10, 20),
        amountMinor: kes(3000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        counterpartyKind: const Value(PayeeIdentifierKind.paybill),
        counterpartyValue: Value(
          PayeeIdentifier.paybill('EXAMPLE SACCO', '400333')!.value,
        ),
        counterpartyName: const Value('EXAMPLE SACCO'),
        receiptNo: const Value('TSB0000001'),
        source: TransactionSource.sms,
        dedupeKey: Value('TSB0000001|${kes(3000)}'),
      ),
    ]);
    final journal = JournalRepository(db);
    Future<int> held(BookAccount account) async {
      await journal.sync();
      return (await journal.balances())[(account, 'KES')] ?? 0;
    }

    expect(await held(BookAccount.uncategorisedSpending), kes(3000));
    await SaccoRepository(db).add(
      name: 'Example SACCO',
      currency: 'KES',
      paybill: '400 333',
      depositsMinor: kes(53000),
      sharesMinor: 0,
      at: eat(2026, 11, 1, 9),
    );
    expect(await held(BookAccount.uncategorisedSpending), 0);
    expect(await held(BookAccount.savings), kes(3000));
    expect(await held(BookAccount.money(mpesa)), kes(47000));
  });
}
