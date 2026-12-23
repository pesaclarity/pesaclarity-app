// L2 lineage: exports against the screens they summarise.
//
// 1. Cash book. Money screen: cashBookProvider
//    (cash_book_providers.dart:23-25) reads accounts with
//    openings(betweenSpaces: true). The business report's cash book, which
//    the PDF and CSV export render (report_maker.dart:61 ->
//    report_content.dart cashBook sections), reads reportCashBookProvider
//    (business_report_providers.dart:221) with openings() — which drops
//    heldForSpace, paidBySpace AND ownersAccount
//    (enums.dart:37 isBetweenSpaces). CashBook.of shows the business's
//    sales and costs on the owner's accounts (decision 0027,
//    cash_book.dart:92-99) only when those accounts are passed in. So a sale
//    taken on the owner's line is on screen and missing from the export.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/books/cash_book.dart';
import 'package:pesaclarity/src/features/books/application/cash_book_providers.dart';
import 'package:pesaclarity/src/features/business_insights/application/business_report_providers.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/lin_biz_helpers.dart';

int _in(CashBook b) => b.days.fold(0, (s, d) => s + d.inMinor);
int _out(CashBook b) => b.days.fold(0, (s, d) => s + d.outMinor);

void main() {
  test(
    'a sale on the owner\'s line: screen and export cash book agree',
    () async {
      final db = await businessDb();
      final till = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Shop M-Pesa',
              type: AccountType.mpesa,
              openingBalanceMinor: const Value(0),
              openingDate: eat(2026, 11, 1, 0),
            ),
          );
      final owner = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: "Owner's M-Pesa",
              type: AccountType.ownersAccount,
              openingBalanceMinor: const Value(0),
              openingDate: eat(2026, 11, 1, 0),
            ),
          );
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

      final c = linContainer(db);
      final period = ReportPeriod.thisMonth(linToday);
      final screen = await c.read(cashBookProvider(period.from).future);
      final export = await c.read(reportCashBookProvider(period).future);
      // Control: the screen shows both lines.
      expect(_in(screen), kes(5000));
      expect(_in(export), _in(screen), reason: 'export drops the owner line');
      expect(_out(export), _out(screen));
    },
  );
}
