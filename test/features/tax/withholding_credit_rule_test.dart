// DB-31: new withholding on the older invoice and sale paths posts as a
// Withholding tax credit, as consulting does; withholding already posted
// as a tax expense moves to the credit by a dated correction in the open
// month, its own month never rewritten (owner decision, 23 Dec 2026).
// Figures worked out by hand. Synthetic data only.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/data/repositories/withholding_history.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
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

  // Owner decision (23 Dec 2026, DB-31): what was posted as tax moves to
  // the credit by a dated correction in the open month, never in its own
  // month. (This test used to keep it on Tax for good, by the marker
  // `books.withheldBookedAsTaxThrough`, now read no more.)
  test('3,000 posted as tax by the earlier app moves to the credit in the '
      'open month; a later 2,000 is a credit; withheld counts 5,000', () async {
    // As the earlier app left it: the first withholding posted as tax.
    final id = await db
        .into(db.withheldTaxes)
        .insert(
          WithheldTaxesCompanion.insert(
            person: 'Sample Traders',
            amountMinor: 300000,
            at: DateTime.utc(2026, 11, 10, 8),
          ),
        );
    final entry = await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            occurredAt: DateTime.utc(2026, 11, 10, 8),
            sourceKind: JournalSource.withheld,
            sourceId: id,
            memo: Value('withheld/$id/withheld/KES'),
            recordedAt: DateTime.utc(2026, 11, 10, 8),
          ),
        );
    for (final (account, minor) in [
      (BookAccount.tax, 300000),
      (BookAccount.owedToYou, -300000),
    ]) {
      await db
          .into(db.postings)
          .insert(
            PostingsCompanion.insert(
              entryId: entry,
              account: account.key,
              amountMinor: minor,
              currency: 'KES',
            ),
          );
    }
    await DriftAppSettingsRepository(db).writeJson(key, {'id': id});
    // Version 102's step, on the day the app updates.
    expect(await moveLegacyWithholdingToCredit(db, now: linNow), 1);
    await withhold(200000, 20);
    expect(await balances(), {
      'tax': 0,
      'whtCredit': 500000,
      'owedToYou': -500000,
    });
    // Only the entry posted as tax was reversed, in the open month.
    final reversals = await (db.select(
      db.journalEntries,
    )..where((j) => j.reverses.isNotNull())).get();
    expect([for (final r in reversals) r.reverses], [entry]);
    expect(reversals.map((r) => CalendarDate.local(r.occurredAt)), [linToday]);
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
