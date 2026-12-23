import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../domain/fixtures.dart';
import 'links_and_foundations_schema_test.dart' show v101Downgrades;

// Version 67 onwards (interest screens): additive, idempotent, nothing
// deleted, and what debts owe the same before and after.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  /// A database as version [version] kept it, with a debt and a payment
  /// recorded by hand.
  Future<File> oldFile(int version) async {
    final dir = await Directory.systemTemp.createTemp('pesaclarity_v67');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    final debt = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Example Bank',
            type: DebtType.bankLoan,
            startingBalanceMinor: kes(10000),
            annualRateBasisPoints: const Value(1300),
          ),
        );
    await db
        .into(db.loanPayments)
        .insert(
          LoanPaymentsCompanion.insert(
            debtId: Value(debt),
            paidOn: eat(2026, 11, 3, 9),
            amountMinor: kes(2000),
          ),
        );
    // Back to how the old version kept it.
    for (final statement in [...v101Downgrades, ...downgrades(version)]) {
      await db.customStatement(statement);
    }
    await db.customStatement('PRAGMA user_version = $version');
    await db.close();
    return file;
  }

  Future<int> owed(AppDatabase db) async =>
      (await DriftDebtsRepository(db).debts(today: CalendarDate(2026, 11, 20)))
          .single
          .balanceMinor;

  for (final version in [66, 60]) {
    test('from version $version: new columns empty, debt unchanged', () async {
      final db = AppDatabase(NativeDatabase(await oldFile(version)));
      addTearDown(db.close);
      expect(
        await db
            .customSelect('PRAGMA user_version')
            .getSingle()
            .then((r) => r.read<int>('user_version')),
        db.schemaVersion,
      );
      final payments = await db.select(db.loanPayments).get();
      expect(payments.single.interestPartMinor, isNull);
      expect(await owed(db), kes(8000));
      await checkUpgraded(db);
    });
  }

  test('running the upgrade twice changes nothing', () async {
    final file = await oldFile(66);
    final db = AppDatabase(NativeDatabase(file));
    final first = await owed(db);
    await db.customStatement('PRAGMA user_version = 66');
    await db.close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    expect(await owed(again), first);
    expect(await again.select(again.loanPayments).get(), hasLength(1));
    await checkUpgraded(again);
  });
}

/// Statements that take a current database back to what [version] kept.
/// (Each goes only below the version that added it: 67, 68 and 69.)
List<String> downgrades(int version) => [
  if (version < 67) 'ALTER TABLE loan_payments DROP COLUMN interest_part_minor',
  if (version < 68) 'ALTER TABLE debts DROP COLUMN interest_method',
  if (version < 69) 'DROP TABLE account_rates',
];

/// Checks what each step after version 66 leaves behind.
Future<void> checkUpgraded(AppDatabase db) async {
  // Every loan kept so far reads as reducing balance.
  final debt = await db.select(db.debts).getSingle();
  expect(debt.interestMethod, isNull);
  expect(debt.annualRateBasisPoints, 1300);
  // Rates on savings start empty.
  expect(await db.select(db.accountRates).get(), isEmpty);
  // Version 70: a rate marks its account changed for a shared space.
  final triggers = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'trigger' "
        "AND tbl_name = 'account_rates' ORDER BY name",
      )
      .get();
  expect(triggers.map((r) => r.read<String>('name')), [
    'account_rates_share_delete',
    'account_rates_share_insert',
    'account_rates_share_update',
  ]);
}
