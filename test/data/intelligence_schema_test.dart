// Versions 91 and 92 (intelligence SC-1, SC-2, SC-3, SC-5, SC-6, SC-7, SC-8,
// SC-9, approved by the owner 2026-12-16). Additive; the only backfill marks
// keyed system seeds. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/domain/categories/system_categories.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:sqlite3/sqlite3.dart';

/// Takes a current file back to version 91.
const v92Downgrades = [
  'DROP TABLE IF EXISTS budget_revisions',
  'DROP TABLE IF EXISTS leakage_events',
  'DROP TABLE IF EXISTS leakage_assessments',
  'DROP TABLE IF EXISTS spending_priorities',
  'DROP TABLE IF EXISTS category_merge_moves',
  'DROP TABLE IF EXISTS category_merges',
];

/// Takes a version-91 file back to version 90.
const v91Downgrades = [
  'ALTER TABLE budget_snapshots DROP COLUMN original_planned_minor',
  'ALTER TABLE transaction_parts DROP COLUMN cost_type',
  'ALTER TABLE categories DROP COLUMN is_system',
  'ALTER TABLE categories DROP COLUMN position',
  'ALTER TABLE categories DROP COLUMN archived_at',
];

/// Rows of [sql] read straight from [file], without upgrading it.
List<Map<String, Object?>> sqliteRows(File file, String sql) {
  final db = sqlite3.open(file.path);
  try {
    return [for (final r in db.select(sql)) Map.of(r)];
  } finally {
    db.dispose();
  }
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v92'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<List<Map<String, Object?>>> categories(AppDatabase db) async => [
    for (final r
        in await db.customSelect('SELECT * FROM categories ORDER BY id').get())
      r.data,
  ];

  Future<File> version90(String name) async {
    final file = File('${dir.path}/$name.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'My side hustle',
            type: CategoryType.expense,
          ),
        );
    for (final s in [...v92Downgrades, ...v91Downgrades]) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = 90');
    await db.close();
    return file;
  }

  test('a version-90 file keeps every value, flags keyed system seeds only '
      'and gains empty tables', () async {
    final file = await version90('old');
    final before = [
      for (final r in sqliteRows(file, 'SELECT * FROM categories ORDER BY id'))
        r,
    ];
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final after = await categories(db);
    expect(after, hasLength(before.length), reason: 'nothing re-seeded');
    expect([
      for (final r in after)
        {...r}..removeWhere(
          (k, _) => const {'is_system', 'archived_at', 'position'}.contains(k),
        ),
    ], before);
    expect((await UpgradeFigures.read(db)).balances, isNotNull);
    for (final row in after) {
      final key = row['key'] as String?;
      final type = CategoryType.values.byName(row['type']! as String);
      expect(
        row['is_system'] == 1,
        isSystemCategory(key, type),
        reason: '${row['name']}',
      );
      expect(row['archived_at'], isNull);
      expect(row['position'], isNull);
    }
    final mine = after.singleWhere((r) => r['name'] == 'My side hustle');
    expect(mine['is_system'], 0, reason: 'user categories untouched');
    for (final table in [
      'category_merges',
      'category_merge_moves',
      'spending_priorities',
      'leakage_assessments',
      'leakage_events',
      'budget_revisions',
    ]) {
      final n = await db.customSelect('SELECT COUNT(*) AS n FROM $table').get();
      expect(n.single.read<int>('n'), 0, reason: table);
    }
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  test('running the steps twice changes nothing more', () async {
    final file = await version90('twice');
    var db = AppDatabase(NativeDatabase(file));
    final first = await categories(db);
    await db.customStatement('PRAGMA user_version = 90');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await categories(db), first);
  });

  test('a custom start is never re-seeded with defaults', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final seeded = await categories(db);
    // The person started Custom: only system categories stay.
    await db.customStatement('DELETE FROM categories WHERE is_system = 0');
    await db.customStatement(
      "INSERT INTO app_settings (key, value) VALUES "
      "('$categoriesTemplateKey', '{\"template\":\"custom\"}')",
    );
    final custom = await categories(db);
    expect(custom.length, lessThan(seeded.length));
    await db.seedDefaultCategories();
    expect(await categories(db), custom);
  });

  test('an assessment must be positive and name a transaction', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // Not positive, and no such transaction: refused.
    await expectLater(
      db.customStatement(
        'INSERT INTO leakage_assessments (transaction_id, component, '
        "amount_minor, state, rules, created_at, updated_at) VALUES "
        "(999, 'whole', 0, 'potential', 'R7', 0, 0)",
      ),
      throwsA(anything),
    );
  });
}
