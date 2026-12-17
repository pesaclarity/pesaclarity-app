import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time/clock.dart';
import '../../domain/categories/category_templates.dart';
import '../../domain/categories/default_categories.dart';
import '../../domain/categories/system_categories.dart';
import '../../domain/spaces/business_setup.dart';
import '../../domain/spaces/space.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'category_controls_repository.dart';

/// The default category template for new spaces and the opt-in
/// restructure for existing ones (06, 07; approved 2026-12-16). Nothing is
/// deleted from a space with records, ids are kept, and Friends and social
/// joins Entertainment only when the person confirms.
class CategoryTemplateRepository {
  CategoryTemplateRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// The template version a restructured or new space is on.
  static const version = 2;

  Future<List<PlanCategory>> _categories() async => [
    for (final c in await _db.select(_db.categories).get())
      (
        id: c.id,
        key: c.key,
        name: c.name,
        type: c.type,
        parentId: c.parentId,
        archived: c.archivedAt != null,
      ),
  ];

  Future<Map<String, Object?>?> _recorded() async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((s) => s.key.equals(categoriesTemplateKey))).getSingleOrNull();
    if (row == null) return null;
    try {
      final json = jsonDecode(row.value);
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }

  Future<List<TemplateCategory>?> _template() async =>
      templateFor(await _db.spaceKind());

  /// Whether this space can move to the template: a Personal-style space
  /// that started from the defaults, is not on it yet, and has changes.
  Future<bool> offered() async {
    final recorded = await _recorded();
    if (recorded?['template'] == 'custom') return false;
    if (recorded?['version'] == version) return false;
    final template = await _template();
    if (template == null) return false;
    return planRestructure(await _categories(), template).isNotEmpty;
  }

  /// The changes with what each touches.
  Future<List<RestructureLine>> preview() async {
    final template = await _template();
    if (template == null) return const [];
    final all = await _categories();
    final byKey = {
      for (final c in all)
        if (c.key != null) c.key!: c,
    };
    Future<int> count(String sql, int id) async =>
        (await _db.customSelect(sql, variables: [Variable(id)]).getSingle())
            .read<int>('n');
    final lines = <RestructureLine>[];
    for (final change in planRestructure(all, template)) {
      final id = change.categoryId;
      if (id == null) {
        lines.add(RestructureLine(change));
        continue;
      }
      final budgets = await count(
        'SELECT COUNT(*) AS n FROM budget_items WHERE category_id = ?',
        id,
      );
      final parent = byKey[change.parentKey];
      lines.add(
        RestructureLine(
          change,
          transactions: await count(
            'SELECT COUNT(*) AS n FROM transactions WHERE '
            'COALESCE(category_override_id, auto_category_id) = ?',
            id,
          ),
          budgets: budgets,
          parentBudgeted:
              change.action == RestructureAction.moveUnder &&
              parent != null &&
              await count(
                    'SELECT COUNT(*) AS n FROM budget_items '
                    'WHERE category_id = ?',
                    parent.id,
                  ) >
                  0,
        ),
      );
    }
    return lines;
  }

  /// Applies the template. [mergeFriends] folds Friends and social into
  /// Entertainment (recorded, so it can be undone); otherwise it stays. With
  /// [fresh] (a new space, no records) an unused Friends and social is
  /// simply left out instead.
  Future<void> apply({required bool mergeFriends, bool fresh = false}) =>
      _db.transaction(() async {
        final template = await _template();
        if (template == null) return;
        final at = _clock();
        final byTemplate = {for (final t in template) t.key: t};
        Future<int?> idOf(String key) async => (await (_db.select(
          _db.categories,
        )..where((c) => c.key.equals(key))).getSingleOrNull())?.id;
        for (final change in planRestructure(await _categories(), template)) {
          switch (change.action) {
            case RestructureAction.add:
              final t = byTemplate[change.key]!;
              final parentId = t.parent == null ? null : await idOf(t.parent!);
              await _db
                  .into(_db.categories)
                  .insert(
                    CategoriesCompanion.insert(
                      key: Value(t.key),
                      name: t.name,
                      type: t.type,
                      isDailySpending: Value(t.isDailySpending),
                      parentId: Value(parentId),
                      isSystem: Value(isSystemCategory(t.key, t.type)),
                    ),
                  );
            case RestructureAction.rename:
              await (_db.update(_db.categories)
                    ..where((c) => c.id.equals(change.categoryId!)))
                  .write(CategoriesCompanion(name: Value(change.toName)));
            case RestructureAction.moveUnder:
              final parentId = await idOf(change.parentKey!);
              if (parentId == null) break;
              await (_db.update(_db.categories)
                    ..where((c) => c.id.equals(change.categoryId!)))
                  .write(CategoriesCompanion(parentId: Value(parentId)));
              // The parent is the one read for day-to-day spending.
              final t = byTemplate[change.parentKey!];
              if (t != null && t.isDailySpending) {
                await (_db.update(
                  _db.categories,
                )..where((c) => c.id.equals(parentId))).write(
                  const CategoriesCompanion(isDailySpending: Value(true)),
                );
              }
            case RestructureAction.merge:
              if (!mergeFriends) break;
              final into = await idOf(categoryLabelAliases[change.key]!);
              if (into == null) break;
              if (fresh && await _unused(change.categoryId!)) {
                await (_db.delete(
                  _db.categories,
                )..where((c) => c.id.equals(change.categoryId!))).go();
              } else {
                await CategoryControlsRepository(_db)
                    .merge(change.categoryId!, into, at: at);
              }
          }
        }
        await _db
            .into(_db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(
                key: categoriesTemplateKey,
                value: jsonEncode({'template': 'default', 'version': version}),
              ),
            );
      });

  /// Applies the template to a new space once, before it has records.
  Future<void> applyToNewSpace() async {
    final recorded = await _recorded();
    if (recorded?['template'] == 'custom' || recorded?['version'] == version) {
      return;
    }
    if (await _template() == null) return;
    await apply(mergeFriends: true, fresh: true);
  }

  /// The business list for [sells] that this space lacks, by key or name
  /// (mockup 06 C, Import defaults). Empty outside a business.
  Future<List<TemplateCategory>> businessMissing(BusinessSells sells) async {
    if (await _db.spaceKind() != SpaceKind.business) return const [];
    return missingAdditions([
      for (final c in await _categories()) (key: c.key, name: c.name),
    ], businessAdditionsFor(sells));
  }

  /// Adds those of [keys] from the business list for [sells] that the space
  /// still lacks; categories it has are kept as they are. Returns how many
  /// were added.
  Future<int> importBusiness(BusinessSells sells, {Set<String>? keys}) =>
      _db.transaction(() async {
        final added = <TemplateCategory>[
          for (final t in await businessMissing(sells))
            if (keys == null || keys.contains(t.key)) t,
        ];
        for (final t in added) {
          await _db
              .into(_db.categories)
              .insert(
                CategoriesCompanion.insert(
                  key: Value(t.key),
                  name: t.name,
                  type: t.type,
                  isDailySpending: Value(t.isDailySpending),
                  isSystem: Value(isSystemCategory(t.key, t.type)),
                ),
              );
        }
        await _recordBusiness(sells);
        return added.length;
      });

  /// Gives a business its list once it says what it sells: only when it
  /// started from Default categories, has no categories of the person's
  /// own making, and was not given this list before (06 §3, §4; 16 §2).
  /// Otherwise nothing happens; the person can import the list. Returns how
  /// many were added.
  Future<int> applyBusinessTemplate(BusinessSells sells) =>
      _db.transaction(() async {
        if (await _db.spaceKind() != SpaceKind.business) return 0;
        final recorded = await _recorded();
        if (recorded?['template'] == 'custom') return 0;
        final given = recorded?['business'];
        if (given is List && given.contains(sells.name)) return 0;
        final own = await (_db.select(
          _db.categories,
        )..where((c) => c.key.isNull() & c.isSystem.equals(false))).get();
        if (own.isNotEmpty) return 0;
        return importBusiness(sells);
      });

  /// Notes in [categoriesTemplateKey] that [sells]'s list was given, keeping
  /// what is recorded there.
  Future<void> _recordBusiness(BusinessSells sells) async {
    final recorded = {...?await _recorded()};
    final given = recorded['business'];
    recorded['business'] = {
      if (given is List) ...given.whereType<String>(),
      sells.name,
      if (sells == BusinessSells.both) ...[
        BusinessSells.products.name,
        BusinessSells.services.name,
      ],
    }.toList();
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: categoriesTemplateKey,
            value: jsonEncode(recorded),
          ),
        );
  }

  Future<bool> _unused(int id) async =>
      (await _db
              .customSelect(
                'SELECT '
                '(SELECT COUNT(*) FROM transactions WHERE '
                'category_override_id = ?1 OR auto_category_id = ?1) + '
                '(SELECT COUNT(*) FROM payees WHERE default_category_id = ?1) + '
                '(SELECT COUNT(*) FROM budget_items WHERE category_id = ?1) + '
                '(SELECT COUNT(*) FROM recurring WHERE category_id = ?1) + '
                '(SELECT COUNT(*) FROM transaction_parts '
                'WHERE category_id = ?1) + '
                '(SELECT COUNT(*) FROM category_corrections '
                'WHERE category_id = ?1) + '
                '(SELECT COUNT(*) FROM categories WHERE parent_id = ?1) AS n',
                variables: [Variable(id)],
              )
              .getSingle())
          .read<int>('n') ==
      0;
}

final categoryTemplateRepositoryProvider = Provider<CategoryTemplateRepository>(
  (ref) => CategoryTemplateRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);
