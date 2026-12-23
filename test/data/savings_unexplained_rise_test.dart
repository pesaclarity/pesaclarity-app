// E1, E2, DB-25 (owner decision, 23 Dec 2026): a typed savings balance
// that rises beyond the records is not interest until the person says so.
// Unanswered, the rise is a change nothing explains, never income; Yes
// makes it interest income, whatever its size (the 25% a year ceiling is a
// hint only); No leaves it a correction. Figures worked out by hand from
// synthetic events.
//
// 30,000 is paid into a Chumz account from M-Pesa (10,000 a month, Aug to
// Oct). The person types 30,000 on 1 Nov (the first balance, money there
// before) and then 30,150 on 20 Nov: 150 beyond the records.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  final november = YearMonth(2026, 11);
  final first = DateTime.utc(2026, 11, 1, 6);
  final second = DateTime.utc(2026, 11, 20, 6);
  late AppDatabase db;
  late DriftSavingsRepository savings;
  late int account;
  late int pocket;

  setUp(() async {
    db = openTestDatabase();
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 8),
            institutionId: const Value('mpesa'),
          ),
        );
    await DriftTransactionsRepository(db).addNew([
      for (final month in [8, 9, 10])
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: DateTime.utc(2026, month, 26, 6),
          amountMinor: 1000000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          source: TransactionSource.sms,
          counterpartyKind: const Value(PayeeIdentifierKind.paybill),
          counterpartyValue: const Value('NABO CAPITAL LTD C2B#CH12345'),
          counterpartyName: const Value('NABO CAPITAL LTD C2B'),
          receiptNo: Value('TKX000000$month'),
          dedupeKey: Value('TKX000000$month|1000000'),
        ),
    ]);
    savings = DriftSavingsRepository(db);
    account = (await savings.add(chumz, at: DateTime.utc(2026, 11))).accountId;
    pocket = (await savings.account(account))!.pockets.single.id;
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3000000},
      at: first,
    );
  });

  tearDown(() async {
    await savings.dispose();
    await db.close();
  });

  Future<int> income() async {
    final entries = await DriftTransactionsRepository(db)
        .ledgerEntries(from: DateTime.utc(2026), to: DateTime.utc(2027));
    return LedgerTotals.of(
      entries,
      from: november.startInstant,
      to: november.endInstant,
      currency: 'KES',
      journal: await JournalRepository(db).read(),
    ).incomeMinor;
  }

  /// The interest and correction entries the updates made.
  Future<List<TransactionRecord>> derived() async {
    final t = db.transactions;
    final e = db.savingsEntries;
    final rows =
        await (db.select(t).join([
                innerJoin(e, e.transactionId.equalsExp(t.id)),
              ])
              ..where(
                e.kind.isInValues([
                  SavingsEntryKind.interest,
                  SavingsEntryKind.correction,
                ]),
              )
              ..orderBy([OrderingTerm.asc(t.id)]))
            .get();
    return [for (final r in rows) r.readTable(t)];
  }

  Future<int> held(BookAccount a) async {
    final journal = JournalRepository(db);
    await journal.sync();
    return (await journal.balances())[(a, 'KES')] ?? 0;
  }

  test('unanswered, the 150 is no interest and no income: one correction, '
      'and a question for +150', () async {
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3015000},
      at: second,
    );
    final summary = (await savings.account(account))!;
    expect(summary.balanceMinor, 3015000);
    expect(summary.interestMinor, 0);
    expect(summary.otherChangesMinor, 15000);
    final update = summary.updates.first;
    expect(update.unansweredRiseMinor, 15000);
    expect(update.withinInterestCeiling, isTrue);
    expect(await income(), 0);
    final [row] = await derived();
    expect(row.amountMinor, 15000);
    expect(row.kind, TransactionKind.correction);
    // The money is still the account's: 30,150 on it in the books.
    expect(await held(BookAccount.money(account)), 3015000);
    final stored = await db.select(db.savingsReadings).get();
    expect(stored.map((r) => r.gapIsInterest), [null, null]);
  });

  test('Yes makes the 150 interest income; the correction goes', () async {
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3015000},
      at: second,
    );
    await savings.confirmGap(account, second, true);
    final summary = (await savings.account(account))!;
    expect(summary.interestMinor, 15000);
    expect(summary.otherChangesMinor, 0);
    expect(summary.updates.first.unansweredRiseMinor, 0);
    expect(await income(), 15000);
    final [row] = await derived();
    expect(row.amountMinor, 15000);
    expect(row.direction, TransactionDirection.inflow);
    expect(row.kind, isNull);
    expect(row.counterpartyName, 'Chumz interest');
    expect(await held(BookAccount.money(account)), 3015000);
  });

  test(
    'No leaves the 150 a correction, never income, and asks no more',
    () async {
      await savings.updateBalances(
        account,
        balanceByPocket: {pocket: 3015000},
        at: second,
      );
      await savings.confirmGap(account, second, false);
      final summary = (await savings.account(account))!;
      expect(summary.interestMinor, 0);
      expect(summary.otherChangesMinor, 15000);
      expect(summary.updates.first.unansweredRiseMinor, 0);
      expect(await income(), 0);
      final [row] = await derived();
      expect(row.kind, TransactionKind.correction);
      expect(row.amountMinor, 15000);
    },
  );

  test('a rise beyond what the balance could earn is never interest on its '
      'own; a Yes makes all of it interest (the ceiling is a hint)', () async {
    // 5,150 more in 19 days: a missed 5,000 deposit, or a big return. The
    // records cannot say which.
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3515000},
      at: second,
    );
    var summary = (await savings.account(account))!;
    expect(summary.interestMinor, 0);
    expect(summary.updates.first.unansweredRiseMinor, 515000);
    expect(summary.updates.first.withinInterestCeiling, isFalse);
    expect(await income(), 0);
    await savings.confirmGap(account, second, true);
    summary = (await savings.account(account))!;
    expect(summary.interestMinor, 515000);
    expect(await income(), 515000);
  });

  test('a balance typed with the answer given at once', () async {
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3015000},
      at: second,
      gapIsInterest: true,
    );
    expect((await savings.account(account))!.interestMinor, 15000);
    expect(await income(), 15000);
    final [interest] = await derived();
    expect(
      roleOf(
        (await DriftTransactionsRepository(db).ledgerEntries(
          from: DateTime.utc(2026),
          to: DateTime.utc(2027),
        )).singleWhere((e) => e.id == interest.id),
      ),
      LedgerRole.income,
    );
  });

  test('an answer needs a balance typed then', () async {
    await expectLater(
      savings.confirmGap(account, DateTime.utc(2026, 11, 5), true),
      throwsArgumentError,
    );
  });
}
