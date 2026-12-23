// E1 end to end: a typed savings balance that includes a deposit the app
// never saw becomes an income transaction ("Chumz interest") that Home,
// Insights and tax count. Synthetic employer, paybill and receipts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  test(
    'a deposit made from a bank (no M-Pesa message) is not income',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final mpesa = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: DateTime.utc(2026, 8),
              institutionId: const Value('mpesa'),
            ),
          );
      await DriftTransactionsRepository(db).addNew([
        for (final month in [8, 9, 10])
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, month, 26, 6),
            amountMinor: 1000000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.paybill),
            source: TransactionSource.sms,
            counterpartyKind: const Value(PayeeIdentifierKind.paybill),
            counterpartyValue: const Value('NABO CAPITAL LTD C2B#CH12345'),
            counterpartyName: const Value('NABO CAPITAL LTD C2B'),
            receiptNo: Value('TKP000000$month'),
            dedupeKey: Value('TKP000000$month|1000000'),
          ),
      ]);
      final savings = DriftSavingsRepository(db);
      final id = (await savings.add(
        chumz,
        at: DateTime.utc(2026, 11),
      )).accountId;
      final pocket = (await savings.account(id))!.pockets.single.id;
      // 1 Nov: exactly what was paid in (30,000).
      await savings.updateBalances(
        id,
        balanceByPocket: {pocket: 3000000},
        at: DateTime.utc(2026, 11, 1, 6),
      );
      // 20 Nov: 20,000 was paid in from a bank (no message the app reads),
      // and 150 of real interest. Typed 50,150.
      await savings.updateBalances(
        id,
        balanceByPocket: {pocket: 5015000},
        at: DateTime.utc(2026, 11, 20, 6),
      );
      await savings.dispose();

      final entries = await DriftTransactionsRepository(db)
          .ledgerEntries(from: DateTime.utc(2026), to: DateTime.utc(2027));
      final november = YearMonth(2026, 11);
      final totals = LedgerTotals.of(
        entries,
        from: november.startInstant,
        to: november.endInstant,
        currency: 'KES',
      );
      expect(
        totals.incomeMinor,
        lessThanOrEqualTo(15000),
        reason:
            'November income ${totals.incomeMinor / 100}: the bank '
            'deposit became interest income',
      );
    },
  );
}
