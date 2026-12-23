// DB-34: the business report's cash book (PDF and CSV export) counts the
// money on the owner's line, as the Money screen does. Figures worked
// out by hand. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/features/business_insights/application/business_report_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/lin_biz_helpers.dart';

void main() {
  test('till 3,000 in; owner\'s line 2,000 in and 500 out: the export '
      'shows 5,000 in and 500 out', () async {
    final db = await businessDb();
    Future<int> account(String name, AccountType type) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingBalanceMinor: const Value(0),
            openingDate: eat(2026, 11, 1, 0),
          ),
        );
    final till = await account('Shop M-Pesa', AccountType.mpesa);
    final owner = await account("Owner's M-Pesa", AccountType.ownersAccount);
    Future<void> add(int account, int day, int shillings, bool inflow) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: eat(2026, 11, day),
            amountMinor: kes(shillings),
            direction: inflow
                ? TransactionDirection.inflow
                : TransactionDirection.outflow,
            source: TransactionSource.manual,
          ),
        );
    await add(till, 10, 3000, true);
    await add(owner, 12, 2000, true);
    await add(owner, 14, 500, false);
    final book = await linContainer(db)
        .read(reportCashBookProvider(ReportPeriod.thisMonth(linToday)).future);
    expect(book.days.fold(0, (s, d) => s + d.inMinor), kes(5000));
    expect(book.days.fold(0, (s, d) => s + d.outMinor), kes(500));
  });
}
