// Audit D: debts register defects. Each test asserts the CORRECT behaviour,
// so a failure proves the defect. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_links.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/goals/debt_progress.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/helpers/fuliza_audit.dart' as h;

void main() {
  late AppDatabase db;
  late DriftDebtsRepository debts;
  late DriftTransactionsRepository transactions;
  late int account;
  final today = CalendarDate(2026, 11, 20);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    debts = DriftDebtsRepository(db);
    transactions = DriftTransactionsRepository(db);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
  });
  tearDown(() => db.close());

  Future<int> bankLoan(int starting) => debts.add(
    DebtsCompanion.insert(
      lender: 'Test Bank',
      type: DebtType.bankLoan,
      startingBalanceMinor: starting,
    ),
  );

  Future<int> pay(int day, int amount, {int? debtId}) => transactions.add(
    TransactionsCompanion.insert(
      accountId: account,
      occurredAt: DateTime.utc(2026, 11, day, 9),
      amountMinor: amount,
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.paybill),
      source: TransactionSource.sms,
      debtId: Value(debtId),
    ),
  );

  test('D10 the same repayment recorded by hand and read from SMS counts '
      'once (or is flagged)', () async {
    final loan = await bankLoan(10000000); // 100,000.00
    // A lender's repayment message (kind loanRepayment), linked on reading
    // as the app does (linkLoanRepayment, by lender name).
    final sms = await transactions.add(
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: DateTime.utc(2026, 11, 5, 9),
        amountMinor: 2000000,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.loanRepayment),
        source: TransactionSource.sms,
        counterpartyName: const Value('Test Bank'),
      ),
    );
    await linkLoanRepayment(db, sms);
    // The person also records the same 20,000 by hand that day.
    await debts.recordPayment(loan, DateTime.utc(2026, 11, 5, 9), 2000000);
    final owed = (await debts.debts(today: today)).single.balanceMinor;
    expect(owed, 8000000, reason: 'one 20,000 repayment, not two');
  });

  test(
    'D11 a message repayment linked to a bank loan is not spending',
    () async {
      final loan = await bankLoan(10000000);
      final sms = await pay(5, 1000000);
      await debts.linkRepayment(sms, loan);
      // The register takes it off the loan...
      expect((await debts.debts(today: today)).single.balanceMinor, 9000000);
      // ...so totals must not also count it as spending.
      final entries = await transactions.ledgerEntries(
        from: DateTime.utc(2026, 11),
        to: DateTime.utc(2026, 12),
      );
      final e = entries.singleWhere((x) => x.id == sms);
      expect(roleOf(e), LedgerRole.debtRepayment);
      expect(spendingOf(e), 0);
    },
  );

  test('D12 (PF-11) overpayment is surfaced, not floored at 0', () async {
    final loan = await bankLoan(1000000); // 10,000.00
    final sms = await pay(5, 1200000); // 12,000.00
    await debts.linkRepayment(sms, loan);
    final owed = (await debts.debts(today: today)).single.balanceMinor;
    expect(owed, -200000, reason: '2,000 paid beyond the recorded balance');
  });

  test('D13 Fuliza registered as a debt is not subtracted twice from net '
      'worth', () async {
    // M-Pesa: a 1,000 payment Fuliza funded, owed 1,010 (journal).
    final entries = [
      h.msg(1, h.eat(2026, 11, 3, 9), h.kes(1000), balance: 0),
      h.draw(
        2,
        h.eat(2026, 11, 3, 9, 0, 20),
        h.kes(1000),
        h.kes(10),
        owed: h.kes(1010),
      ),
    ];
    final journal = JournalBalances.ofRecords([h.mpesa], entries);
    // The person adds "Fuliza" under Debts (a type the debt sheet offers
    // and that Fuliza repayments are suggested to link to).
    await debts.add(
      DebtsCompanion.insert(
        lender: 'Fuliza',
        type: DebtType.fuliza,
        startingBalanceMinor: h.kes(1010),
      ),
    );
    final list = await debts.debts(today: today);
    final progress = DebtProgress.of(list, await debts.startingBalances());
    final nw = NetWorth.at(
      now: h.eat(2026, 11, 20),
      accounts: [h.mpesa],
      balances: journal,
      debtsOwedMinor: progress.remainingMinor,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    expect(nw.valueMinor, -h.kes(1010), reason: 'one Fuliza debt of 1,010');
  });
}
