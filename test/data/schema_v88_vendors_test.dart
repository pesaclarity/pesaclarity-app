// Version 88 (doc 07 V1, approved by the owner 2026-12-16): vendors and the
// reimbursable expense's optional vendor. Additive and nullable; no
// existing value changes and nothing is backfilled. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/data/repositories/vendors_repository.dart';
import 'package:pesaclarity/src/domain/consulting/vendor_details.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

/// Takes a current file back to version 87.
const v88Downgrades = [
  'DROP INDEX IF EXISTS vendors_name',
  'ALTER TABLE reimbursable_expenses DROP COLUMN vendor_id',
  'DROP TABLE IF EXISTS vendors',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v88'));
  tearDown(() => dir.deleteSync(recursive: true));

  final at = DateTime.utc(2026, 12, 1, 9);

  Future<int> expense(AppDatabase db, {int amount = 450000}) async {
    final client = await ConsultingClientsRepository(db)
        .createClient(const ClientDetails(name: 'Kito Labs'), at: at);
    return ConsultingBillingRepository(db).addExpense(
      clientId: client,
      supplier: 'Cloud host',
      spentOn: CalendarDate(2026, 11, 20),
      amountMinor: amount,
      currency: 'USD',
      at: at,
    );
  }

  Future<List<Map<String, Object?>>> expenses(AppDatabase db) async => [
    for (final r
        in await db
            .customSelect('SELECT * FROM reimbursable_expenses ORDER BY id')
            .get())
      r.data,
  ];

  test('a version-87 file keeps every value and gains an empty vendors '
      'table and a null vendor on each expense', () async {
    final file = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    await expense(db);
    for (final s in v88Downgrades) {
      await db.customStatement(s);
    }
    final balances = (await UpgradeFigures.read(db)).balances;
    final before = await expenses(db);
    await db.customStatement('PRAGMA user_version = 87');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect((await UpgradeFigures.read(db)).balances, balances);
    final after = await expenses(db);
    expect([
      for (final r in after) {...r}..remove('vendor_id'),
    ], before);
    expect([for (final r in after) r['vendor_id']], [null]);
    expect(await db.select(db.vendors).get(), isEmpty);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  test('running the step twice changes nothing more', () async {
    final file = File('${dir.path}/twice.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final id = await expense(db);
    await VendorsRepository(db).linkExpense(
      id,
      await VendorsRepository(db)
          .create(const VendorDetails(name: 'Cloud host'), at: at),
    );
    await db.customStatement('PRAGMA user_version = 87');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final first = await expenses(db);
    final vendors = await db.select(db.vendors).get();
    await db.customStatement('PRAGMA user_version = 87');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await expenses(db), first);
    expect(await db.select(db.vendors).get(), vendors);
    expect(first.single['vendor_id'], vendors.single.id);
  });

  group('vendors', () {
    late AppDatabase db;
    late VendorsRepository repo;
    setUp(() {
      db = openTestDatabase();
      repo = VendorsRepository(db);
    });
    tearDown(() => db.close());

    test('V1: create, edit, archive and restore', () async {
      final id = await repo.create(
        const VendorDetails(
          name: ' Cloud host ',
          kind: VendorKind.cloud,
          kraPin: 'p000000001y',
          currency: 'usd',
        ),
        at: at,
      );
      final [v] = await repo.all();
      expect(v.id, id);
      expect(v.name, 'Cloud host');
      expect(v.kind, 'cloud');
      expect(v.kraPin, 'P000000001Y');
      expect(v.defaultCurrency, 'USD');
      await repo.update(id, const VendorDetails(name: 'Cloud host Ltd'));
      expect((await repo.byId(id))!.name, 'Cloud host Ltd');
      expect((await repo.byId(id))!.kind, isNull);
      await repo.archive(id, at: at);
      expect(await repo.all(), isEmpty);
      expect(await repo.all(archived: true), hasLength(1));
      await repo.restore(id);
      expect(await repo.all(), hasLength(1));
    });

    test('V1: a PIN on another vendor, a blank name and a bad currency '
        'are refused', () async {
      await repo.create(
        const VendorDetails(name: 'A', kraPin: 'P000000001Y'),
        at: at,
      );
      expect(
        () => repo.create(
          const VendorDetails(name: 'B', kraPin: 'P000000001Y'),
          at: at,
        ),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('A')),
        ),
      );
      expect(
        () => repo.create(const VendorDetails(name: '  '), at: at),
        throwsArgumentError,
      );
      expect(
        () => repo.create(
          const VendorDetails(name: 'C', currency: 'US'),
          at: at,
        ),
        throwsArgumentError,
      );
      expect(await repo.all(), hasLength(1));
    });

    test('V1: linking keeps the supplier text and the amount; spending '
        'is summed per currency; deleting nothing', () async {
      final e1 = await expense(db);
      final vendor = await repo.create(
        const VendorDetails(name: 'Cloud host'),
        at: at,
      );
      final before = (await expenses(db)).single;
      await repo.linkExpense(e1, vendor);
      final after = (await expenses(db)).single;
      expect({...after}..remove('vendor_id'), {...before}..remove('vendor_id'));
      expect(after['vendor_id'], vendor);
      expect(after['supplier'], 'Cloud host');
      expect(await repo.spentByVendor(), {
        vendor: {'USD': 450000},
      });
      await repo.linkExpense(e1, null);
      expect(await repo.spentByVendor(), isEmpty);
    });
  });
}
