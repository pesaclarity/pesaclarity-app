import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/categories/category_changes.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

export '../../domain/categories/category_changes.dart'
    show CategoryChangeRefused, MergePreview;

/// Archive, order, move and merge categories (versions 91 and 92: SC-1,
/// SC-2, SC-3, SC-5). System categories are protected: they cannot be
/// archived, moved under another or merged away. Records keep their history:
/// nothing here posts to the journal, and month-end snapshots are left as
/// they were frozen.
class CategoryControlsRepository {
  CategoryControlsRepository(this._db);

  final AppDatabase _db;

  /// Columns that name a category and move with a merge, as
  /// `table.column`.
  static const _moving = [
    ('transactions', 'category_override_id'),
    ('transactions', 'auto_category_id'),
    ('payees', 'default_category_id'),
    ('budget_items', 'category_id'),
    ('recurring', 'category_id'),
    // A budget's parts follow their subcategory.
    ('budget_parts', 'category_id'),
    ('budget_rollovers', 'category_id'),
    // Money moved between budgets follows them, so a merged-away budget
    // leaves no plan line behind (P5).
    ('budget_moves', 'from_category_id'),
    ('budget_moves', 'to_category_id'),
    ('transaction_parts', 'category_id'),
    ('bill_parts', 'category_id'),
    ('quick_records', 'category_id'),
    // The person's choices per payee, so suggestions follow (keyed by text:
    // moved by rowid).
    ('category_corrections', 'category_id'),
    // Its subcategories follow it.
    ('categories', 'parent_id'),
  ];

  /// [table] as drift knows it, so a raw write to it tells the money views
  /// and the journal (DB-14).
  Set<TableInfo<Table, Object?>> _tablesNamed(String table) => {
    for (final t in _db.allTables)
      if (t.actualTableName == table) t,
  };

  /// The row id column of [table].
  static String _idOf(String table) =>
      table == 'category_corrections' ? 'rowid' : 'id';

  Future<Category> _get(int id) async {
    final c = await (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    if (c == null) throw const CategoryChangeRefused('No such category');
    return c;
  }

  /// Archives [id]: kept with its records, not offered for new ones.
  Future<void> archive(int id, {required DateTime at}) async {
    final c = await _get(id);
    if (c.isSystem) {
      throw const CategoryChangeRefused('A system category stays in use');
    }
    await (_db.update(_db.categories)..where((x) => x.id.equals(id))).write(
      CategoriesCompanion(archivedAt: Value(at)),
    );
  }

  Future<void> restore(int id) =>
      (_db.update(_db.categories)..where((x) => x.id.equals(id))).write(
        const CategoriesCompanion(archivedAt: Value(null)),
      );

  /// Puts [ids] in this order among their siblings.
  Future<void> reorder(List<int> ids) => _db.transaction(() async {
    for (var i = 0; i < ids.length; i++) {
      await (_db.update(_db.categories)..where((x) => x.id.equals(ids[i])))
          .write(CategoriesCompanion(position: Value(i)));
    }
  });

  /// Makes [id] a subcategory of [parentId], or top level with null. One
  /// level only; a subcategory takes its parent's type.
  Future<void> move(int id, int? parentId) => _db.transaction(() async {
    final c = await _get(id);
    if (parentId == null) {
      await _setParent(id, null);
      return;
    }
    if (c.isSystem) {
      throw const CategoryChangeRefused('A system category stays top level');
    }
    final parent = await _get(parentId);
    if (parent.id == id || parent.parentId != null) {
      throw const CategoryChangeRefused('One level of subcategories only');
    }
    if (parent.type != c.type) {
      throw const CategoryChangeRefused('A subcategory takes its parent type');
    }
    final children = await (_db.select(
      _db.categories,
    )..where((x) => x.parentId.equals(id))).get();
    if (children.isNotEmpty) {
      throw const CategoryChangeRefused('It has subcategories of its own');
    }
    await _setParent(id, parentId);
  });

  Future<void> _setParent(int id, int? parentId) =>
      (_db.update(_db.categories)..where((x) => x.id.equals(id))).write(
        CategoriesCompanion(parentId: Value(parentId)),
      );

  /// What merging [id] away would move: its transactions (chosen or
  /// suggested), payee defaults and budget lines (with their total).
  Future<MergePreview> mergePreview(int id) async {
    Future<int> count(String sql) async =>
        (await _db.customSelect(sql, variables: [Variable(id)]).getSingle())
            .read<int>('n');
    final budget = await _db
        .customSelect(
          'SELECT COUNT(*) AS n, COALESCE(SUM(amount_minor), 0) AS total '
          'FROM budget_items WHERE category_id = ?',
          variables: [Variable(id)],
        )
        .getSingle();
    return MergePreview(
      transactions: await count(
        'SELECT COUNT(*) AS n FROM transactions WHERE '
        'category_override_id = ?1 OR '
        '(category_override_id IS NULL AND auto_category_id = ?1)',
      ),
      payees: await count(
        'SELECT COUNT(*) AS n FROM payees WHERE default_category_id = ?',
      ),
      budgetLines: budget.read<int>('n'),
      budgetedMinor: budget.read<int>('total'),
    );
  }

  /// What [id] is budgeted in [monthKey] (`YearMonth.key`), or 0.
  Future<int> budgetedMinor(int id, int monthKey) async =>
      (await _db
              .customSelect(
                'SELECT COALESCE(SUM(amount_minor), 0) AS total FROM budget_items '
                'WHERE category_id = ? AND month = ?',
                variables: [Variable(id), Variable(monthKey)],
              )
              .getSingle())
          .read<int>('total');

  /// Merges [fromId] into [intoId]: every record naming [fromId] moves to
  /// [intoId] and [fromId] is archived. Kept for [undoMerge]. Returns the
  /// merge id.
  Future<int> merge(int fromId, int intoId, {required DateTime at}) =>
      _db.transaction(() async {
        final from = await _get(fromId);
        final into = await _get(intoId);
        if (fromId == intoId) {
          throw const CategoryChangeRefused('Choose another category');
        }
        if (from.isSystem) {
          throw const CategoryChangeRefused('A system category stays');
        }
        if (from.type != into.type) {
          throw const CategoryChangeRefused('Both must be the same type');
        }
        if (into.parentId == fromId) {
          throw const CategoryChangeRefused('One of its own subcategories');
        }
        if (into.parentId != null &&
            (await (_db.select(
              _db.categories,
            )..where((x) => x.parentId.equals(fromId))).get()).isNotEmpty) {
          throw const CategoryChangeRefused(
            'Its subcategories need a top-level category',
          );
        }
        final mergeId = await _db
            .into(_db.categoryMerges)
            .insert(
              CategoryMergesCompanion.insert(
                fromId: fromId,
                intoId: intoId,
                fromName: from.name,
                mergedAt: at,
              ),
            );
        // A day-to-day budget archived from a month (budget_archives) keeps
        // its retired lines and its archive (DB-23): moving the lines would
        // bring them back to life in the target's budget, and moving the
        // archive would retire the target's own budget with them. Lines
        // from before the archive's month move as everything else does.
        final retiredFrom = await _db
            .customSelect(
              'SELECT MIN(from_month) AS m FROM budget_archives '
              'WHERE category_id = ? AND restored_at IS NULL',
              variables: [Variable(fromId)],
            )
            .map((r) => r.read<int?>('m'))
            .getSingle();
        String retiredKept(String table) => switch ((table, retiredFrom)) {
          (_, null) => '',
          ('budget_items', final m?) => ' AND month < $m',
          ('recurring', _) => ' AND 0',
          _ => '',
        };
        for (final (table, column) in _moving) {
          final keep = retiredKept(table);
          final rows = await _db
              .customSelect(
                'SELECT ${_idOf(table)} AS id FROM $table WHERE $column = ?'
                '$keep',
                variables: [Variable(fromId)],
              )
              .get();
          for (final r in rows) {
            await _db
                .into(_db.categoryMergeMoves)
                .insert(
                  CategoryMergeMovesCompanion.insert(
                    mergeId: mergeId,
                    tableName_: '$table.$column',
                    rowId: r.read<int>('id'),
                  ),
                );
          }
          await _db.customUpdate(
            'UPDATE $table SET $column = ? WHERE $column = ?$keep',
            variables: [Variable(intoId), Variable(fromId)],
            updates: _tablesNamed(table),
          );
        }
        await (_db.update(_db.categories)..where((x) => x.id.equals(fromId)))
            .write(CategoriesCompanion(archivedAt: Value(at)));
        return mergeId;
      });

  /// Undoes [mergeId]: exactly the records it moved go back, and the merged
  /// category is restored. Records changed since keep their new category.
  Future<void> undoMerge(int mergeId, {required DateTime at}) =>
      _db.transaction(() async {
        final m = await (_db.select(
          _db.categoryMerges,
        )..where((x) => x.id.equals(mergeId))).getSingleOrNull();
        if (m == null || m.undoneAt != null) return;
        final moves = await (_db.select(
          _db.categoryMergeMoves,
        )..where((x) => x.mergeId.equals(mergeId))).get();
        for (final move in moves) {
          final [table, column] = move.tableName_.split('.');
          if (!_moving.contains((table, column))) continue;
          await _db.customUpdate(
            'UPDATE $table SET $column = ? '
            'WHERE ${_idOf(table)} = ? AND $column = ?',
            variables: [
              Variable(m.fromId),
              Variable(move.rowId),
              Variable(m.intoId),
            ],
            updates: _tablesNamed(table),
          );
        }
        await (_db.update(_db.categories)..where((x) => x.id.equals(m.fromId)))
            .write(const CategoriesCompanion(archivedAt: Value(null)));
        await (_db.update(_db.categoryMerges)
              ..where((x) => x.id.equals(mergeId)))
            .write(CategoryMergesCompanion(undoneAt: Value(at)));
      });
}

final categoryControlsRepositoryProvider = Provider<CategoryControlsRepository>(
  (ref) => CategoryControlsRepository(ref.watch(appDatabaseProvider)),
);
