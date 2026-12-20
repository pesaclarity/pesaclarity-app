// D15 (audit 19): interest a lender's own balances prove. Moved from
// test_audit (there named D17). Synthetic data only.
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
  test('interest a lender\'s own balances prove is recognised', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final acc = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
    Future<int> repay(int day, int amount, int owedAfter) async {
      final id = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: acc,
              occurredAt: DateTime.utc(2026, 10, day, 9),
              amountMinor: amount,
              direction: TransactionDirection.outflow,
              kind: const Value(TransactionKind.loanRepayment),
              source: TransactionSource.sms,
              counterpartyName: const Value('Test Lender'),
              owedAfterMinor: Value(owedAfter),
            ),
          );
      await linkLoanRepayment(db, id);
      return id;
    }

    // Message 1: paid 10,000, 100,000 left. Message 2 a month later: paid
    // 10,000, 91,500 left. Only 8,500 came off: 1,500 interest/fees.
    await repay(1, 1000000, 10000000);
    final second = await repay(31, 1000000, 9150000);
    final debts = await DriftDebtsRepository(db)
        .debts(today: CalendarDate(2026, 11, 1));
    expect(
      debts.single.balanceMinor,
      9150000,
      reason:
          'register follows '
          'the lender',
    );
    final entries = await DriftTransactionsRepository(
      db,
    ).ledgerEntries(from: DateTime.utc(2026, 10), to: DateTime.utc(2026, 11));
    final e = entries.singleWhere((x) => x.id == second);
    expect(
      interestOf(e),
      150000,
      reason:
          '1,500 interest proven by the lender\'s balances; the app '
          'takes all 10,000 as principal, so Borrowed (journal) and the '
          'register disagree by 1,500 and expenses miss it',
    );
  });

  group('no interest without proof', () {
    late AppDatabase db;
    late int acc;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      acc = await db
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

    Future<int> repay(int day, int amount, int? owedAfter) async {
      final id = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: acc,
              occurredAt: DateTime.utc(2026, 10, day, 9),
              amountMinor: amount,
              direction: TransactionDirection.outflow,
              kind: const Value(TransactionKind.loanRepayment),
              source: TransactionSource.sms,
              counterpartyName: const Value('Test Lender'),
              owedAfterMinor: Value(owedAfter),
            ),
          );
      await linkLoanRepayment(db, id);
      return id;
    }

    Future<int?> interestOn(int id) async => (await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(id))).getSingle()).interestPartMinor;

    test('the first message proves nothing', () async {
      final first = await repay(1, 1000000, 10000000);
      expect(await interestOn(first), isNull);
    });

    test('a payment by hand in between proves nothing', () async {
      await repay(1, 1000000, 10000000);
      final debt = (await db.select(db.debts).get()).single;
      await DriftDebtsRepository(db)
          .recordPayment(debt.id, DateTime.utc(2026, 10, 15, 9), 500000);
      final second = await repay(31, 1000000, 8650000);
      expect(await interestOn(second), isNull);
    });

    test('a balance the person set since proves nothing', () async {
      await repay(1, 1000000, 10000000);
      await db
          .update(db.debts)
          .write(
            DebtsCompanion(
              balanceMinor: const Value(9800000),
              balanceAsOf: Value(DateTime.utc(2026, 10, 10)),
            ),
          );
      final second = await repay(31, 1000000, 9150000);
      expect(await interestOn(second), isNull);
    });

    test('a debt that grew by more than the payment proves nothing', () async {
      await repay(1, 1000000, 10000000);
      final second = await repay(31, 1000000, 10500000);
      expect(await interestOn(second), isNull);
    });

    test('a message that says nothing is left owing proves nothing', () async {
      await repay(1, 1000000, 10000000);
      final second = await repay(31, 1000000, null);
      expect(await interestOn(second), isNull);
    });
  });
}
