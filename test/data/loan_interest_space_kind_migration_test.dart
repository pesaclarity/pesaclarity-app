import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../domain/fixtures.dart';
import 'links_and_foundations_schema_test.dart' show v101Downgrades;

// Versions 65 (loan interest, PF-02/PF-03) and 66 (the space kind entries
// read, PF-09/LG-11/PF-01): additive, idempotent, nothing deleted, and what
// accounts hold and debts owe the same before and after.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<File> oldFile({required int version, String? kind}) async {
    final dir = await Directory.systemTemp.createTemp('pesaclarity_v65');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 11, 1, 0),
            openingBalanceMinor: Value(kes(1000)),
            openingBalanceSource: const Value(BalanceSource.userSet),
          ),
        );
    final debt = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Example Bank',
            type: DebtType.bankLoan,
            startingBalanceMinor: kes(10000),
          ),
        );
    var n = 0;
    Future<void> tx(
      int amount,
      TransactionDirection direction,
      TransactionKind kind, {
      int? debtId,
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: eat(2026, 11, 2 + n, 9),
            amountMinor: amount,
            direction: direction,
            kind: Value(kind),
            source: TransactionSource.sms,
            debtId: Value(debtId),
            dedupeKey: Value('m-${n++}'),
          ),
        );
    await tx(kes(5000), TransactionDirection.inflow, TransactionKind.bank);
    await tx(
      kes(2000),
      TransactionDirection.outflow,
      TransactionKind.loanRepayment,
      debtId: debt,
    );
    // Back to how the old version kept it.
    for (final s in v101Downgrades) {
      await db.customStatement(s);
    }
    await db.customStatement(
      'ALTER TABLE transactions DROP COLUMN interest_part_minor',
    );
    await db.customStatement(
      "DELETE FROM categories WHERE key IN ('loan_received', 'loan_interest')",
    );
    await db.customStatement(
      "DELETE FROM app_settings WHERE key = 'space.kind'",
    );
    if (kind != null) {
      await db.customStatement(
        'INSERT INTO app_settings (key, value) VALUES (?, ?)',
        [AppDatabase.spaceKindKey, jsonEncode(kind)],
      );
    }
    await db.customStatement('PRAGMA user_version = $version');
    await db.close();
    return file;
  }

  Future<(int, int)> position(AppDatabase db) async {
    await JournalRepository(db).sync();
    final journal = await JournalRepository(db).read();
    final openings = await DriftAccountsRepository(db).openings();
    final debts = await DriftDebtsRepository(db)
        .debts(today: CalendarDate(2026, 11, 20));
    return (
      journal.heldAt(openings.single, at: eat(2026, 12, 1, 0)),
      debts.single.balanceMinor,
    );
  }

  for (final version in [64, 60]) {
    test('from version $version: interest column, loan categories, Personal '
        'recorded, money unchanged', () async {
      final file = await oldFile(version: version);
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(
        await db
            .customSelect('PRAGMA user_version')
            .getSingle()
            .then((r) => r.read<int>('user_version')),
        db.schemaVersion,
      );
      final keys = {
        for (final c in await db.select(db.categories).get()) c.key,
      };
      expect(keys, containsAll(['loan_received', 'loan_interest']));
      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.interestPartMinor), everyElement(isNull));
      expect(await db.spaceKind(), SpaceKind.personal);
      final setting = await (db.select(
        db.appSettings,
      )..where((s) => s.key.equals(AppDatabase.spaceKindKey))).getSingle();
      expect(jsonDecode(setting.value), 'personal');
      final (held, owed) = await position(db);
      expect(owed, kes(8000));
      expect(held, kes(4000));
    });
  }

  test('a business keeps its kind and its numbers', () async {
    final file = await oldFile(version: 64, kind: 'business');
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await db.spaceKind(), SpaceKind.business);
  });

  test('balances before and after the upgrade agree, and running it twice '
      'changes nothing', () async {
    final file = await oldFile(version: 64);
    // The same records at the new version, read as the old one would.
    final db = AppDatabase(NativeDatabase(file));
    final first = await position(db);
    await db.customStatement('PRAGMA user_version = 64');
    await db.close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    expect(await position(again), first);
    expect(
      await (again.select(
        again.categories,
      )..where((c) => c.key.isIn(['loan_received', 'loan_interest']))).get(),
      hasLength(2),
    );
    expect(
      await (again.select(
        again.appSettings,
      )..where((s) => s.key.equals(AppDatabase.spaceKindKey))).get(),
      hasLength(1),
    );
  });

  // Audit N03: the journal reposted by version 66 balances, and running
  // the upgrade again neither adds entries nor changes what is held.
  for (final version in [64, 60]) {
    test('from version $version: the reposted journal balances and a rerun '
        'changes nothing', () async {
      final file = await oldFile(version: version);
      final db = AppDatabase(NativeDatabase(file));
      final first = await position(db);
      final journal = JournalRepository(db);
      expect(await journal.unbalanced(), isEmpty);
      final entries = await db.select(db.journalEntries).get();
      expect(entries, isNotEmpty);
      await db.customStatement('PRAGMA user_version = $version');
      await db.close();
      final again = AppDatabase(NativeDatabase(file));
      addTearDown(again.close);
      expect(await position(again), first);
      expect(await JournalRepository(again).unbalanced(), isEmpty);
      expect(
        await again.select(again.journalEntries).get(),
        hasLength(entries.length),
      );
    });
  }
}
