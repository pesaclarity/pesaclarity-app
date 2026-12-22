// Lineage L1 (personal): interest is recognised by different rules on
// different paths.
//
// An interest adjustment (Debts › Check against lender) raises what is owed
// on Debts and Goals (debts register, debts_repository.dart:310-335) and is
// posted to the journal as spending against Borrowed
// (adjustment_postings.dart, JournalSource.interestAdjustment). But
// `JournalRepository.read` leaves every adjustment source out
// (journal_repository.dart:858-871), so Home, Insights, Plan and Activity,
// which read `readJournal`, never count it. Fuliza's daily charges, by
// contrast, count in Home's money out the day the journal posts them. The
// person's debt rises by 10,000 and no page shows the 10,000 cost.
//
// Correct behaviour: interest that raises a recognised liability is a cost
// in the same period on every page that reports costs, by one rule.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../test/helpers/test_app.dart';

void main() {
  test(
    "an interest adjustment that raises the debt is in December's money out",
    () async {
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
        statementDate: CalendarDate(2026, 11, 30),
      );
      await debts.addInterestAdjustment(
        loan,
        check,
        reason: 'Interest the app had not recorded',
        at: DateTime.utc(2026, 12, 1, 9),
      );
      // The debt rose by 10,000 (Debts, Goals net worth).
      expect(
        (await debts.debts(today: CalendarDate(2026, 12, 14)))
            .single
            .balanceMinor,
        11000000,
      );
      // The journal holds a 10,000 interest posting in December.
      final posted = [
        for (final e in await JournalRepository(db).entries(live: true))
          if (e.source == JournalSource.interestAdjustment)
            for (final l in e.lines)
              if (l.account.kind == BookAccountKind.spendingCategory ||
                  l.account.kind == BookAccountKind.uncategorisedSpending)
                l.amountMinor,
      ].fold(0, (a, b) => a + b);
      expect(posted, 1000000, reason: 'control: the journal posts it');

      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 14, 7)),
        ],
      );
      addTearDown(c.dispose);
      c.listen(homePeriodViewProvider(HomePeriod.thisMonth), (_, _) {});
      final home = await c.read(
        homePeriodViewProvider(HomePeriod.thisMonth).future,
      );
      expect(
        home.sums.outMinor,
        posted,
        reason:
            'Home money out ${home.sums.outMinor / 100} for December; the '
            'journal posted ${posted / 100} of interest and the debt rose',
      );
    },
  );
}
