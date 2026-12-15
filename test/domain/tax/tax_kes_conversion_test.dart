// Statutory KES conversion in the tax figures (schema 84, doc 15 §A.6):
// non-KES income counts at its stored rate, exactly; without one it is
// shown as needing a rate and never counted by guess. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/tax/tax_estimate.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

void main() {
  JournalEntry income(int id, int minor, String currency) => JournalEntry(
    source: JournalSource.transaction,
    sourceId: id,
    at: DateTime.utc(2026, 10, 20),
    currency: currency,
    accountId: 1,
    lines: [
      JournalLine(const BookAccount.money(1), minor),
      JournalLine(BookAccount.uncategorisedIncome, -minor),
    ],
  );

  final books = Books.of(
    const [],
    accounts: const [],
    categories: const {},
    journal: [
      income(1, 1500000, 'KES'),
      income(2, 26335, 'USD'),
      income(3, 156939, 'EUR'),
    ],
  );

  TaxFigures figures(Map<int, int> rates) => taxFigures(
    books,
    from: DateTime.utc(2026),
    to: DateTime.utc(2027),
    currency: 'KES',
    kesRates: rates,
  );

  test('without a rate, foreign income needs one and KES is unchanged', () {
    final f = figures(const {});
    expect(f.incomeMinor, 1500000);
    expect(f.needsRateMinor, {'USD': 26335, 'EUR': 156939});
  });

  test('with a stored rate it counts in KES, exactly', () {
    // EUR 1,569.39 at 147.34 = KES 231,233.92 (the October reference).
    final f = figures(const {3: 147340000});
    expect(f.incomeMinor, 1500000 + 23123392);
    expect(f.needsRateMinor, {'USD': 26335});
  });
}
