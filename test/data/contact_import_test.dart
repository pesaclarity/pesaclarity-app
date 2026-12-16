// Imports of clients and vendors (version 89, doc 07 V2, approved by the
// owner 2026-12-16): templates, mapping, preview, duplicate merge or skip,
// one-transaction commit, isolation per space and exact undo. Synthetic
// names and PINs only.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/data/repositories/contact_import_repository.dart';
import 'package:pesaclarity/src/domain/consulting/contact_import.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

/// Takes a current file back to version 88.
const v89Downgrades = [
  'DROP TABLE IF EXISTS import_rows',
  'DROP TABLE IF EXISTS import_batches',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  final at = DateTime.utc(2026, 12, 1, 9);

  const file = [
    ['Client', 'PIN', 'E-mail', 'Currency', 'Terms'],
    ['Kito Labs', '', 'new@kito.example', 'usd', '30'],
    ['Nyota Ltd', 'P000000003A', 'a@nyota.example', 'KES', ''],
    ['nyota ltd', '', '', '', ''],
    ['', 'P000000004B', '', '', ''],
    ['Bad PIN Co', 'X12', '', '', ''],
    ['Mto Ltd', '', '', 'KES', '14'],
  ];

  group('preview', () {
    test('the mapping is guessed from the headers', () {
      expect(guessMapping(ImportTarget.clients, file.first), {
        ImportField.name: 0,
        ImportField.kraPin: 1,
        ImportField.email: 2,
        ImportField.currency: 3,
        ImportField.dueDays: 4,
      });
    });

    test('templates carry every field and a synthetic example', () {
      final t = ImportTarget.vendors.template;
      expect(t.first, [for (final f in ImportTarget.vendors.fields) f.label]);
      expect(
        guessMapping(ImportTarget.vendors, t.first).length,
        ImportTarget.vendors.fields.length,
      );
    });

    test('duplicates merge, repeats skip, bad rows are errors', () {
      final rows = buildPreview(
        target: ImportTarget.clients,
        rows: file,
        mapping: guessMapping(ImportTarget.clients, file.first),
        existing: const [ExistingContact(id: 7, name: 'KITO LABS')],
      );
      expect(
        [for (final r in rows) r.action],
        [
          RowAction.merge,
          RowAction.add,
          RowAction.skip,
          RowAction.error,
          RowAction.error,
          RowAction.add,
        ],
      );
      expect(rows.first.matchId, 7);
      expect(rows[1].values, {
        'name': 'Nyota Ltd',
        'kra_pin': 'P000000003A',
        'email': 'a@nyota.example',
        'default_currency': 'KES',
      });
      expect(rows[3].error, 'No name');
      expect(rows[4].error, 'KRA PIN X12');
      expect(rows.map((r) => r.rowNumber), [2, 3, 4, 5, 6, 7]);
    });

    test('a merge fills only empty fields and never the name', () {
      expect(
        mergeFill(
          {'name': 'Kito', 'email': 'old@x', 'phone': null},
          {'name': 'KITO', 'email': 'new@x', 'phone': '0700'},
        ),
        {'phone': '0700'},
      );
    });
  });

  group('commit and undo', () {
    late AppDatabase db;
    late ContactImportRepository repo;
    late ConsultingClientsRepository clients;
    setUp(() {
      db = openTestDatabase();
      repo = ContactImportRepository(db);
      clients = ConsultingClientsRepository(db);
    });
    tearDown(() => db.close());

    Future<int> run(ImportTarget target, List<List<String>> rows) async {
      final mapping = guessMapping(target, rows.first);
      final preview = buildPreview(
        target: target,
        rows: rows,
        mapping: mapping,
        existing: await repo.existing(target),
      );
      return repo.commit(
        target: target,
        fileName: 'clients.csv',
        fileHash: 'h1',
        format: 'csv',
        mapping: mapping,
        rows: preview,
        at: at,
      );
    }

    test('commit adds, merges into empty fields, counts, and undo puts '
        'everything back exactly', () async {
      final kito = await clients.createClient(
        const ClientDetails(name: 'Kito Labs', email: 'old@kito.example'),
        at: at,
      );
      final before = await db.select(db.clients).get();
      final batch = await run(ImportTarget.clients, file);
      final b = (await repo.batches()).single;
      expect(b.id, batch);
      expect([b.added, b.merged, b.skipped, b.failed], [2, 1, 1, 2]);
      final k = await (db.select(
        db.clients,
      )..where((c) => c.id.equals(kito))).getSingle();
      expect(k.email, 'old@kito.example', reason: 'never overwritten');
      expect(k.defaultCurrency, 'USD');
      expect(k.defaultDueDays, 30);
      expect((await clients.allClients()).map((c) => c.name), [
        'Kito Labs',
        'Mto Ltd',
        'Nyota Ltd',
      ]);
      expect(await db.select(db.importRows).get(), hasLength(6));
      expect(await repo.sameFile('h1'), isNotNull);

      await repo.undo(batch, at: at);
      expect(await db.select(db.clients).get(), before);
      expect(await repo.sameFile('h1'), isNull);
      expect(() => repo.undo(batch, at: at), throwsStateError);
    });

    test('a failing row lands nothing', () async {
      final preview = [
        const PreviewRow(
          rowNumber: 2,
          values: {'name': 'Fine Ltd'},
          action: RowAction.add,
        ),
        const PreviewRow(
          rowNumber: 3,
          values: {'name': 'Broken', 'kra_pin': 'bad'},
          action: RowAction.add,
        ),
      ];
      await expectLater(
        repo.commit(
          target: ImportTarget.clients,
          fileName: 'x.csv',
          fileHash: 'h',
          format: 'csv',
          mapping: const {},
          rows: preview,
          at: at,
        ),
        throwsA(anything),
      );
      expect(await db.select(db.clients).get(), isEmpty);
      expect(await db.select(db.importBatches).get(), isEmpty);
    });

    test('undo archives an added client that has been used since', () async {
      final batch = await run(ImportTarget.clients, const [
        ['Name'],
        ['Used Ltd'],
      ]);
      final [c] = await clients.allClients();
      await ConsultingBillingRepository(db).addExpense(
        clientId: c.id,
        supplier: 'Host',
        spentOn: CalendarDate(2026, 11, 2),
        amountMinor: 1000,
        currency: 'KES',
        at: at,
      );
      await repo.undo(batch, at: at);
      expect(await clients.allClients(), isEmpty);
      expect(await clients.allClients(archived: true), hasLength(1));
      expect(await db.select(db.reimbursableExpenses).get(), hasLength(1));
    });

    test('vendors import with kinds', () async {
      await run(ImportTarget.vendors, const [
        ['Vendor', 'Type', 'Website'],
        ['Cloud host', 'Cloud', 'host.example'],
        ['Odd', 'spaceship', ''],
      ]);
      final [v] = await db.select(db.vendors).get();
      expect(
        [v.name, v.kind, v.website],
        ['Cloud host', 'cloud', 'host.example'],
      );
    });
  });

  test('an import in one space leaves another untouched', () async {
    final a = openTestDatabase();
    final b = openTestDatabase();
    addTearDown(a.close);
    addTearDown(b.close);
    await ContactImportRepository(a).commit(
      target: ImportTarget.clients,
      fileName: 'a.csv',
      fileHash: 'h',
      format: 'csv',
      mapping: const {ImportField.name: 0},
      rows: const [
        PreviewRow(rowNumber: 2, values: {'name': 'A'}, action: RowAction.add),
      ],
      at: at,
    );
    expect(await a.select(a.clients).get(), hasLength(1));
    expect(await b.select(b.clients).get(), isEmpty);
    expect(await b.select(b.importBatches).get(), isEmpty);
  });

  test('a version-88 file gains empty import tables; twice changes '
      'nothing', () async {
    final dir = Directory.systemTemp.createTempSync('v89');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(f));
    await ConsultingClientsRepository(db)
        .createClient(const ClientDetails(name: 'Kito Labs'), at: at);
    for (final s in v89Downgrades) {
      await db.customStatement(s);
    }
    final before = await db.select(db.clients).get();
    for (var i = 0; i < 2; i++) {
      await db.customStatement('PRAGMA user_version = 88');
      await db.close();
      db = AppDatabase(NativeDatabase(f));
      expect(await db.select(db.clients).get(), before);
      expect(await db.select(db.importBatches).get(), isEmpty);
    }
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    await db.close();
  });
}
