// D-T (06, 07; owner approved 2026-12-16): new spaces start on the default
// template; an existing space moves only when the person opts in, with
// ids kept, nothing deleted, Friends and social merged only on confirm,
// and the month's total unchanged. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_template_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/categories/category_templates.dart';
import 'package:pesaclarity/src/domain/categories/system_categories.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late CategoryTemplateRepository repo;
  final at = DateTime.utc(2026, 12, 16, 9);
  setUp(() {
    db = openTestDatabase();
    repo = CategoryTemplateRepository(db, clock: () => at);
  });
  tearDown(() => db.close());

  Future<Category?> byKey(String key) => (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingleOrNull();

  Future<int> spend(int categoryId, int amountMinor) async {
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
            amountMinor: amountMinor,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(categoryId),
          ),
        );
  }

  Future<int> monthSpending() async {
    final entries = await DriftTransactionsRepository(db)
        .categoryEntries(from: DateTime.utc(2026, 12), to: DateTime.utc(2027));
    return entries.fold<int>(0, (sum, e) => sum + spendingOf(e));
  }

  test('an existing space is offered the restructure, not given it', () async {
    expect(await repo.offered(), isTrue);
    expect((await byKey('groceries'))!.name, 'Groceries and household');
    expect(await byKey('food'), isNull);
  });

  test('opt-in keeps every id and row, and the month total', () async {
    final groceries = (await byKey('groceries'))!;
    final fuel = (await byKey('fuel'))!;
    final friends = (await byKey('friends_social'))!;
    final tx1 = await spend(groceries.id, 120000);
    await spend(fuel.id, 50000);
    await spend(friends.id, 30000);
    final before = await db.select(db.categories).get();
    final total = await monthSpending();

    final lines = await repo.preview();
    final fuelLine = lines.singleWhere(
      (l) =>
          l.change.key == 'fuel' &&
          l.change.action == RestructureAction.moveUnder,
    );
    expect(fuelLine.transactions, 1);
    expect(fuelLine.change.label, 'Fuel → Transport › Fuel');

    await repo.apply(mergeFriends: false);
    final after = await db.select(db.categories).get();
    // No row deleted, every id kept.
    expect(
      after.map((c) => c.id).toSet().containsAll(before.map((c) => c.id)),
      isTrue,
    );
    expect(await monthSpending(), total);
    final food = (await byKey('food'))!;
    final moved = (await byKey('groceries'))!;
    expect(moved.id, groceries.id);
    expect(moved.parentId, food.id);
    expect(moved.name, 'Groceries');
    expect((await byKey('fuel'))!.parentId, (await byKey('transport'))!.id);
    // Begging stays on its own, under its own name.
    final begging = (await byKey('begging'))!;
    expect(begging.parentId, isNull);
    expect(begging.name, 'Begging');
    // Friends and social stays without a confirm.
    expect((await byKey('friends_social'))!.archivedAt, isNull);
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(tx1))).getSingle();
    expect(row.categoryOverrideId, groceries.id);
    expect(await repo.offered(), isFalse);
  });

  test(
    'a renamed category keeps its name; a user-made one is untouched',
    () async {
      final groceries = (await byKey('groceries'))!;
      await (db.update(db.categories)..where((c) => c.id.equals(groceries.id)))
          .write(const CategoriesCompanion(name: Value('Shopping at Naivas')));
      final mine = await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Chicken feed',
              type: CategoryType.expense,
            ),
          );
      await repo.apply(mergeFriends: false);
      expect((await byKey('groceries'))!.name, 'Shopping at Naivas');
      final own = await (db.select(
        db.categories,
      )..where((c) => c.id.equals(mine))).getSingle();
      expect(own.parentId, isNull);
      expect(own.name, 'Chicken feed');
    },
  );

  test(
    'Friends and social merges into Entertainment only on confirm',
    () async {
      final friends = (await byKey('friends_social'))!;
      final tx = await spend(friends.id, 30000);
      final total = await monthSpending();
      await repo.apply(mergeFriends: true);
      final entertainment = (await byKey('entertainment'))!;
      final row = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(tx))).getSingle();
      expect(row.categoryOverrideId, entertainment.id);
      expect((await byKey('friends_social'))!.archivedAt, isNotNull);
      expect(await db.select(db.categoryMerges).get(), hasLength(1));
      expect(await monthSpending(), total);
    },
  );

  test('running twice changes nothing more', () async {
    await repo.apply(mergeFriends: false);
    final once = await db.select(db.categories).get();
    await repo.apply(mergeFriends: false);
    final twice = await db.select(db.categories).get();
    expect(twice.length, once.length);
  });

  test(
    'a new space starts on the template without Friends and social',
    () async {
      await db.chooseCategoryTemplate(custom: false);
      await repo.applyToNewSpace();
      expect(await byKey('friends_social'), isNull);
      expect((await byKey('food'))!.isDailySpending, isTrue);
      expect((await byKey('fees_charges'))!.name, 'Bank and wallet charges');
      expect((await byKey('fees_charges'))!.isSystem, isTrue);
      expect((await byKey('investments'))!.isSystem, isTrue);
      final tops = [
        for (final c in await db.select(db.categories).get())
          if (c.parentId == null &&
              c.type == CategoryType.expense &&
              !c.isSystem)
            c.name,
      ];
      expect(tops, contains('Begging'));
      expect(await repo.offered(), isFalse);
    },
  );

  test('a custom start is never given the template', () async {
    await db.chooseCategoryTemplate(custom: true);
    await repo.applyToNewSpace();
    expect(await byKey('food'), isNull);
    expect(await repo.offered(), isFalse);
  });

  group('a business', () {
    setUp(() async {
      await db.becomeSpace(SpaceKind.business);
      await db.chooseCategoryTemplate(custom: false);
    });

    Future<List<String>> names() async => [
      for (final c in await db.select(db.categories).get()) c.name,
    ];

    test('that sells services gets the consulting list once', () async {
      final before = await db.select(db.categories).get();
      expect(await repo.applyBusinessTemplate(BusinessSells.services), 8);
      final after = await db.select(db.categories).get();
      expect(after.length, before.length + 8);
      expect((await byKey('professional_fees'))!.type, CategoryType.income);
      expect((await byKey('subcontractors'))!.isSystem, isFalse);
      expect(await byKey('packaging'), isNull);
      // Every category it had is unchanged.
      for (final c in before) {
        expect(after.singleWhere((a) => a.id == c.id), c);
      }

      expect(await repo.applyBusinessTemplate(BusinessSells.services), 0);
      expect(await db.select(db.categories).get(), hasLength(after.length));
    });

    test('that sells products gets the retail list', () async {
      expect(await repo.applyBusinessTemplate(BusinessSells.products), 2);
      expect((await byKey('packaging'))!.name, 'Packaging');
      expect((await byKey('delivery'))!.name, 'Transport and delivery');
      expect(await byKey('professional_fees'), isNull);
    });

    test('moving from services to both adds only the retail list', () async {
      await repo.applyBusinessTemplate(BusinessSells.services);
      expect(await repo.applyBusinessTemplate(BusinessSells.both), 2);
      expect(await repo.applyBusinessTemplate(BusinessSells.products), 0);
      expect(await repo.applyBusinessTemplate(BusinessSells.services), 0);
    });

    test('a category it has by name is kept, not duplicated', () async {
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              key: const Value('marketing'),
              name: 'Adverts',
              type: CategoryType.expense,
            ),
          );
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              key: const Value('my_travel'),
              name: 'travel',
              type: CategoryType.expense,
            ),
          );
      expect(await repo.applyBusinessTemplate(BusinessSells.services), 6);
      expect((await byKey('marketing'))!.name, 'Adverts');
      expect(await byKey('travel'), isNull);
      expect((await names()).where((n) => n.toLowerCase() == 'travel'), [
        'travel',
      ]);
    });

    test('with categories of its own, nothing is added by itself', () async {
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Mitumba bales',
              type: CategoryType.expense,
            ),
          );
      expect(await repo.applyBusinessTemplate(BusinessSells.products), 0);
      expect(await byKey('packaging'), isNull);
      // The person can still import it; theirs is kept.
      expect(await repo.businessMissing(BusinessSells.products), hasLength(2));
      expect(
        await repo.importBusiness(BusinessSells.products, keys: {'packaging'}),
        1,
      );
      expect(await byKey('delivery'), isNull);
      expect(await names(), contains('Mitumba bales'));
      expect(await repo.businessMissing(BusinessSells.products), hasLength(1));
    });

    test('a custom start is never given the list by itself', () async {
      await db.chooseCategoryTemplate(custom: true);
      final before = await db.select(db.categories).get();
      expect(await repo.applyBusinessTemplate(BusinessSells.services), 0);
      expect(await db.select(db.categories).get(), before);
      // Importing it on request keeps the start recorded as custom.
      expect(await repo.importBusiness(BusinessSells.services), 8);
      final record = await (db.select(
        db.appSettings,
      )..where((s) => s.key.equals(categoriesTemplateKey))).getSingle();
      expect(record.value, contains('"template":"custom"'));
    });
  });

  test('outside a business the list is never added', () async {
    expect(await repo.applyBusinessTemplate(BusinessSells.services), 0);
    expect(await repo.businessMissing(BusinessSells.services), isEmpty);
    expect(await byKey('professional_fees'), isNull);
  });
}
