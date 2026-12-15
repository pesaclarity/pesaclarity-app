// Version 84 (doc 15 §A.6, approved by the owner 2026-12-15): statutory KES
// conversion columns on transactions. Additive and nullable: rows already
// there stay null ("needs rate"), nothing else changes, and a rate the
// person set is never rewritten unless they ask. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// Takes a current file back to version 83.
const v84Downgrades = [
  'ALTER TABLE transactions DROP COLUMN tax_kes_amount_minor',
  'ALTER TABLE transactions DROP COLUMN tax_kes_rate_micros',
  'ALTER TABLE transactions DROP COLUMN tax_kes_rate_source',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v84'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<int> account(AppDatabase db) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'Sample USD bank',
          type: AccountType.bank,
          currency: const Value('USD'),
          openingDate: DateTime.utc(2026),
        ),
      );

  Future<int> receipt(AppDatabase db, int acc, int minor, String currency) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: acc,
          occurredAt: DateTime.utc(2026, 10, 20),
          amountMinor: minor,
          direction: TransactionDirection.inflow,
          currency: Value(currency),
          fxRateMicros: const Value(129000000),
          fxRateCurrency: const Value('KES'),
          source: TransactionSource.manual,
        ),
      );

  Future<List<Map<String, Object?>>> rows(AppDatabase db) async => [
    for (final r
        in await db
            .customSelect('SELECT * FROM transactions ORDER BY id')
            .get())
      r.data,
  ];

  test(
    'a version-83 file upgrades with every row unchanged and null rates',
    () async {
      final file = File('${dir.path}/old.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      final acc = await account(db);
      await receipt(db, acc, 26335, 'USD');
      await receipt(db, acc, 1500000, 'KES');
      for (final s in v84Downgrades) {
        await db.customStatement(s);
      }
      final before = await rows(db);
      await db.customStatement('PRAGMA user_version = 83');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final after = await rows(db);
      expect(after, hasLength(before.length));
      for (final (i, r) in after.indexed) {
        expect(r['tax_kes_amount_minor'], isNull);
        expect(r['tax_kes_rate_micros'], isNull);
        expect(r['tax_kes_rate_source'], isNull);
        expect({
          for (final MapEntry(:key, :value) in r.entries)
            if (!key.startsWith('tax_kes_')) key: value,
        }, before[i]);
      }
      expect(await DriftTaxRepository(db).taxKesRates(), isEmpty);
      // Running the step again changes nothing.
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    },
  );

  test('a rate converts exactly and is never rewritten silently', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DriftTaxRepository(db);
    final acc = await account(db);
    final usd = await receipt(db, acc, 26335, 'USD');
    final jpy = await receipt(db, acc, 1234567, 'JPY');
    final kes = await receipt(db, acc, 100, 'KES');

    // USD 263.35 at 129.123456 = KES 34,004.66 (34,004.6631... rounded).
    await repo.setTaxKesRate(usd, rateMicros: 129123456, source: 'Typed in');
    // JPY has no minor digits: 1,234,567 yen at 0.861234 = KES 1,063,251.08.
    await repo.setTaxKesRate(
      jpy,
      rateMicros: 861234,
      source: 'CBK, day of receipt',
    );
    final t = {for (final r in await db.select(db.transactions).get()) r.id: r};
    expect(t[usd]!.taxKesAmountMinor, 3400466);
    expect(t[jpy]!.taxKesAmountMinor, 106325108);
    expect(t[usd]!.fxRateMicros, 129000000, reason: "the person's own rate");
    expect(t[usd]!.taxKesRateSource, 'Typed in');

    await expectLater(
      repo.setTaxKesRate(usd, rateMicros: 130000000, source: 'Online'),
      throwsA(isA<TaxKesRateSetError>()),
    );
    expect(
      (await (db.select(
        db.transactions,
      )..where((r) => r.id.equals(usd))).getSingle()).taxKesRateMicros,
      129123456,
    );
    await repo.setTaxKesRate(
      usd,
      rateMicros: 130000000,
      source: 'Changed by you',
      replace: true,
    );
    expect((await repo.taxKesRates())[usd], 130000000);
    await expectLater(
      repo.setTaxKesRate(kes, rateMicros: 1000000, source: 'x'),
      throwsArgumentError,
    );
  });

  test('VAT and income return obligations are not kept', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaxObligationsRepository(db);
    for (final k in [ObligationKind.vat, ObligationKind.income]) {
      await expectLater(
        repo.record(
          kind: k,
          period: '2026',
          dueOn: CalendarDate(2027, 6, 30),
          amountMinor: 100,
          packVersion: '1',
          at: DateTime.utc(2026, 12, 15),
        ),
        throwsArgumentError,
      );
    }
    expect(await db.select(db.taxObligations).get(), isEmpty);
  });
}
