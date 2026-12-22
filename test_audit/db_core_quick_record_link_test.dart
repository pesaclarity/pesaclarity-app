// DB architecture review T1 (core tables): QuickRecords as a second
// monetary record of a transaction.
//
// "Customer paid" (sales_providers.dart:385-400 `customerPaidBy`) makes a
// new gotPaid quick record and links it to the chosen transaction.
// `link` (quick_records_repository.dart:466-472) checks only that the
// record is unlinked, not that the transaction is; nothing in the schema
// stops it either. Each link writes LoanPayments rows (`takeOffOwed`,
// :658-693) that carry no transaction id, so the customer's debt falls
// once per link: one receipt, two repayments.
//
// Each test asserts the CORRECT behaviour; a failure proves a defect.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/quick_records_repository.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

void main() {
  test('marking the same receipt "customer paid" twice takes it off what '
      'they owe once', () async {
    final db = openTestDatabase();
    final records = DriftQuickRecordsRepository(db);
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 10, 1),
          ),
        );
    final cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE Drawer',
            type: AccountType.cash,
            openingDate: eat(2026, 10, 1),
          ),
        );
    final category = (await db.select(db.categories).get()).first.id;
    // EXAMPLE Customer owes 2,000 from goods on credit.
    await db
        .into(db.lentLoans)
        .insert(
          LentLoansCompanion.insert(
            person: 'EXAMPLE Customer',
            amountMinor: kes(2000),
            lentOn: eat(2026, 11, 1),
          ),
        );
    final receipt = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 11, 20, 14),
            amountMinor: kes(500),
            direction: TransactionDirection.inflow,
            source: TransactionSource.sms,
            receiptNo: const Value('TST7770001'),
          ),
        );

    // customerPaidBy(receipt, 'EXAMPLE Customer'), twice.
    for (var i = 0; i < 2; i++) {
      final id = await records.gotPaid(
        at: eat(2026, 11, 20, 14),
        amountMinor: kes(500),
        method: SalePaymentMethod.mpesa,
        customer: 'EXAMPLE Customer',
        categoryId: category,
        cashAccountId: cash,
      );
      await records.link(id, receipt);
    }

    final repaid = [
      for (final p in await db.select(db.loanPayments).get()) p.amountMinor,
    ].fold(0, (a, b) => a + b);
    final linked = (await (db.select(
      db.quickRecords,
    )..where((r) => r.transactionId.equals(receipt))).get()).length;
    expect(
      (repaid: repaid, linked: linked),
      (repaid: kes(500), linked: 1),
      reason: 'one KES 500 receipt must repay KES 500 once',
    );
  });
}
