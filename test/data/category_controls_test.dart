// SC-1, SC-2, SC-3, SC-5: archive, order, move and merge categories, with
// system categories protected and merges undone exactly. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_controls_repository.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late CategoryControlsRepository repo;
  setUp(() {
    db = openTestDatabase();
    repo = CategoryControlsRepository(db);
  });
  tearDown(() => db.close());

  final at = DateTime.utc(2026, 12, 16, 9);

  Future<Category> byKey(String key) =>
      (db.select(db.categories)..where((c) => c.key.equals(key))).getSingle();

  Future<int> mine(String name, {int? parentId}) => db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: name,
          type: CategoryType.expense,
          parentId: Value(parentId),
        ),
      );

  Future<int> spend(int categoryId) async {
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Wallet $categoryId',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: at,
            amountMinor: 50000,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(categoryId),
          ),
        );
  }

  Future<int?> categoryOf(int tx) async => (await (db.select(
    db.transactions,
  )..where((t) => t.id.equals(tx))).getSingle()).categoryOverrideId;

  test('seeded accounting categories are system ones', () async {
    expect((await byKey('tax')).isSystem, isTrue);
    expect((await byKey('own_transfer')).isSystem, isTrue);
    expect((await byKey('groceries')).isSystem, isFalse);
  });

  test('archive and restore keep the records; system ones refuse', () async {
    final id = await mine('Side hustle');
    final tx = await spend(id);
    await repo.archive(id, at: at);
    expect(
      (await (db.select(
        db.categories,
      )..where((c) => c.id.equals(id))).getSingle()).archivedAt?.toUtc(),
      at,
    );
    expect(await categoryOf(tx), id);
    await repo.restore(id);
    expect(
      (await (db.select(
        db.categories,
      )..where((c) => c.id.equals(id))).getSingle()).archivedAt,
      isNull,
    );
    final tax = await byKey('tax');
    expect(
      () => repo.archive(tax.id, at: at),
      throwsA(isA<CategoryChangeRefused>()),
    );
  });

  test('reorder and move under a parent of the same type, one level', () async {
    final a = await mine('Alpha');
    final b = await mine('Beta');
    await repo.reorder([b, a]);
    final rows = await (db.select(
      db.categories,
    )..where((c) => c.id.isIn([a, b]))).get();
    expect({for (final r in rows) r.id: r.position}, {b: 0, a: 1});
    await repo.move(b, a);
    final child = await mine('Gamma', parentId: b);
    expect(() => repo.move(a, child), throwsA(isA<CategoryChangeRefused>()));
    final savings = await byKey('savings');
    expect(
      () => repo.move(savings.id, a),
      throwsA(isA<CategoryChangeRefused>()),
    );
  });

  test('merge moves every record and undo moves exactly those back', () async {
    final from = await mine('Snacks two');
    final into = (await byKey('groceries')).id;
    final sub = await mine('Crisps', parentId: from);
    final moved = await spend(from);
    final stays = await spend(into);
    final mergeId = await repo.merge(from, into, at: at);
    expect(await categoryOf(moved), into);
    expect(
      (await (db.select(
        db.categories,
      )..where((c) => c.id.equals(sub))).getSingle()).parentId,
      into,
    );
    // Recorded since the merge: stays where the person put it.
    final later = await spend(into);
    await repo.undoMerge(mergeId, at: at);
    expect(await categoryOf(moved), from);
    expect(await categoryOf(stays), into);
    expect(await categoryOf(later), into);
    expect(
      (await (db.select(
        db.categories,
      )..where((c) => c.id.equals(sub))).getSingle()).parentId,
      from,
    );
    expect(
      (await (db.select(
        db.categories,
      )..where((c) => c.id.equals(from))).getSingle()).archivedAt,
      isNull,
    );
    // Undone once only.
    await repo.undoMerge(mergeId, at: at);
    expect(await categoryOf(moved), from);
  });

  test('a system category cannot be merged away; types must match', () async {
    final tax = (await byKey('tax')).id;
    final groceries = (await byKey('groceries')).id;
    expect(
      () => repo.merge(tax, groceries, at: at),
      throwsA(isA<CategoryChangeRefused>()),
    );
    final salary = (await byKey('salary')).id;
    expect(
      () => repo.merge(groceries, salary, at: at),
      throwsA(isA<CategoryChangeRefused>()),
    );
  });

  test('a merge never leaves a subcategory under a subcategory', () async {
    final parent = await mine('Errands');
    final child = await mine('Courier', parentId: parent);
    final other = await mine('Deliveries');
    final otherChild = await mine('Parcels', parentId: other);
    await expectLater(
      repo.merge(parent, child, at: at),
      throwsA(isA<CategoryChangeRefused>()),
    );
    await expectLater(
      repo.merge(parent, otherChild, at: at),
      throwsA(isA<CategoryChangeRefused>()),
    );
    // Into a top-level one: its subcategory follows.
    await repo.merge(parent, other, at: at);
    final moved = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(child))).getSingle();
    expect(moved.parentId, other);
  });

  test('the merge preview counts what would move', () async {
    final snacks = await mine('Late snacks');
    await spend(snacks);
    await spend(snacks);
    await db
        .into(db.budgetItems)
        .insert(
          BudgetItemsCompanion.insert(
            month: 202612,
            name: 'Late snacks',
            categoryId: Value(snacks),
            amountMinor: 200000,
            kind: BudgetItemKind.oneOff,
          ),
        );
    final preview = await repo.mergePreview(snacks);
    expect(preview.transactions, 2);
    expect(preview.payees, 0);
    expect(preview.budgetLines, 1);
    expect(preview.budgetedMinor, 200000);
    expect(await repo.budgetedMinor(snacks, 202612), 200000);
    expect(await repo.budgetedMinor(snacks, 202611), 0);
  });

  test('a custom start keeps system categories only and stays so', () async {
    await db.chooseCategoryTemplate(custom: true);
    final left = await db.select(db.categories).get();
    expect(left, isNotEmpty);
    expect(left.every((c) => c.isSystem), isTrue);
    await db.seedDefaultCategories();
    expect(await db.select(db.categories).get(), hasLength(left.length));
  });

  test('a default start keeps the defaults', () async {
    final before = await db.select(db.categories).get();
    await db.chooseCategoryTemplate(custom: false);
    expect(await db.select(db.categories).get(), hasLength(before.length));
  });
}
