// N02 loan check (doc 15 §A.2.4, mockup 03 C): one dated interest
// adjustment with a reason closes a gap where the lender says more is
// owed; repayments are untouched; a lower lender balance is never
// interest. Books: Dr Loan interest / Cr Borrowed. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/books/adjustment_postings.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/debts/loan_reconciliation.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  late AppDatabase db;
  late DriftDebtsRepository debts;
  late int loan;
  final at = DateTime.utc(2026, 12, 1, 9);
  final today = CalendarDate(2026, 12, 14);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    debts = DriftDebtsRepository(db);
    loan = await debts.add(
      DebtsCompanion.insert(
        lender: 'Sample student loan',
        type: DebtType.bankLoan,
        startingBalanceMinor: 22000000,
        currency: const Value('KES'),
      ),
    );
    // Two repayments of KES 10,550, recorded as all principal.
    await debts.recordPayment(loan, DateTime.utc(2026, 9, 5), 1055000);
    await debts.recordPayment(loan, DateTime.utc(2026, 10, 5), 1055000);
  });
  tearDown(() => db.close());

  Future<int> owed() async =>
      (await debts.debts(today: today)).single.balanceMinor;

  Future<List<Map<String, Object?>>> payments() async => [
    for (final r in await db.customSelect('SELECT * FROM loan_payments').get())
      r.data,
  ];

  test('a higher lender balance: one adjustment, balance = lender', () async {
    expect(await owed(), 19890000);
    final before = await payments();
    final check = await debts.loanCheck(
      loan,
      lenderBalanceMinor: 21240000,
      statementDate: CalendarDate(2026, 11, 30),
    );
    expect(check.appBalanceMinor, 19890000);
    expect(check.gapMinor, 1350000);
    expect(check.kind, LoanGapKind.lenderHigher);
    await expectLater(
      debts.addInterestAdjustment(loan, check, reason: ' ', at: at),
      throwsArgumentError,
    );
    await debts.addInterestAdjustment(
      loan,
      check,
      reason: 'Interest not recorded 2023-2026',
      at: at,
    );
    expect(await owed(), 21240000);
    expect(await payments(), before);
    final row = await db.select(db.debtInterestAdjustments).getSingle();
    expect(row.amountMinor, 1350000);
    expect(row.lenderBalanceMinor, 21240000);
    expect(row.appBalanceMinor, 19890000);
    // Checked again: nothing left.
    final again = await debts.loanCheck(
      loan,
      lenderBalanceMinor: 21240000,
      statementDate: CalendarDate(2026, 11, 30),
    );
    expect(again.kind, LoanGapKind.matched);

    final posting = (await debts.interestPostings()).single;
    final books = Books.of(
      const [],
      accounts: const [],
      categories: const {},
      journal: adjustmentEntries(
        categories: const {},
        interestAdjustments: [posting],
      ),
    );
    final e = books.entries.single;
    expect(e.source, JournalSource.interestAdjustment);
    expect(e.currency, 'KES');
    expect(
      {for (final l in e.lines) l.account: l.amountMinor},
      {
        BookAccount.uncategorisedSpending: 1350000,
        BookAccount.borrowed: -1350000,
      },
    );
  });

  test('a lower lender balance is never interest', () async {
    final check = await debts.loanCheck(
      loan,
      lenderBalanceMinor: 19000000,
      statementDate: CalendarDate(2026, 11, 30),
    );
    expect(check.kind, LoanGapKind.lenderLower);
    await expectLater(
      debts.addInterestAdjustment(loan, check, reason: 'x', at: at),
      throwsStateError,
    );
    expect(await db.select(db.debtInterestAdjustments).get(), isEmpty);
    expect(await owed(), 19890000);
  });

  test('a balance confirmed later already holds the adjustment', () async {
    final check = await debts.loanCheck(
      loan,
      lenderBalanceMinor: 21240000,
      statementDate: CalendarDate(2026, 11, 30),
    );
    await debts.addInterestAdjustment(loan, check, reason: 'Interest', at: at);
    await debts.confirmBalance(loan, 21000000, DateTime.utc(2026, 12, 10));
    // Owner decision (23 Dec 2026, D2 with Phase D): Debts reads the
    // journal, which holds the adjustment (212,400); the stated 210,000 is
    // an observation, and the 2,400 between them an open item, never a
    // silent adjustment. The register (210,000) is the cross-check.
    expect(await owed(), 21240000);
    final debt = (await debts.debts(today: today)).single;
    expect(debt.registerBalanceMinor, 21000000);
    expect(debt.unexplainedMinor, -240000);
  });
}
