// DB-8: "Profit this month" in a business is the books' figure wherever
// it shows: Home, the Pay yourself sheet (spaceSummaryProvider) and
// Insights (businessProfitProvider). Figures worked out by hand.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/spaces/space_summary.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/business_insights/application/business_report_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/lin_biz_helpers.dart';

const _studio = Space(
  id: 'studio',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

Future<SpaceSummary?> _read(ProviderContainer c) {
  final sub = c.listen(spaceSummaryProvider.future, (_, _) {});
  addTearDown(sub.close);
  return sub.read();
}

void main() {
  test('invoice 100,000 issued 5 Nov, paid 20 Nov as 94,500 cash, 5,000 '
      'withheld and a 500 charge: profit 99,500 on every screen', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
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
            amountMinor: 9450000,
            direction: TransactionDirection.inflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(sales.id),
          ),
        );
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 9450000,
      withheldMinor: 500000,
      bankChargeMinor: 50000,
      transactionId: t,
    );
    final c = linContainer(
      db,
      extra: [activeSpaceProvider.overrideWithValue(_studio)],
    );
    final summary = (await _read(c))!;
    final pnl = await c.read(
      businessProfitProvider(ReportPeriod.thisMonth(linToday)).future,
    );
    // Fees 100,000 earned on issue; the bank charge of 500 a cost; the
    // withholding a tax credit, not a cost; the cash settles Owed to you.
    expect(summary.inMinor, 10000000);
    expect(summary.outMinor, 50000);
    expect(summary.figureMinor, 9950000);
    expect(pnl.profitMinor, 9950000);
  });

  test('a cash sale of 3,000 and a 1,000 cost: profit 2,000', () async {
    final db = await businessDb();
    final till = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Till',
            type: AccountType.mpesa,
            openingBalanceMinor: const Value(0),
            openingDate: eat(2026, 10, 1, 0),
          ),
        );
    Future<int> category(String key) async => (await (db.select(
      db.categories,
    )..where((c) => c.key.equals(key))).getSingle()).id;
    Future<void> add(int minor, bool inflow, int categoryId) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: till,
            occurredAt: eat(2026, 11, 12),
            amountMinor: minor,
            direction: inflow
                ? TransactionDirection.inflow
                : TransactionDirection.outflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(categoryId),
          ),
        );
    await add(300000, true, await category(salesCategoryKey));
    await add(100000, false, await ensureCategory(db, stockSeed));
    final c = linContainer(
      db,
      extra: [activeSpaceProvider.overrideWithValue(_studio)],
    );
    final summary = (await _read(c))!;
    expect(summary.figureMinor, 200000);
  });
}
