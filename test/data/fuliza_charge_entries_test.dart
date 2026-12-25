// Audit D6 in the stored journal: a day's Fuliza charge is its own entry,
// kept as posted from one sync to the next; version 97 posts M-Pesa
// accounts again so stored journals follow. Synthetic data only.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';

import '../domain/fixtures.dart';
import '../helpers/fuliza_rules.dart';
import '../helpers/test_app.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<int> account(AppDatabase db, String name, AccountType type) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingBalanceMinor: const Value(0),
          openingDate: DateTime.utc(2026, 10),
        ),
      );

  Future<void> add(
    AppDatabase db,
    int accountId,
    DateTime at,
    int amount, {
    TransactionKind kind = TransactionKind.paybill,
    TransactionDirection direction = TransactionDirection.outflow,
    int fee = 0,
    int? balance,
    int? owed,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: at,
          amountMinor: amount,
          direction: direction,
          kind: Value(kind),
          feeMinor: Value(fee),
          source: TransactionSource.sms,
          balanceAfterMinor: Value(balance),
          owedAfterMinor: Value(owed),
        ),
      );

  Future<List<JournalEntryRow>> live(AppDatabase db) async {
    final all = await db.select(db.journalEntries).get();
    final reversed = {for (final e in all) ?e.reverses};
    return [
      for (final e in all)
        if (e.reverses == null && !reversed.contains(e.id)) e,
    ];
  }

  test(
    'a day\'s charge is its own entry, unchanged by the next sync',
    () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      // How a day's charge posts once a verified price list is in force
      // (D2): the app's own list is not verified and books none.
      final journal = JournalRepository(
        db,
        clock: () => eat(2026, 12, 1),
        fulizaRules: verifiedTestRules,
      );
      final mpesa = await account(db, 'M-Pesa', AccountType.mpesa);
      await add(db, mpesa, eat(2026, 10, 30, 9), kes(1000), balance: 0);
      await add(
        db,
        mpesa,
        eat(2026, 10, 30, 9).add(const Duration(seconds: 20)),
        kes(1000),
        kind: TransactionKind.fulizaDraw,
        direction: TransactionDirection.inflow,
        fee: kes(10),
        owed: kes(1010),
      );
      await add(db, mpesa, eat(2026, 11, 2, 9), kes(100), balance: 0);
      await add(
        db,
        mpesa,
        eat(2026, 11, 2, 9).add(const Duration(seconds: 20)),
        kes(100),
        kind: TransactionKind.fulizaDraw,
        direction: TransactionDirection.inflow,
        fee: kes(1),
        owed: kes(1141),
      );
      await journal.sync();

      final charges = [
        for (final e in await live(db))
          if (e.sourceKind == JournalSource.fulizaCharge) e.memo,
      ];
      expect(
        charges,
        unorderedEquals([
          'fuliza-charge/2026-10-31',
          'fuliza-charge/2026-11-01',
          'fuliza-charge/2026-11-02',
        ]),
      );

      // Nothing changed: nothing posted or reversed.
      final again = await journal.rebuild();
      expect((again.posted, again.reversed), (0, 0));

      // A later payment leaves the charges as posted.
      await add(db, mpesa, eat(2026, 11, 20, 9), kes(5), balance: 0);
      await journal.sync();
      final all = await db.select(db.journalEntries).get();
      final reversed = {for (final e in all) ?e.reverses};
      expect(
        all.where(
          (e) =>
              e.sourceKind == JournalSource.fulizaCharge &&
              (e.reverses != null || reversed.contains(e.id)),
        ),
        isEmpty,
      );
    },
  );

  test('with no verified price list, the 30 the totals show is no charge '
      'and stays unexplained (D2, D8)', () async {
    // Owed 1,010 after the first draw (1,000 and its printed 10), 1,141
    // after the second (100 and its printed 1): 1,141 - 1,010 - 101 = 30
    // nobody's message explains. Only the unverified version 1 in force,
    // as before 1 October 2022.
    final db = openTestDatabase();
    addTearDown(db.close);
    final journal = JournalRepository(
      db,
      clock: () => eat(2026, 12, 1),
      fulizaRules: unverifiedTestRules,
    );
    final mpesa = await account(db, 'M-Pesa', AccountType.mpesa);
    await add(db, mpesa, eat(2026, 10, 30, 9), kes(1000), balance: 0);
    await add(
      db,
      mpesa,
      eat(2026, 10, 30, 9).add(const Duration(seconds: 20)),
      kes(1000),
      kind: TransactionKind.fulizaDraw,
      direction: TransactionDirection.inflow,
      fee: kes(10),
      owed: kes(1010),
    );
    await add(db, mpesa, eat(2026, 11, 2, 9), kes(100), balance: 0);
    await add(
      db,
      mpesa,
      eat(2026, 11, 2, 9).add(const Duration(seconds: 20)),
      kes(100),
      kind: TransactionKind.fulizaDraw,
      direction: TransactionDirection.inflow,
      fee: kes(1),
      owed: kes(1141),
    );
    await journal.sync();
    expect([
      for (final e in await live(db))
        if (e.sourceKind == JournalSource.fulizaCharge) e,
    ], isEmpty);
    final balances = await journal.balances();
    expect(balances[(BookAccount.fulizaOwed(mpesa), 'KES')]?.abs(), kes(1141));
    expect(balances[(BookAccount.notYetSorted, 'KES')]?.abs(), kes(30));
    // Only the access fees the draws printed (10 + 1) are charges.
    expect(balances[(BookAccount.fulizaCharges, 'KES')]?.abs(), kes(11));
    expect((await journal.rebuild()).posted, 0);
  });

  test('version 97 posts M-Pesa accounts again, and deletes nothing', () async {
    final dir = Directory.systemTemp.createTempSync('v97');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final mpesa = await account(db, 'M-Pesa', AccountType.mpesa);
    final bank = await account(db, 'KCB', AccountType.bank);
    await add(db, mpesa, eat(2026, 10, 30, 9), kes(1000), balance: 0);
    await JournalRepository(db, clock: () => eat(2026, 12, 1)).sync();
    final entries = await db.select(db.journalEntries).get();
    expect(await db.select(db.journalDirty).get(), isEmpty);
    await db.customStatement('PRAGMA user_version = 96');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(
      [for (final d in await db.select(db.journalDirty).get()) d.accountId],
      [mpesa],
    );
    expect(bank, isNot(mpesa));
    expect(await db.select(db.journalEntries).get(), entries);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });
}
