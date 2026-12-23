// L2 lineage: "Profit this month" in a business space has two engines.
//   Home top card (home_screen.dart:729 _summaryFor): businessProfitProvider
//     -> profitAndLoss(booksProvider) -> journal (accrual; consulting
//     revenue on issue; a linked receipt's income replaced, doc 18 §7.3).
//   Pay yourself sheet (records_sheets.dart:963) and every non-business
//     space's Home: spaceSummaryProvider -> SpaceSummary.of(categoryEntries)
//     -> role path over transactions (cash; no consulting postings).
// Both are headed SpaceSummary.headline = "Profit this month". For the
// same space, period and currency they must agree (or the sheet must be
// relabelled as a different, defined metric).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/business_insights/application/business_report_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/lin_biz_helpers.dart';

const _stall = Space(
  id: 'lin-biz',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

Future<({int books, int summary})> profits(AppDatabase db) async {
  final c = linContainer(
    db,
    extra: [activeSpaceProvider.overrideWithValue(_stall)],
  );
  final pnl = await c.read(
    businessProfitProvider(ReportPeriod.thisMonth(linToday)).future,
  );
  final summary = (await c.read(spaceSummaryProvider.future))!;
  expect(summary.headline, 'Profit this month');
  return (books: pnl.profitMinor, summary: summary.figureMinor);
}

void main() {
  test('an invoice issued this month, unpaid', () async {
    final db = await businessDb();
    await issueKesInvoice(db, issueOn: CalendarDate(2026, 11, 5));
    final p = await profits(db);
    expect(p.books, 10000000, reason: 'accrual: revenue on issue');
    expect(p.summary, p.books, reason: 'Pay yourself sheet reads 0');
  });

  test('October invoice paid in November into the bank', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(
      db,
      workOn: CalendarDate(2026, 10, 2),
      issueOn: CalendarDate(2026, 10, 31),
    );
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingBalanceMinor: const Value(0),
            openingDate: eat(2026, 10, 1, 0),
          ),
        );
    final sales = await (db.select(
      db.categories,
    )..where((c) => c.key.equals(salesCategoryKey))).getSingle();
    final t = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: eat(2026, 11, 20),
            amountMinor: 10000000,
            direction: TransactionDirection.inflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(sales.id),
          ),
        );
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    final p = await profits(db);
    expect(p.books, 0, reason: 'revenue was October; cash clears owed');
    expect(p.summary, p.books, reason: 'role path counts the cash again');
  });
}
