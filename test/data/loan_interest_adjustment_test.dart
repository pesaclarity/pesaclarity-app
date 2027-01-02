// DB-16 (from test_audit/lin_personal_loan_interest_test.dart): interest a
// lender added to a loan (Debts › Check against lender) raises the debt and
// posts Loan interest against Borrowed. The journal every page reads
// (`readJournal`) used to leave adjustment entries out, so its balances and
// any total read from it missed the 10,000. It reads the whole journal now,
// and Home's money out takes the interest from it, once.
//
// Synthetic data. The bank loan opens at 100,000; the lender's statement
// says 110,000, so 10,000 is interest, dated on the statement's day.
//
// The audit repro dated the statement 30 November and read December, the
// month the person entered it: the interest is November's, and Home's
// November already showed it. Its expectation (Home's money out is the
// interest the journal posted, in the month it is dated in) is kept; the
// first test dates the statement in December, as the repro meant, and the
// second keeps 30 November and reads November.
//
// D-40 (owner, 2 Jan 2027): interest a lender added moved no money, so it
// is a cost in the month it is dated in and never money out.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../helpers/test_app.dart';

/// A bank loan of 100,000 whose lender's statement on [statement] says
/// 110,000, with the gap entered as interest.
Future<AppDatabase> _loanWithInterest(CalendarDate statement) async {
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
    statementDate: statement,
  );
  await debts.addInterestAdjustment(
    loan,
    check,
    reason: 'Interest the app had not recorded',
    at: DateTime.utc(2026, 12, 1, 9),
  );
  return db;
}

/// What the stored journal posted as interest adjustment spending.
Future<int> _postedInterest(AppDatabase db) async => [
  for (final e in await JournalRepository(db).entries(live: true))
    if (e.source == JournalSource.interestAdjustment)
      for (final l in e.lines)
        if (l.account.kind == BookAccountKind.spendingCategory ||
            l.account.kind == BookAccountKind.uncategorisedSpending)
          l.amountMinor,
].fold<int>(0, (a, b) => a + b);

Future<int> _homeOut(AppDatabase db, HomePeriod period) async {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 14, 7)),
    ],
  );
  addTearDown(c.dispose);
  c.listen(homePeriodViewProvider(period), (_, _) {});
  return (await c.read(homePeriodViewProvider(period).future)).sums.outMinor;
}

void main() {
  // D-40 rule change: was "an interest adjustment that raises the debt is
  // in December's money out" (accrued interest counted as money out).
  test(
    "interest a lender added is December's cost, not its money out",
    () async {
      final db = await _loanWithInterest(CalendarDate(2026, 12, 1));
      addTearDown(db.close);
      // The debt rose by 10,000 (Debts, Goals net worth).
      expect(
        (await DriftDebtsRepository(db)
                .debts(today: CalendarDate(2026, 12, 14)))
            .single
            .balanceMinor,
        11000000,
      );
      // The journal holds a 10,000 interest posting in December.
      final posted = await _postedInterest(db);
      expect(posted, 1000000, reason: 'control: the journal posts it');

      // The journal the pages read has it (DB-16): 10,000 of December's
      // loan interest on no account, and Borrowed up by 10,000. Loan
      // interest is a financial cost, never spending (HX-35; was: 10,000
      // of December's spending).
      final journal = await JournalRepository(db).read();
      final december = (
        from: CalendarDate(2026, 12, 1).startInstant,
        to: CalendarDate(2027, 1, 1).startInstant,
      );
      final adjusted = journal.adjustmentsIn(
        currency: 'KES',
        from: december.from,
        to: december.to,
      );
      expect(adjusted.spendingMinor, 0);
      expect(adjusted.loanInterestMinor, 1000000);
      // Read without the journal, its stand-in on no account is loan
      // interest too, never spending (HX-35).
      final stand = await offAccountCosts(
        db,
        from: december.from,
        to: december.to,
      );
      expect(stand.map(roleOf), [LedgerRole.loanInterest]);
      expect(stand.map(spendingOf), [0]);
      expect(stand.map(loanInterestOf), [1000000]);
      expect(
        journal.flowOf(
          BookAccount.borrowed,
          currency: 'KES',
          from: december.from,
          to: december.to,
        ),
        1000000,
      );

      // D-40 rule change: was 1000000 (accrued interest counted as money
      // out). No money moved: the cost is counted above, once.
      expect(
        await _homeOut(db, HomePeriod.thisMonth),
        0,
        reason: "Home's December money out leaves out interest only added",
      );
    },
  );

  // D-40 rule change: was "interest dated on a November statement is
  // November money out" (accrued interest counted as money out).
  test(
    'interest dated on a November statement is money out in no month',
    () async {
      final db = await _loanWithInterest(CalendarDate(2026, 11, 30));
      addTearDown(db.close);
      // D-40 rule change: was 1000000 (accrued interest counted as money
      // out).
      expect(await _homeOut(db, HomePeriod.lastMonth), 0);
      expect(await _homeOut(db, HomePeriod.thisMonth), 0);
    },
  );
}
