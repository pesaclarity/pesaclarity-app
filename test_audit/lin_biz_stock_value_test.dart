// L2 lineage: stock value has two sources, both printed in the same
// business report export.
//   Stock screen (stock_screen.dart:55) and the report's Stock section
//     (report_content.dart:328-335): Σ items.stockMilli × averageCost,
//     rounded once per item (Item.valueMinor, stock.dart:56) — a persisted
//     cache in `items`.
//   Balance sheet (business_report.dart:268, report_content.dart:286/474):
//     journal Stock account = Σ stock_moves.costMinor, each move rounded on
//     its own (stock_repository.dart count/sold/add).
// Fractional quantities round differently on each path, and the drift
// accumulates with every move.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/repositories/stock_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';

import '../test/helpers/lin_biz_helpers.dart';

void main() {
  test('ten small spoilage counts: screen and balance sheet agree', () async {
    final db = await businessDb();
    final stock = DriftStockRepository(db);
    final id = await stock.add(
      kind: ItemKind.product,
      name: 'Sample beans',
      unit: 'kg',
      costMinor: 33,
      stockMilli: 2000,
      at: linNow.subtract(const Duration(days: 20)),
    );
    for (var i = 0; i < 10; i++) {
      await stock.count(
        id,
        countedMilli: 2000 - 100 * (i + 1),
        reason: CountReason.spoiled,
        at: linNow.subtract(Duration(days: 10 - i)),
      );
    }
    final screen = (await stock.items()).single.valueMinor;
    final books = await linContainer(db).read(booksProvider.future);
    // 1 kg left at 0.33 a kg.
    expect(screen, 33);
    expect(
      books.balanceOf(BookAccount.stock, currency: 'KES'),
      screen,
      reason: 'each 0.1 kg write-off rounds 3.3 down to 3',
    );
  });
}
