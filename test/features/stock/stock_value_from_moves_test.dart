// DB-35: stock value comes from the stock moves, as the balance sheet's
// Stock does; the cached quantity times average cost is only a check.
// Each move costs the change in rounded value, so moves add up exactly.
// Figures worked out by hand. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/stock_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/stock/stock.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';

import '../../helpers/lin_biz_helpers.dart';

void main() {
  late AppDatabase db;
  late DriftStockRepository stock;

  setUp(() async {
    db = await businessDb();
    stock = DriftStockRepository(db);
  });

  Future<int> beans({required int costMinor, required int stockMilli}) =>
      stock.add(
        kind: ItemKind.product,
        name: 'Sample beans',
        unit: 'kg',
        costMinor: costMinor,
        stockMilli: stockMilli,
        at: linNow.subtract(const Duration(days: 20)),
      );

  Future<int> booksStock() async =>
      (await linContainer(db).read(booksProvider.future))
          .balanceOf(BookAccount.stock, currency: 'KES');

  test('2 kg at 0.33, ten 0.1 kg write-offs: 1 kg left worth 0.33 on the '
      'Stock screen and in the books', () async {
    final id = await beans(costMinor: 33, stockMilli: 2000);
    for (var i = 0; i < 10; i++) {
      await stock.count(
        id,
        countedMilli: 2000 - 100 * (i + 1),
        reason: CountReason.spoiled,
        at: linNow.subtract(Duration(days: 10 - i)),
      );
    }
    final item = (await stock.items()).single;
    expect(item.valueMinor, 33);
    expect(item.valueDisagrees, isFalse);
    expect(await booksStock(), 33);
    // The write-offs together cost 0.66 - 0.33 = 0.33.
    final losses = [
      for (final m in await stock.moves(id))
        if (m.kind == StockMoveKind.counted) m.costMinor,
    ];
    expect(losses.fold(0, (s, c) => s + c), 33);
  });

  test('1 kg at 1.00 sold as 0.333, 0.333 and 0.334 kg: cost of sales '
      '1.00 exactly, nothing left', () async {
    final id = await beans(costMinor: 100, stockMilli: 1000);
    for (final q in [333, 333, 334]) {
      final sale = await db
          .into(db.sales)
          .insert(SalesCompanion.insert(soldAt: linNow, totalMinor: 50));
      await stock.sold(sale, [
        SaleLine(
          name: 'Sample beans',
          quantityMilli: q,
          totalMinor: 50,
          itemId: id,
        ),
      ], at: linNow);
    }
    final sold = [
      for (final m in await stock.moves(id))
        if (m.kind == StockMoveKind.sold) m.costMinor,
    ];
    // 1.00 → 0.67 → 0.33 → 0: 33 + 34 + 33.
    expect(sold..sort(), [33, 33, 34]);
    expect((await stock.items()).single.valueMinor, 0);
    expect(await booksStock(), 0);
  });

  test('a cache that disagrees with the moves is flagged; the value stays '
      'the moves\'', () async {
    final id = await beans(costMinor: 50, stockMilli: 4000);
    // The cache says 3 kg; no move says so.
    await (db.update(db.items)..where((i) => i.id.equals(id))).write(
      const ItemsCompanion(stockMilli: Value(3000)),
    );
    final item = (await stock.items()).single;
    expect(item.valueMinor, 200);
    expect(item.valueDisagrees, isTrue);
    expect(await booksStock(), 200);
  });
}
