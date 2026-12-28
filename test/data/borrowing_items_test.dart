// Phase 1, NW-1: answering "Is this one of your debts?". Made-up money: an
// M-Pesa line, a loan of KES 30,000 from EXAMPLE LENDER and a debt typed
// by hand.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/borrowing_items.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  late AppDatabase db;
  late int mpesa;
  late int money;
  final at = DateTime.utc(2026, 11, 20, 9);
  final today = CalendarDate(2026, 11, 20);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 8, 31, 21),
            openingBalanceMinor: const Value(1000000),
          ),
        );
    final loans = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
    money = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 11, 3, 9),
            amountMinor: 3000000,
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.received),
            counterpartyName: const Value('EXAMPLE LENDER'),
            categoryOverrideId: Value(loans),
            source: TransactionSource.sms,
          ),
        );
  });

  tearDown(() => db.close());

  test('Not borrowed is kept, answered twice once, and can be asked '
      'again', () async {
    expect(await notBorrowedIds(db), isEmpty);
    await markNotBorrowed(db, money, at);
    await markNotBorrowed(db, money, at.add(const Duration(hours: 1)));
    expect(await notBorrowedIds(db), {money});
    final item = await db.select(db.reconciliationItems).getSingle();
    expect(item.subjectKind, borrowingSubject);
    expect(item.subjectId, money);
    expect(item.amountMinor, 3000000);
    expect(item.status, 'dismissed');
    expect(item.reason, notBorrowedReason);
    expect(item.resolvedAt!.isAtSameMomentAs(at), isTrue);
    // The transaction itself is not changed.
    final t = await (db.select(
      db.transactions,
    )..where((x) => x.id.equals(money))).getSingle();
    expect(t.debtId, isNull);

    await askAgain(db, money);
    expect(await notBorrowedIds(db), isEmpty);
    final reopened = await db.select(db.reconciliationItems).getSingle();
    expect(reopened.status, 'open');
    expect(reopened.resolvedAt, isNull);

    await markNotBorrowed(db, money, at);
    expect(await notBorrowedIds(db), {money});
    expect(await db.select(db.reconciliationItems).get(), hasLength(1));
  });

  test(
    "It's the debt: linked, the debt still reads what it started at",
    () async {
      final debts = DriftDebtsRepository(db);
      final debt = await debts.add(
        DebtsCompanion.insert(
          lender: 'Example Lender',
          type: DebtType.mobileLoan,
          startingBalanceMinor: 3000000,
        ),
      );
      await linkBorrowing(db, money, debt);
      final t = await (db.select(
        db.transactions,
      )..where((x) => x.id.equals(money))).getSingle();
      expect(t.debtId, debt);
      // The debt opens with its starting balance less what its linked money
      // borrowed: counted once, not 60,000.
      final list = await debts.debts(today: today);
      expect(list.single.balanceMinor, 3000000);
    },
  );

  test('A new debt starts at the money that came in, linked', () async {
    final id = await newDebtFromBorrowing(
      db,
      money,
      lender: 'Example Lender',
      type: DebtType.mobileLoan,
    );
    final row = await (db.select(
      db.debts,
    )..where((d) => d.id.equals(id))).getSingle();
    expect(row.lender, 'Example Lender');
    expect(row.startingBalanceMinor, 3000000);
    expect(row.currency, 'KES');
    final t = await (db.select(
      db.transactions,
    )..where((x) => x.id.equals(money))).getSingle();
    expect(t.debtId, id);
    final list = await DriftDebtsRepository(db).debts(today: today);
    expect(list.single.balanceMinor, 3000000);
  });

  test('money out, or a debt in another currency, is refused', () async {
    final out = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 11, 4, 9),
            amountMinor: 10000,
            direction: TransactionDirection.outflow,
            source: TransactionSource.sms,
          ),
        );
    final usd = await DriftDebtsRepository(db).add(
      DebtsCompanion.insert(
        lender: 'Example Lender',
        type: DebtType.bankLoan,
        startingBalanceMinor: 100000,
        currency: const Value('USD'),
      ),
    );
    await expectLater(linkBorrowing(db, out, usd), throwsArgumentError);
    await expectLater(linkBorrowing(db, money, usd), throwsArgumentError);
    await expectLater(
      newDebtFromBorrowing(
        db,
        out,
        lender: 'Example Lender',
        type: DebtType.bankLoan,
      ),
      throwsArgumentError,
    );
    expect(await db.select(db.debts).get(), hasLength(1));
  });
}
