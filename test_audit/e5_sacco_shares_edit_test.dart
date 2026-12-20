// E5: changing a SACCO's shares moves the account's OPENING balance by the
// difference. A contribution that bought those shares was already counted
// as a move into the SACCO, so the SACCO is counted twice, and every past
// balance of the account changes. Synthetic SACCO, paybill and receipts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/sacco_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/payees/payee_identifier.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

void main() {
  test('updating shares after a contribution bought them does not count '
      'the contribution twice', () async {
    final db = openTestDatabase();
    final transactions = DriftTransactionsRepository(db);
    final saccos = SaccoRepository(db);
    final journal = JournalRepository(db, clock: () => eat(2026, 12, 1));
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
    final id = await saccos.add(
      name: 'Mwangaza SACCO',
      currency: 'KES',
      paybill: '400 222',
      depositsMinor: kes(50000),
      sharesMinor: kes(10000),
      at: eat(2026, 11, 1, 9),
    );
    // 5,000 paid to the SACCO; the SACCO put it all into shares.
    await transactions.addNew([
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: eat(2026, 11, 10),
        amountMinor: kes(5000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        counterpartyKind: const Value(PayeeIdentifierKind.paybill),
        counterpartyValue: Value(
          PayeeIdentifier.paybill('MWANGAZA SACCO', '400222')!.value,
        ),
        counterpartyName: const Value('MWANGAZA SACCO'),
        receiptNo: const Value('TSA0000001'),
        source: TransactionSource.sms,
        messageHash: const Value('hash-TSA0000001'),
        dedupeKey: Value('TSA0000001|${kes(5000)}'),
      ),
    ]);
    Future<int> held() async {
      await journal.sync();
      return (await journal.balances())[(BookAccount.money(id), 'KES')] ?? 0;
    }

    expect(await held(), kes(65000), reason: 'setup: payment moved in');
    // The statement now shows deposits 50,000 and shares 15,000.
    await saccos.update(id, name: 'Mwangaza SACCO', sharesMinor: kes(15000));
    final after = await held();
    expect(
      after,
      kes(65000),
      reason: 'SACCO now reads ${after / 100}: the 5,000 is counted twice',
    );
  });
}
