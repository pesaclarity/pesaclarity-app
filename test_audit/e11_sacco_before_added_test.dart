// E11 (candidate): a contribution paid to a SACCO's paybill before the
// SACCO was added stays a plain payment (its deposits already hold it),
// so in Personal, with no category, it counts as spending in that month.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/sacco_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/payees/payee_identifier.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

void main() {
  test('an October SACCO contribution is not October spending', () async {
    final db = openTestDatabase();
    final transactions = DriftTransactionsRepository(db);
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
    await transactions.addNew([
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: eat(2026, 10, 20),
        amountMinor: kes(3000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        counterpartyKind: const Value(PayeeIdentifierKind.paybill),
        counterpartyValue: Value(
          PayeeIdentifier.paybill('MWANGAZA SACCO', '400222')!.value,
        ),
        counterpartyName: const Value('MWANGAZA SACCO'),
        receiptNo: const Value('TSA0000009'),
        source: TransactionSource.sms,
        messageHash: const Value('hash-TSA0000009'),
        dedupeKey: Value('TSA0000009|${kes(3000)}'),
      ),
    ]);
    await SaccoRepository(db).add(
      name: 'Mwangaza SACCO',
      currency: 'KES',
      paybill: '400 222',
      depositsMinor: kes(53000),
      sharesMinor: 0,
      at: eat(2026, 11, 1, 9),
    );
    final entries = await transactions.ledgerEntries(
      from: eat(2026, 1, 1),
      to: eat(2027, 1, 1),
    );
    final pay = entries.singleWhere((e) => e.amountMinor == kes(3000));
    final october = YearMonth(2026, 10);
    final totals = LedgerTotals.of(
      entries,
      from: october.startInstant,
      to: october.endInstant,
    );
    expect(
      totals.spendingMinor,
      0,
      reason:
          'role ${roleOf(pay)}, October spending '
          '${totals.spendingMinor / 100}, saving ${totals.savingMinor / 100}',
    );
  });
}
