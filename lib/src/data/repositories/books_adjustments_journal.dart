import '../../domain/books/adjustment_postings.dart';
import '../../domain/books/books.dart';
import '../../domain/spaces/space.dart';
import '../../domain/spaces/space_categories.dart';
import '../database/app_database.dart';
import 'debts_repository.dart';
import 'journal_fingerprint.dart';
import 'quick_records_repository.dart';
import 'sales_repository.dart';
import 'stock_repository.dart';
import 'tax_repository.dart';

/// What the space journal takes from records other than transactions:
/// credit sales, credit purchases, stock moves, withheld tax (a business
/// only) and loan interest adjustments, as journal entries with
/// deterministic identities ([adjustmentIdentity]).
class BooksAdjustmentsJournal {
  BooksAdjustmentsJournal(this._db);

  final AppDatabase _db;

  /// Every table the entries are read from ([wanted]).
  static const dependencies = [
    'categories',
    'sales',
    'sale_payments',
    'invoices',
    'quick_records',
    'stock_moves',
    'withheld_taxes',
    'debts',
    'debt_interest_adjustments',
  ];

  /// A fingerprint of everything [wanted] depends on.
  Future<String> signature() async => tablesFingerprint(
    _db,
    dependencies,
    extra: ['kind=${(await _db.spaceKind()).name}'],
  );

  /// The entries wanted now, in a fixed order.
  Future<List<JournalEntry>> wanted() async {
    final categories = await _db.select(_db.categories).get();
    final sales = categories
        .where((c) => c.key == salesCategoryKey)
        .firstOrNull;
    final business = await _db.spaceKind() == SpaceKind.business;
    return adjustmentEntries(
      categories: {
        for (final c in categories) c.id: (key: c.key, type: c.type),
      },
      credits: sales == null
          ? const []
          : await DriftSalesRepository(_db)
                .creditSales(salesCategoryId: sales.id),
      purchases: await DriftQuickRecordsRepository(_db).creditPurchases(),
      stock: await DriftStockRepository(_db).stockEntries(),
      withheld: business
          ? await DriftTaxRepository(_db).bookEntries()
          : const [],
      interestAdjustments: await DriftDebtsRepository(_db).interestPostings(),
    );
  }
}
