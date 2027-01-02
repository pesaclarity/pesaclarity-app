// L1 (personal): interest a lender added to a loan (Debts › Check against
// lender) is a cost in the period the journal posts it, as in the books;
// no money moved, so Home's money out leaves it out (D-40). Synthetic data
// only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../../helpers/test_app.dart';

void main() {
  // D-40 rule change: was "an interest adjustment is money out in the
  // month of its statement" (accrued interest counted as money out).
  test('an interest adjustment is a cost in the month of its statement, '
      'where the journal posts it, and no money out', () async {
    final db = openTestDatabase();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
            openingBalanceMinor: const Value(0),
          ),
        );
    final debts = DriftDebtsRepository(db);
    final loan = await debts.add(
      DebtsCompanion.insert(
        lender: 'Example bank loan',
        type: DebtType.bankLoan,
        startingBalanceMinor: 10000000,
        currency: const Value('KES'),
      ),
    );
    final check = await debts.loanCheck(
      loan,
      lenderBalanceMinor: 11000000,
      statementDate: CalendarDate(2026, 11, 20),
    );
    await debts.addInterestAdjustment(
      loan,
      check,
      reason: 'Interest the app had not recorded',
      at: DateTime.utc(2026, 11, 21, 9),
    );
    final posted = [
      for (final e in await JournalRepository(db).entries(live: true))
        if (e.source == JournalSource.interestAdjustment) e,
    ];
    expect(
      posted.single.at.toUtc(),
      CalendarDate(2026, 11, 20).startInstant.toUtc(),
    );

    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 28, 7)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(homePeriodViewProvider(HomePeriod.thisMonth), (_, _) {});
    final home = await c.read(
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    // D-40 rule change: was 1000000 (accrued interest counted as money out).
    expect(home.sums.outMinor, 0);
    // Never a line of its own.
    expect(home.days, isEmpty);

    final november = YearMonth(2026, 11);
    final categories = await DriftTransactionsRepository(db)
        .categoryEntries(from: november.startInstant, to: november.endInstant);
    final totals = LedgerTotals.of(
      categories,
      from: november.startInstant,
      to: november.endInstant,
    );
    // Loan interest, a financial cost, never spending (HX-35; was:
    // spending 10,000): in money out once, through financial costs.
    expect(totals.spendingMinor, 0);
    expect(totals.loanInterestMinor, 1000000);
    expect(totals.feesMinor, 1000000);
  });
}
