// DB-31: new withholding on the older invoice and sale paths posts as a
// Withholding tax credit, as consulting does; withholding already posted
// as a tax expense keeps its postings (never rewritten, owner decision).
// Figures worked out by hand. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../../helpers/lin_biz_helpers.dart';

void main() {
  const whtCredit = BookAccount.fixed(BookAccountKind.withholdingTaxCredit);
  const key = 'books.withheldBookedAsTaxThrough';
  late AppDatabase db;

  setUp(() async {
    db = await businessDb();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
  });

  Future<Map<String, int>> balances() async {
    final journal = JournalRepository(db, clock: () => linNow);
    await journal.sync();
    expect(await journal.unbalanced(), isEmpty);
    final raw = <String, int>{};
    for (final p in await db.select(db.postings).get()) {
      raw[p.account] = (raw[p.account] ?? 0) + p.amountMinor;
    }
    return {
      'tax': raw[BookAccount.tax.key] ?? 0,
      'whtCredit': raw[whtCredit.key] ?? 0,
      'owedToYou': raw[BookAccount.owedToYou.key] ?? 0,
    };
  }

  Future<void> withhold(int minor, int day) => DriftTaxRepository(db).withhold(
    person: 'Sample Traders',
    amountMinor: minor,
    at: DateTime.utc(2026, 11, day, 8),
  );

  test('a new 5,000 withholding: credit 5,000, no tax expense', () async {
    await withhold(500000, 20);
    expect(await balances(), {
      'tax': 0,
      'whtCredit': 500000,
      'owedToYou': -500000,
    });
  });

  test('3,000 already posted as tax stays as tax; a later 2,000 is a '
      'credit; withheld counts 5,000', () async {
    // As the earlier app did: the first withholding posted as tax.
    await withhold(300000, 10);
    await DriftAppSettingsRepository(db).writeJson(key, {'id': 1});
    expect(await balances(), {
      'tax': 300000,
      'whtCredit': 0,
      'owedToYou': -300000,
    });
    final entriesBefore = await db.select(db.journalEntries).get();
    // After the upgrade the remembered boundary is lost and found again
    // from the journal: the posted entry is the boundary.
    await (db.delete(db.appSettings)..where((s) => s.key.equals(key))).go();
    await withhold(200000, 20);
    expect(await balances(), {
      'tax': 300000,
      'whtCredit': 200000,
      'owedToYou': -500000,
    });
    // Nothing posted earlier was reversed or rewritten.
    final before = {for (final e in entriesBefore) e.id};
    final after = await db.select(db.journalEntries).get();
    expect([
      for (final a in after)
        if (before.contains(a.reverses)) a.id,
    ], isEmpty);
    expect(await DriftAppSettingsRepository(db).readJson(key), {'id': 1});
    final books = await linContainer(db).read(booksProvider.future);
    expect(
      taxFigures(
        books,
        from: CalendarDate(2026, 1, 1).startInstant,
        to: linToday.addDays(1).startInstant,
        currency: 'KES',
      ).withheldMinor,
      500000,
    );
  });
}
