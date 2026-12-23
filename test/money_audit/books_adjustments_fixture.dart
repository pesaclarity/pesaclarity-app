import 'package:drift/drift.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/currency/currency_service.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/quick_records_repository.dart';
import 'package:pesaclarity/src/data/repositories/sales_repository.dart';
import 'package:pesaclarity/src/data/repositories/stock_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/adjustment_postings.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/categories/default_categories.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';

// Shared by the adjustment equivalence and closed-period tests: seeding
// the five kinds of record the journal now posts (credit sales, credit
// purchases, stock moves, withheld tax, loan interest adjustments), and
// the Books built the old way, with those added at read time. Synthetic
// data only.

/// Seeds the five kinds of record on [db].
class AdjustmentSeed {
  AdjustmentSeed(this.db);

  final AppDatabase db;
  int? _item;

  Future<int> salesCategory() => DriftSalesRepository(db).salesCategoryId();

  Future<int> costCategory() async => (await db.select(db.categories).get())
      .firstWhere((c) => c.type == CategoryType.expense)
      .id;

  /// A sale on credit; returns the credit payment's id.
  Future<int> creditSale(
    DateTime at,
    int minor, {
    String currency = 'KES',
  }) async {
    final sale = await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            soldAt: at,
            totalMinor: minor,
            currency: Value(currency),
          ),
        );
    final loan = await db
        .into(db.lentLoans)
        .insert(
          LentLoansCompanion.insert(
            person: 'Customer Sample',
            amountMinor: minor,
            currency: Value(currency),
            lentOn: at,
          ),
        );
    return db
        .into(db.salePayments)
        .insert(
          SalePaymentsCompanion.insert(
            saleId: sale,
            method: SalePaymentMethod.credit,
            amountMinor: minor,
            lentLoanId: Value(loan),
          ),
        );
  }

  Future<int> _debt(String currency, DebtType type) => db
      .into(db.debts)
      .insert(
        DebtsCompanion.insert(
          lender: 'Lender Sample',
          type: type,
          currency: Value(currency),
          startingBalanceMinor: 0,
        ),
      );

  /// A cost bought on credit; returns the record's id.
  Future<int> creditPurchase(DateTime at, int minor) async => db
      .into(db.quickRecords)
      .insert(
        QuickRecordsCompanion.insert(
          kind: QuickRecordKind.bought,
          at: at,
          amountMinor: minor,
          method: SalePaymentMethod.credit,
          categoryId: Value(await costCategory()),
          debtId: Value(await _debt('KES', DebtType.family)),
        ),
      );

  /// A stock move; returns its id.
  Future<int> stockMove(
    DateTime at,
    int cost, {
    StockMoveKind kind = StockMoveKind.counted,
    int quantityMilli = -1000,
    CountReason? reason = CountReason.spoiled,
  }) async {
    final item = _item ??= await db
        .into(db.items)
        .insert(ItemsCompanion.insert(kind: ItemKind.product, name: 'Soap'));
    return db
        .into(db.stockMoves)
        .insert(
          StockMovesCompanion.insert(
            itemId: item,
            at: at,
            kind: kind,
            quantityMilli: quantityMilli,
            costMinor: cost,
            reason: Value(reason),
          ),
        );
  }

  /// Tax a client withheld; returns its id.
  Future<int> withheld(DateTime at, int minor, {String currency = 'KES'}) => db
      .into(db.withheldTaxes)
      .insert(
        WithheldTaxesCompanion.insert(
          person: 'Client Sample',
          amountMinor: minor,
          currency: Value(currency),
          at: at,
        ),
      );

  /// A loan interest adjustment; returns its id.
  Future<int> interest(
    DateTime at,
    int minor, {
    String currency = 'KES',
  }) async => db
      .into(db.debtInterestAdjustments)
      .insert(
        DebtInterestAdjustmentsCompanion.insert(
          debtId: await _debt(currency, DebtType.bankLoan),
          onDate: at,
          amountMinor: minor,
          reason: 'Lender statement',
          lenderBalanceMinor: minor,
          appBalanceMinor: 0,
          createdAt: at,
        ),
      );
}

extension MoreSeeds on AdjustmentSeed {
  /// Stock bought to sell, paid by a transaction on [accountId]; returns
  /// the transaction's id.
  Future<int> restock(
    DateTime at,
    int minor,
    int accountId, {
    String currency = 'KES',
  }) async {
    final t = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: accountId,
            occurredAt: at,
            amountMinor: minor,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
            currency: Value(currency),
            categoryOverrideId: Value(await costCategory()),
          ),
        );
    final item = await db
        .into(db.items)
        .insert(ItemsCompanion.insert(kind: ItemKind.product, name: 'Stock'));
    await db
        .into(db.quickRecords)
        .insert(
          QuickRecordsCompanion.insert(
            kind: QuickRecordKind.bought,
            at: at,
            amountMinor: minor,
            method: SalePaymentMethod.cash,
            currency: Value(currency),
            categoryId: Value(await costCategory()),
            itemId: Value(item),
            transactionId: Value(t),
          ),
        );
    return t;
  }

  /// A loan payment made by hand with an interest part; returns its id.
  Future<int> handInterest(
    DateTime at,
    int interest, {
    String currency = 'KES',
  }) async {
    final debt = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Lender Sample',
            type: DebtType.bankLoan,
            currency: Value(currency),
            startingBalanceMinor: 0,
          ),
        );
    return db
        .into(db.loanPayments)
        .insert(
          LoanPaymentsCompanion.insert(
            debtId: Value(debt),
            paidOn: at,
            amountMinor: interest * 4,
            interestPartMinor: Value(interest),
          ),
        );
  }

  /// Money a customer owed before the records; returns the loan's id.
  Future<int> owedToYouBefore(DateTime at, int minor) => db
      .into(db.lentLoans)
      .insert(
        LentLoansCompanion.insert(
          person: 'Customer Before',
          amountMinor: minor,
          lentOn: at,
        ),
      );

  /// Money owed to a supplier before the records; returns the debt's id.
  Future<int> owedToSupplierBefore(int minor) => db
      .into(db.debts)
      .insert(
        DebtsCompanion.insert(
          lender: 'Supplier Before',
          type: DebtType.supplier,
          startingBalanceMinor: minor,
        ),
      );
}

/// The kinds as the Books used to add them at read time, copied from
/// `Books.of` before they moved into the journal (memo-less, as then).
///
/// [converter] is the app's converter, which the old books read stock
/// bought to sell with (`transactionsRepositoryProvider`).
Future<List<JournalEntry>> legacyAdjustments(
  AppDatabase db, {
  CurrencyConverter? converter,
}) async {
  final categories = await db.select(db.categories).get();
  final sales = categories.where((c) => c.key == 'sales').firstOrNull;
  final business = await db.spaceKind() == SpaceKind.business;
  BookAccount interestAccount() {
    for (final c in categories) {
      if (c.key == loanInterestCategoryKey) {
        return BookAccount.category(c.id, income: false);
      }
    }
    return BookAccount.uncategorisedSpending;
  }

  final out = <JournalEntry>[];
  final categoryMap = {for (final c in categories) c.id: c};
  // Stock bought to sell, as `Books.of` posted it from its transactions.
  final restocks = await DriftQuickRecordsRepository(db).restockTransactions();
  if (restocks.isNotEmpty) {
    for (final e in await DriftTransactionsRepository(
      db,
      converter: converter ?? await CurrencyService.storedConverter(db),
    ).ledgerEntries(from: DateTime.utc(1970), to: DateTime.utc(9999))) {
      if (!restocks.contains(e.id) || roleOf(e) != LedgerRole.spending) {
        continue;
      }
      final category = e.categoryId;
      final account = category != null && categoryMap.containsKey(category)
          ? BookAccount.category(category, income: false)
          : BookAccount.uncategorisedSpending;
      final minor = e.isOutflow ? e.amountMinor : -e.amountMinor;
      out.add(
        JournalEntry(
          source: JournalSource.restock,
          sourceId: e.id,
          at: e.occurredAt,
          currency: e.currency,
          lines: [
            JournalLine(BookAccount.stock, minor),
            JournalLine(account, -minor),
          ],
        ),
      );
    }
  }
  for (final e in await handPaymentInterest(
    db,
    from: DateTime.utc(1970),
    to: DateTime.utc(9999),
  )) {
    final paymentId = e.handPaymentId;
    if (paymentId == null || e.amountMinor <= 0) continue;
    out.add(
      JournalEntry(
        source: JournalSource.handPayment,
        sourceId: paymentId,
        at: e.occurredAt,
        currency: e.currency,
        lines: [
          JournalLine(interestAccount(), e.amountMinor),
          JournalLine(BookAccount.openingBalances, -e.amountMinor),
        ],
      ),
    );
  }
  if (business) {
    final accounts = await DriftAccountsRepository(db)
        .openings(betweenSpaces: true);
    final start = accounts.isEmpty
        ? DateTime.utc(1970)
        : accounts
              .map((a) => a.openingDate)
              .reduce((a, b) => a.isBefore(b) ? a : b);
    for (final o in await DriftQuickRecordsRepository(
      db,
    ).owedBefore(suppliersAt: start)) {
      final owed = o.toYou
          ? BookAccount.owedToYou
          : BookAccount.owedToSuppliers;
      final sign = o.toYou ? 1 : -1;
      out.add(
        JournalEntry(
          source: JournalSource.owedBefore,
          sourceId: o.sourceId,
          at: o.at,
          currency: o.currency,
          lines: [
            JournalLine(owed, sign * o.amountMinor),
            JournalLine(BookAccount.openingBalances, -sign * o.amountMinor),
          ],
        ),
      );
    }
  }
  for (final m in await DriftStockRepository(db).stockEntries()) {
    final other = switch (m.kind) {
      StockMoveKind.opening => BookAccount.openingBalances,
      StockMoveKind.sold => BookAccount.costOfSales,
      StockMoveKind.counted when m.reason == CountReason.miscounted =>
        BookAccount.balanceDifferences,
      StockMoveKind.counted ||
      StockMoveKind.restocked => BookAccount.stockLosses,
    };
    final cost = m.up ? m.costMinor : -m.costMinor;
    out.add(
      JournalEntry(
        source: JournalSource.stock,
        sourceId: m.moveId,
        at: m.at,
        currency: 'KES',
        lines: [
          JournalLine(BookAccount.stock, cost),
          JournalLine(other, -cost),
        ],
      ),
    );
  }
  for (final a in await DriftDebtsRepository(db).interestPostings()) {
    if (a.amountMinor <= 0) continue;
    out.add(
      JournalEntry(
        source: JournalSource.interestAdjustment,
        sourceId: a.id,
        at: a.at,
        currency: a.currency,
        memo: a.reason,
        lines: [
          JournalLine(interestAccount(), a.amountMinor),
          JournalLine(BookAccount.borrowed, -a.amountMinor),
        ],
      ),
    );
  }
  if (sales != null) {
    for (final c in await DriftSalesRepository(
      db,
    ).creditSales(salesCategoryId: sales.id)) {
      out.add(
        JournalEntry(
          source: JournalSource.creditSale,
          sourceId: c.paymentId,
          at: c.at,
          currency: c.currency,
          lines: [
            JournalLine(BookAccount.owedToYou, c.amountMinor),
            JournalLine(
              BookAccount.category(c.salesCategoryId, income: true),
              -c.amountMinor,
            ),
          ],
        ),
      );
    }
  }
  for (final p in await DriftQuickRecordsRepository(db).creditPurchases()) {
    out.add(
      JournalEntry(
        source: JournalSource.creditPurchase,
        sourceId: p.recordId,
        at: p.at,
        currency: p.currency,
        lines: [
          JournalLine(
            p.toStock
                ? BookAccount.stock
                : BookAccount.category(p.categoryId, income: false),
            p.amountMinor,
          ),
          JournalLine(BookAccount.owedToSuppliers, -p.amountMinor),
        ],
      ),
    );
  }
  if (business) {
    for (final w in await DriftTaxRepository(db).bookEntries()) {
      out.add(
        JournalEntry(
          source: JournalSource.withheld,
          sourceId: w.sourceId,
          at: w.at,
          currency: w.currency,
          // Owner decision (23 Dec 2026, DB-31): every withholding follows
          // one rule, a Withholding tax credit; what the earlier books put
          // on Tax moves to the credit in the open month (version 102).
          lines: [
            JournalLine(
              const BookAccount.fixed(BookAccountKind.withholdingTaxCredit),
              w.amountMinor,
            ),
            JournalLine(BookAccount.owedToYou, -w.amountMinor),
          ],
        ),
      );
    }
  }
  return out;
}

/// Books over [journal] alone.
Books booksOf(Iterable<JournalEntry> journal) => Books.of(
  const [],
  accounts: const [],
  categories: const {},
  journal: journal,
);

/// Every statement line of [b] for [period] in [currency]: each account's
/// movement in the period, each account's balance at its end, the profit
/// and loss lines and the balance summary.
Map<String, int> statementLines(
  Books b,
  ReportPeriod period,
  String currency,
  Map<int, String> names,
) {
  final from = period.from.startInstant;
  final to = period.to.startInstant;
  final tb = b.trialBalance(currency: currency, to: to);
  final pnl = profitAndLoss(
    b,
    period,
    categoryNames: names,
    currency: currency,
  );
  final sheet = balanceSummary(b, period, currency: currency);
  return {
    for (final MapEntry(key: a, value: v) in tb.entries)
      if (v != 0) 'balance ${a.key}': v,
    for (final a in tb.keys)
      if (b.balanceOf(a, currency: currency, from: from, to: to) case final v
          when v != 0)
        'moved ${a.key}': v,
    for (final l in pnl.income) 'income ${l.name}': l.amountMinor,
    for (final l in pnl.costs) 'cost ${l.name}': l.amountMinor,
    'money': sheet.moneyMinor,
    'withOwner': sheet.withOwnerMinor,
    'owedToYou': sheet.owedToYouMinor,
    'owedToSuppliers': sheet.owedToSuppliersMinor,
    'stock': sheet.stockMinor,
    'paidYourself': sheet.paidYourselfMinor,
    'putIn': sheet.putInMinor,
  };
}

/// The journal without the adjustment entries, as it was stored before.
List<JournalEntry> withoutAdjustments(Iterable<JournalEntry> journal) => [
  for (final e in journal)
    if (!adjustmentSources.contains(e.source)) e,
];
