// Debts register (audit 19 D9, D10, and a linked repayment never also
// spending): moved from test_audit, where the tests were named D10-D12.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_links.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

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
    // Owner (20 Dec 2026): shown as overpaid beside a balance of 0, not as
    // a negative balance, which would lower debt totals and progress.
    final debt = (await debts.debts(today: today)).single;
    expect(
      (debt.balanceMinor, debt.overpaidMinor),
      (0, 200000),
      reason: '2,000 paid beyond the recorded balance',
    );
  });
}
