// Version 83 (approved by the owner 2026-12-15): Personal spaces already on
// version 82 gain the Begging spending category. A category the person made
// with that name takes the leakage key instead of a second row; other rows
// and other kinds of space are left alone. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/categories/default_categories.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';

/// Takes a current Personal file back to version 82.
const v83Downgrades = ["DELETE FROM categories WHERE key = 'begging'"];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v83'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// A version-82 file of [kind], after [seed].
  Future<File> v82({
    SpaceKind kind = SpaceKind.personal,
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    if (kind != SpaceKind.personal) await db.becomeSpace(kind);
    for (final s in v83Downgrades) {
      await db.customStatement(s);
    }
    await seed?.call(db);
    await db.customStatement('PRAGMA user_version = 82');
    await db.close();
    return file;
  }

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String t) async => [
    for (final r in await db.customSelect('SELECT * FROM $t ORDER BY id').get())
      r.data,
  ];

  Future<List<Category>> begging(AppDatabase db) async => [
    for (final c in await db.select(db.categories).get())
      if (categoryNameKey(c.name) == 'begging') c,
  ];

  test('a new Personal file has Begging', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final found = await begging(db);
    expect(found.map((c) => c.key), ['begging']);
  });

  test(
    'from 82 without Begging: exactly one added, nothing else changed',
    () async {
      late List<Map<String, Object?>> before;
      final file = await v82(
        seed: (db) async => before = await rows(db, 'categories'),
      );
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
      final found = await begging(db);
      expect(found, hasLength(1));
      expect(found.single.key, 'begging');
      expect(found.single.type, CategoryType.expense);
      final after = await rows(db, 'categories');
      expect(after.where((r) => r['key'] != 'begging').toList(), before);
    },
  );

  test('from 82 with the person\'s own "begging": no duplicate, and its '
      'spending counts as a leakage', () async {
    late List<Map<String, Object?>> txBefore;
    late List<Map<String, Object?>> plansBefore;
    final file = await v82(
      seed: (db) async {
        final own = await db
            .into(db.categories)
            .insert(
              CategoriesCompanion.insert(
                name: 'begging',
                type: CategoryType.expense,
              ),
            );
        final account = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Sample wallet',
                type: AccountType.cash,
                openingDate: DateTime.utc(2026),
              ),
            );
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: account,
                occurredAt: DateTime.utc(2026, 3, 2),
                amountMinor: 20000,
                direction: TransactionDirection.outflow,
                source: TransactionSource.manual,
                categoryOverrideId: Value(own),
              ),
            );
        txBefore = await rows(db, 'transactions');
        plansBefore = await rows(db, 'budget_items');
      },
    );
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final found = await begging(db);
    expect(found, hasLength(1));
    expect(found.single.name, 'begging');
    expect(found.single.key, 'begging');
    expect(await rows(db, 'transactions'), txBefore);
    expect(await rows(db, 'budget_items'), plansBefore);

    final entries = await DriftTransactionsRepository(
      db,
    ).categoryEntries(from: DateTime.utc(2026, 3), to: DateTime.utc(2026, 4));
    final leak = LeakageBreakdown.of(
      entries,
      from: DateTime.utc(2026, 3),
      to: DateTime.utc(2026, 4),
    );
    // Begging stays leakage (owner, 2026-12-16): confirmed by the category.
    expect(leak.totalMinor, 20000);
    expect(leak.confirmedByCategoryMinor, 20000);
  });

  test('a Business space is untouched', () async {
    late List<Map<String, Object?>> before;
    final file = await v82(
      kind: SpaceKind.business,
      seed: (db) async => before = await rows(db, 'categories'),
    );
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await db.spaceKind(), SpaceKind.business);
    expect(await rows(db, 'categories'), before);
    expect(await begging(db), isEmpty);
  });

  test('running the step twice changes nothing', () async {
    final file = await v82();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final once = await rows(db, 'categories');
    await db.transaction(db.seedBeggingCategory);
    expect(await rows(db, 'categories'), once);
  });
}
