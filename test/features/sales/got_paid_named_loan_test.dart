// DB-33 with schema v101 (quick_records.lent_loan_id): Got paid that names
// a loan comes off that loan only, never the oldest of the same name, and
// never spills onto another debt. A customer with one open loan has it
// named for them. Figures worked out by hand. Synthetic data only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/sales/sale_parts.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/sales/application/sales_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  final now = eat(2026, 11, 5, 9, 30);

  setUp(() {
    db = openTestDatabase();
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
  });

  Future<Map<int, int>> left() async {
    final paid = await db.select(db.loanPayments).get();
    return {
      for (final l in await db.select(db.lentLoans).get())
        l.amountMinor:
            l.amountMinor -
            paid
                .where((p) => p.lentLoanId == l.id)
                .fold(0, (s, p) => s + p.amountMinor),
    };
  }

  test('Otieno owes 800 then 500; paying 500 on the newer loan clears it '
      'and leaves the older 800 whole', () async {
    final controller = c.read(salesControllerProvider);
    for (final amount in [80000, 50000]) {
      await controller.sell([
        SalePart(SalePaymentMethod.credit, amount),
      ], credit: const CreditTerms(customer: 'Otieno'));
    }
    final newer = (await db.select(db.lentLoans).get())
        .singleWhere((l) => l.amountMinor == 50000)
        .id;
    await controller.gotPaid(
      customer: 'Otieno',
      amountMinor: 50000,
      method: SalePaymentMethod.cash,
      lentLoanId: newer,
    );
    expect(await left(), {80000: 80000, 50000: 0});
    expect((await db.select(db.quickRecords).get()).single.lentLoanId, newer);
    final books = await c.read(booksProvider.future);
    expect(books.balanceOf(BookAccount.owedToYou, currency: 'KES'), 80000);
  });

  test('paying 700 on the 500 loan takes 500 off it, nothing off the 800; '
      'the 200 beyond it is income', () async {
    final controller = c.read(salesControllerProvider);
    for (final amount in [80000, 50000]) {
      await controller.sell([
        SalePart(SalePaymentMethod.credit, amount),
      ], credit: const CreditTerms(customer: 'Otieno'));
    }
    final newer = (await db.select(db.lentLoans).get())
        .singleWhere((l) => l.amountMinor == 50000)
        .id;
    await controller.gotPaid(
      customer: 'Otieno',
      amountMinor: 70000,
      method: SalePaymentMethod.cash,
      lentLoanId: newer,
    );
    expect(await left(), {80000: 80000, 50000: 0});
    final books = await c.read(booksProvider.future);
    expect(books.balanceOf(BookAccount.owedToYou, currency: 'KES'), 80000);
    final customerPayments = await ensureCategory(db, customerPaymentsSeed);
    expect(
      books.balanceOf(
        BookAccount.category(customerPayments, income: true),
        currency: 'KES',
      ),
      20000,
    );
    expect(books.unbalanced, isEmpty);
  });

  test('one open loan is named for the person', () async {
    final controller = c.read(salesControllerProvider);
    await controller.sell([
      SalePart(SalePaymentMethod.credit, 80000),
    ], credit: const CreditTerms(customer: 'Wanjiku'));
    await controller.gotPaid(
      customer: ' wanjiku ',
      amountMinor: 30000,
      method: SalePaymentMethod.cash,
    );
    final loan = (await db.select(db.lentLoans).get()).single;
    expect((await db.select(db.quickRecords).get()).single.lentLoanId, loan.id);
    expect(await left(), {80000: 50000});
  });
}
