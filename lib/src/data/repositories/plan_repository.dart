import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time/clock.dart';
import '../../domain/plan/month_plan.dart';
import '../../domain/plan/month_snapshot.dart';
import '../../domain/plan/plan_inputs.dart' as plan;
import '../../domain/plan/surplus_split.dart';
import '../../domain/time/calendar.dart';
import '../../domain/time/calendar_colour.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'debt_cascade.dart';
import 'split_repository.dart';

/// The monthly plan: recurring bills and budgets, one-offs and arrears, and
/// frozen month-end snapshots.
abstract interface class PlanRepository {
  Future<MonthPlan> monthPlan(YearMonth month);

  /// This month's budget for day-to-day categories, the pot behind
  /// safe-to-spend.
  Future<int> dayToDayBudgetMinor(YearMonth month);

  /// The latest month with a snapshot, or null when none is frozen.
  Future<YearMonth?> lastFrozenMonth();

  /// Stores [snapshot] and adds its arrears to the next month's plan.
  ///
  /// Returns false, changing nothing, when the month is already frozen, so
  /// arrears are never carried twice.
  Future<bool> saveSnapshot(MonthSnapshot snapshot);

  /// [month]'s frozen results, or null while it is open.
  Future<MonthSnapshot?> snapshot(YearMonth month);

  /// The months whose arrears are still in the next month's plan, oldest
  /// first.
  Future<List<YearMonth>> monthsWithCarriedArrears();

  /// The arrears closed months handed on, each with what it was when
  /// frozen and what Plan last left it at (see `settleCarriedArrears`).
  Future<List<CarriedArrear>> carriedArrears();

  Future<void> saveCarriedArrears(List<CarriedArrear> arrears);

  /// The earliest month any bill, budget or one-off belongs to, where month
  /// closing starts. Null for an empty plan.
  Future<YearMonth?> firstPlanMonth();

  Future<plan.RecurringBill?> recurringBill(int id);

  /// Adds a recurring bill, or updates the one with [id]. Returns its id.
  Future<int> saveRecurring({
    int? id,
    required String name,
    required int? categoryId,
    required int amountMinor,
    required RecurrenceFrequency frequency,
    required CalendarDate startDate,
    CalendarDate? endDate,
  });

  /// Removes a recurring bill from [from] onwards. Earlier months keep it;
  /// a bill that starts in or after [from] is deleted outright.
  Future<void> stopRecurring(int id, {required YearMonth from});

  /// Adds a one-off or arrear, or updates the one with the item's id.
  /// Returns its id.
  Future<int> saveBudgetItem(plan.BudgetItem item);

  Future<void> deleteBudgetItem(int id);

  /// Moves [amountMinor] from one day-to-day budget to another for [month]
  /// only (version 93). Returns its id; throws [ArgumentError] unless both
  /// are day-to-day budgets and the amount is above zero.
  Future<int> moveBetweenBudgets({
    required YearMonth month,
    required int fromCategoryId,
    required int toCategoryId,
    required int amountMinor,
  });

  /// Undoes a move. Its row is kept, stamped as undone.
  Future<void> undoMove(int id);

  /// Sets a part of a day-to-day budget (version 94): [amountMinor] a month
  /// for subcategory [categoryId] from [month] on. Changing part [id] from
  /// a later month than it began ends it and starts another, so earlier
  /// months keep theirs. Returns the part's id; throws [ArgumentError]
  /// unless [categoryId] is a subcategory of a day-to-day budget and the
  /// amount is above zero.
  Future<int> savePart({
    int? id,
    required int categoryId,
    required int amountMinor,
    required YearMonth month,
  });

  /// Ends part [id] before [from]; earlier months keep it.
  Future<void> removePart(int id, {required YearMonth from});

  /// Archives day-to-day budget [categoryId] from [month] on (version 94):
  /// it plans nothing from then, and its lines are kept. Returns the
  /// archive's id; throws [ArgumentError] for anything but a day-to-day
  /// budget.
  Future<int> archiveBudget({
    required int categoryId,
    required YearMonth month,
  });

  /// Restores archive [id]; its row is kept, stamped as restored.
  Future<void> restoreBudget(int id);

  /// Restores every archive of [categoryId], as when the person plans
  /// something in it again.
  Future<void> restoreBudgetsOf(int categoryId);

  /// Turns rollover on or off for day-to-day budget [categoryId] from
  /// [month] on (version 95); earlier months keep theirs. Rollover is only
  /// shown and adds to no plan. Throws [ArgumentError] for anything but a
  /// day-to-day budget.
  Future<void> setRollover({
    required int categoryId,
    required YearMonth month,
    required bool on,
  });

  /// The share of a surplus that goes to debt, in basis points.
  /// Revisions of [month]'s plan, oldest first (original vs revised).
  Future<List<BudgetRevision>> revisions(YearMonth month);

  /// Budgets left over in [month] ("Leave it"), by category id: their
  /// overspend stays on record and the plan stops offering to cover it.
  Future<Set<int>> leftOver(YearMonth month);

  /// Marks [categoryId] left over in [month], or not.
  Future<void> setLeftOver(YearMonth month, int categoryId, {required bool on});

  Future<int> surplusDebtShareBasisPoints();

  Future<void> setSurplusDebtShareBasisPoints(int basisPoints);

  /// The colour recurring bill [id] shows in on the bills calendar, as a
  /// palette key (see `checkCalendarColour`), or null for the default.
  /// Throws an [ArgumentError] for anything but a palette key, and a
  /// [StateError] for a bill that is not there.
  Future<void> setRecurringColour(int id, String? colour);

  /// The debts a recurring bill still running on [today] repays, so their
  /// instalments are not set aside a second time (audit SB-8).
  Future<Set<int>> debtsWithBills(CalendarDate today);
}

class DriftPlanRepository implements PlanRepository {
  DriftPlanRepository(this._db, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final AppDatabase _db;

  /// When a revision is made.
  final DateTime Function() _now;

  @override
  Future<MonthPlan> monthPlan(YearMonth month) async {
    // Moves are read alongside the categories, so a plan takes no longer
    // to read than before they existed.
    final (categories, moves, budgetParts, archives, rollovers) = await (
      _db.select(_db.categories).get(),
      _moves(month),
      _partsIn(month),
      _archivesBy(month),
      _rolloversIn(month),
    ).wait;
    final parentOf = {for (final c in categories) c.id: c.parentId};
    final recurring =
        await (_db.select(_db.recurring)..where(
              (r) =>
                  r.startDate.isSmallerThanValue(month.endInstant) &
                  (r.endDate.isNull() |
                      r.endDate.isBiggerOrEqualValue(month.startInstant)),
            ))
            .get();
    final items = await (_db.select(
      _db.budgetItems,
    )..where((b) => b.month.equals(month.key))).get();
    final parts = await SplitRepository(_db)
        .billParts([for (final r in recurring) r.id], month: month);

    return MonthPlan.build(
      month: month,
      categories: [
        for (final c in categories)
          plan.PlanCategory(
            id: c.id,
            type: c.type,
            isDailySpending: c.isDailySpending,
            key: c.key,
          ),
      ],
      recurring: [
        for (final r in recurring)
          plan.RecurringBill(
            id: r.id,
            name: r.name,
            categoryId: r.categoryId,
            amountMinor: r.amountMinor,
            frequency: r.frequency,
            startDate: CalendarDate.local(r.startDate),
            endDate: r.endDate == null ? null : CalendarDate.local(r.endDate!),
            parts: parts[r.id] ?? const [],
            colour: r.colour,
          ),
      ],
      items: [for (final b in items) _budgetItem(b)],
      moves: moves,
      parts: [
        for (final p in budgetParts)
          if (parentOf[p.categoryId] case final parent?)
            plan.BudgetPart(
              id: p.id,
              categoryId: p.categoryId,
              parentId: parent,
              amountMinor: p.amountMinor,
              fromMonth: YearMonth.fromKey(p.fromMonth),
              toMonth: p.toMonth == null ? null : YearMonth.fromKey(p.toMonth!),
            ),
      ],
      archives: archives,
      rollovers: [for (final r in rollovers) r.categoryId],
    );
  }

  /// Rollovers that count in [month].
  Future<List<BudgetRollover>> _rolloversIn(YearMonth month) =>
      (_db.select(_db.budgetRollovers)..where(
            (r) =>
                r.fromMonth.isSmallerOrEqualValue(month.key) &
                (r.toMonth.isNull() |
                    r.toMonth.isBiggerOrEqualValue(month.key)),
          ))
          .get();

  @override
  Future<void> setRollover({
    required int categoryId,
    required YearMonth month,
    required bool on,
  }) => _db.transaction(() async {
    if (!await _isDayToDay(categoryId)) {
      throw ArgumentError('Only a day-to-day budget rolls over');
    }
    final current = [
      for (final r in await _rolloversIn(month))
        if (r.categoryId == categoryId) r,
    ];
    if (on) {
      if (current.isNotEmpty) return;
      await _db
          .into(_db.budgetRollovers)
          .insert(
            BudgetRolloversCompanion.insert(
              categoryId: categoryId,
              fromMonth: month.key,
            ),
          );
      return;
    }
    for (final r in current) {
      // A rollover that began this month or later never counted before it.
      if (r.fromMonth >= month.key) {
        await (_db.delete(
          _db.budgetRollovers,
        )..where((x) => x.id.equals(r.id))).go();
      } else {
        await (_db.update(
          _db.budgetRollovers,
        )..where((x) => x.id.equals(r.id))).write(
          BudgetRolloversCompanion(toMonth: Value(month.previous.key)),
        );
      }
    }
  });

  /// Parts that count in [month].
  Future<List<BudgetPart>> _partsIn(YearMonth month) =>
      (_db.select(_db.budgetParts)..where(
            (p) =>
                p.fromMonth.isSmallerOrEqualValue(month.key) &
                (p.toMonth.isNull() |
                    p.toMonth.isBiggerOrEqualValue(month.key)),
          ))
          .get();

  /// Archives in force by [month], not restored.
  Future<List<plan.BudgetArchive>> _archivesBy(YearMonth month) async {
    final rows =
        await (_db.select(_db.budgetArchives)..where(
              (a) =>
                  a.fromMonth.isSmallerOrEqualValue(month.key) &
                  a.restoredAt.isNull(),
            ))
            .get();
    return [
      for (final r in rows)
        plan.BudgetArchive(
          id: r.id,
          categoryId: r.categoryId,
          fromMonth: YearMonth.fromKey(r.fromMonth),
          archivedAt: r.archivedAt,
        ),
    ];
  }

  /// Whether [id] is a day-to-day expense category.
  Future<bool> _isDayToDay(int id) async =>
      await (_db.select(_db.categories)..where(
            (c) =>
                c.id.equals(id) &
                c.type.equalsValue(CategoryType.expense) &
                c.isDailySpending.equals(true),
          ))
          .getSingleOrNull() !=
      null;

  @override
  Future<int> savePart({
    int? id,
    required int categoryId,
    required int amountMinor,
    required YearMonth month,
  }) => _db.transaction(() async {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be above 0');
    }
    final sub = await (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
    final parent = sub?.parentId;
    if (parent == null || !await _isDayToDay(parent)) {
      throw ArgumentError('A part is a subcategory of a day-to-day budget');
    }
    if (id == null) {
      return _db
          .into(_db.budgetParts)
          .insert(
            BudgetPartsCompanion.insert(
              categoryId: categoryId,
              amountMinor: amountMinor,
              fromMonth: month.key,
            ),
          );
    }
    final row = await (_db.select(
      _db.budgetParts,
    )..where((p) => p.id.equals(id))).getSingle();
    final to = row.toMonth;
    if (to != null && to < month.key) {
      throw ArgumentError('That part ended before ${month.key}');
    }
    if (row.fromMonth >= month.key) {
      await (_db.update(_db.budgetParts)..where((p) => p.id.equals(id))).write(
        BudgetPartsCompanion(
          categoryId: Value(categoryId),
          amountMinor: Value(amountMinor),
        ),
      );
      return id;
    }
    // Earlier months keep what they had.
    await (_db.update(_db.budgetParts)..where((p) => p.id.equals(id))).write(
      BudgetPartsCompanion(toMonth: Value(month.previous.key)),
    );
    return _db
        .into(_db.budgetParts)
        .insert(
          BudgetPartsCompanion.insert(
            categoryId: categoryId,
            amountMinor: amountMinor,
            fromMonth: month.key,
            toMonth: Value(to),
          ),
        );
  });

  @override
  Future<void> removePart(int id, {required YearMonth from}) async {
    final row = await (_db.select(
      _db.budgetParts,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    // A part that began this month or later never counted before it.
    if (row.fromMonth >= from.key) {
      await (_db.delete(_db.budgetParts)..where((p) => p.id.equals(id))).go();
      return;
    }
    final to = row.toMonth;
    if (to != null && to < from.key) return;
    await (_db.update(_db.budgetParts)..where((p) => p.id.equals(id))).write(
      BudgetPartsCompanion(toMonth: Value(from.previous.key)),
    );
  }

  @override
  Future<int> archiveBudget({
    required int categoryId,
    required YearMonth month,
  }) async {
    if (!await _isDayToDay(categoryId)) {
      throw ArgumentError('Only a day-to-day budget is archived');
    }
    return _db
        .into(_db.budgetArchives)
        .insert(
          BudgetArchivesCompanion.insert(
            categoryId: categoryId,
            fromMonth: month.key,
            archivedAt: _now().toUtc(),
          ),
        );
  }

  @override
  Future<void> restoreBudget(int id) async {
    await (_db.update(_db.budgetArchives)
          ..where((a) => a.id.equals(id) & a.restoredAt.isNull()))
        .write(BudgetArchivesCompanion(restoredAt: Value(_now().toUtc())));
  }

  @override
  Future<void> restoreBudgetsOf(int categoryId) async {
    await (_db.update(_db.budgetArchives)..where(
          (a) => a.categoryId.equals(categoryId) & a.restoredAt.isNull(),
        ))
        .write(BudgetArchivesCompanion(restoredAt: Value(_now().toUtc())));
  }

  /// [month]'s moves that are not undone, oldest first.
  Future<List<plan.BudgetMove>> _moves(YearMonth month) async {
    final rows =
        await (_db.select(_db.budgetMoves)
              ..where((m) => m.month.equals(month.key) & m.undoneAt.isNull())
              ..orderBy([(m) => OrderingTerm.asc(m.id)]))
            .get();
    return [
      for (final r in rows)
        plan.BudgetMove(
          id: r.id,
          month: month,
          fromCategoryId: r.fromCategoryId,
          toCategoryId: r.toCategoryId,
          amountMinor: r.amountMinor,
          movedAt: r.movedAt,
        ),
    ];
  }

  @override
  Future<int> moveBetweenBudgets({
    required YearMonth month,
    required int fromCategoryId,
    required int toCategoryId,
    required int amountMinor,
  }) async {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be above 0');
    }
    if (fromCategoryId == toCategoryId) {
      throw ArgumentError('A move needs two different budgets');
    }
    final both =
        await (_db.select(_db.categories)..where(
              (c) =>
                  c.id.isIn([fromCategoryId, toCategoryId]) &
                  c.type.equalsValue(CategoryType.expense) &
                  c.isDailySpending.equals(true),
            ))
            .get();
    if (both.length != 2) {
      throw ArgumentError('Moves are between day-to-day budgets only');
    }
    return _db
        .into(_db.budgetMoves)
        .insert(
          BudgetMovesCompanion.insert(
            month: month.key,
            fromCategoryId: fromCategoryId,
            toCategoryId: toCategoryId,
            amountMinor: amountMinor,
            movedAt: _now().toUtc(),
          ),
        );
  }

  @override
  Future<void> undoMove(int id) async {
    await (_db.update(_db.budgetMoves)
          ..where((m) => m.id.equals(id) & m.undoneAt.isNull()))
        .write(BudgetMovesCompanion(undoneAt: Value(_now().toUtc())));
  }

  @override
  Future<int> dayToDayBudgetMinor(YearMonth month) async =>
      (await monthPlan(month)).dayToDayBudgetMinor;

  @override
  Future<YearMonth?> lastFrozenMonth() async {
    final latest = _db.budgetSnapshots.month.max();
    final row = await (_db.selectOnly(
      _db.budgetSnapshots,
    )..addColumns([latest])).getSingle();
    final key = row.read(latest);
    return key == null ? null : YearMonth.fromKey(key);
  }

  @override
  Future<bool> saveSnapshot(MonthSnapshot snapshot) =>
      _db.transaction(() async {
        final existing =
            await (_db.select(_db.budgetSnapshots)
                  ..where((s) => s.month.equals(snapshot.month.key))
                  ..limit(1))
                .getSingleOrNull();
        if (existing != null) return false;

        final revised = await _revisedBy(snapshot.month);
        for (final category in snapshot.categories) {
          final delta = revised[category.categoryId];
          await _db
              .into(_db.budgetSnapshots)
              .insert(
                BudgetSnapshotsCompanion.insert(
                  month: snapshot.month.key,
                  categoryId: Value(category.categoryId),
                  plannedMinor: category.plannedMinor,
                  // Original vs revised (SC-9): null when never revised.
                  originalPlannedMinor: Value(
                    delta == null ? null : category.plannedMinor - delta,
                  ),
                  actualMinor: category.actualMinor,
                  frozenAt: snapshot.frozenAt,
                ),
              );
        }
        for (final arrear in snapshot.carriedArrears) {
          await _db
              .into(_db.budgetItems)
              .insert(
                BudgetItemsCompanion.insert(
                  month: arrear.month.key,
                  name: arrear.name,
                  categoryId: Value(arrear.categoryId),
                  amountMinor: arrear.amountMinor,
                  kind: arrear.kind,
                ),
              );
        }
        return true;
      });

  /// How much revisions changed [month]'s plan, by category (SC-9): every
  /// revision of the month's own lines, and revisions of recurring lines
  /// made during the month. Categories with none are absent.
  Future<Map<int?, int>> _revisedBy(YearMonth month) async {
    final rows =
        await (_db.select(_db.budgetRevisions)..where(
              (r) =>
                  (r.itemKind.equals('item') & r.month.equals(month.key)) |
                  (r.itemKind.equals('recurring') &
                      r.revisedAt.isBiggerOrEqualValue(month.startInstant) &
                      r.revisedAt.isSmallerThanValue(month.endInstant)),
            ))
            .get();
    final out = <int?, int>{};
    for (final r in rows) {
      out[r.categoryId] =
          (out[r.categoryId] ?? 0) + r.amountMinor - r.previousMinor;
    }
    // A month's moves revise its budgets too.
    for (final m in await _moves(month)) {
      out[m.fromCategoryId] = (out[m.fromCategoryId] ?? 0) - m.amountMinor;
      out[m.toCategoryId] = (out[m.toCategoryId] ?? 0) + m.amountMinor;
    }
    return out;
  }

  /// Appends a revision when an existing line's amount changes (SC-9).
  Future<void> _revise({
    required String kind,
    required int id,
    required int? previous,
    required int amount,
    required int? categoryId,
    int? month,
  }) async {
    if (previous == null || previous == amount) return;
    await _db
        .into(_db.budgetRevisions)
        .insert(
          BudgetRevisionsCompanion.insert(
            itemKind: kind,
            itemId: id,
            month: Value(month),
            categoryId: Value(categoryId),
            previousMinor: previous,
            amountMinor: amount,
            revisedAt: _now().toUtc(),
          ),
        );
  }

  @override
  Future<List<BudgetRevision>> revisions(YearMonth month) =>
      (_db.select(_db.budgetRevisions)
            ..where(
              (r) =>
                  r.month.equals(month.key) |
                  (r.month.isNull() &
                      r.revisedAt.isBiggerOrEqualValue(month.startInstant) &
                      r.revisedAt.isSmallerThanValue(month.endInstant)),
            )
            ..orderBy([(r) => OrderingTerm.asc(r.id)]))
          .get();

  @override
  Future<MonthSnapshot?> snapshot(YearMonth month) async {
    final rows = await (_db.select(
      _db.budgetSnapshots,
    )..where((s) => s.month.equals(month.key))).get();
    if (rows.isEmpty) return null;
    final arrears =
        await (_db.select(_db.budgetItems)
              ..where(
                (b) =>
                    b.month.equals(month.next.key) &
                    b.kind.equalsValue(BudgetItemKind.carriedArrears),
              )
              ..orderBy([(b) => OrderingTerm.asc(b.id)]))
            .get();
    return MonthSnapshot(
      month: month,
      frozenAt: rows.first.frozenAt,
      categories: [
        for (final r in rows)
          CategorySnapshot(
            categoryId: r.categoryId,
            plannedMinor: r.plannedMinor,
            actualMinor: r.actualMinor,
          ),
      ],
      carriedArrears: [for (final b in arrears) _budgetItem(b)],
    );
  }

  @override
  Future<List<YearMonth>> monthsWithCarriedArrears() async {
    final month = _db.budgetItems.month;
    final rows =
        await (_db.selectOnly(_db.budgetItems, distinct: true)
              ..addColumns([month])
              ..where(
                _db.budgetItems.kind.equalsValue(BudgetItemKind.carriedArrears),
              )
              ..orderBy([OrderingTerm.asc(month)]))
            .get();
    return [
      for (final row in rows) YearMonth.fromKey(row.read(month)!).previous,
    ];
  }

  @override
  Future<YearMonth?> firstPlanMonth() async {
    final firstStart = _db.recurring.startDate.min();
    final startRow = await (_db.selectOnly(
      _db.recurring,
    )..addColumns([firstStart])).getSingle();
    final firstItem = _db.budgetItems.month.min();
    final itemRow = await (_db.selectOnly(
      _db.budgetItems,
    )..addColumns([firstItem])).getSingle();

    final start = startRow.read(firstStart);
    final itemKey = itemRow.read(firstItem);
    final months = [
      if (start != null) YearMonth.local(start),
      if (itemKey != null) YearMonth.fromKey(itemKey),
    ];
    if (months.isEmpty) return null;
    return months.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
  }

  @override
  Future<plan.RecurringBill?> recurringBill(int id) async {
    final row = await (_db.select(
      _db.recurring,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return plan.RecurringBill(
      id: row.id,
      name: row.name,
      categoryId: row.categoryId,
      amountMinor: row.amountMinor,
      frequency: row.frequency,
      startDate: CalendarDate.local(row.startDate),
      endDate: row.endDate == null ? null : CalendarDate.local(row.endDate!),
      colour: row.colour,
    );
  }

  @override
  Future<Set<int>> debtsWithBills(CalendarDate today) async {
    final rows =
        await (_db.select(_db.recurring)..where(
              (r) =>
                  r.debtId.isNotNull() &
                  (r.endDate.isNull() |
                      r.endDate.isBiggerOrEqualValue(today.startInstant)),
            ))
            .get();
    return {for (final r in rows) r.debtId!};
  }

  @override
  Future<int> saveRecurring({
    int? id,
    required String name,
    required int? categoryId,
    required int amountMinor,
    required RecurrenceFrequency frequency,
    required CalendarDate startDate,
    CalendarDate? endDate,
  }) async {
    final row = RecurringCompanion(
      debtId: Value(
        await debtRepaidBy(
          _db,
          name: name,
          categoryId: categoryId,
          amountMinor: amountMinor,
        ),
      ),
      name: Value(name),
      categoryId: Value(categoryId),
      amountMinor: Value(amountMinor),
      frequency: Value(frequency),
      startDate: Value(startDate.startInstant),
      endDate: Value(endDate?.startInstant),
    );
    if (id == null) return _db.into(_db.recurring).insert(row);
    return _db.transaction(() async {
      final before = await (_db.select(
        _db.recurring,
      )..where((r) => r.id.equals(id))).getSingleOrNull();
      await (_db.update(
        _db.recurring,
      )..where((r) => r.id.equals(id))).write(row);
      await _revise(
        kind: 'recurring',
        id: id,
        previous: before?.amountMinor,
        amount: amountMinor,
        categoryId: categoryId,
      );
      return id;
    });
  }

  @override
  Future<void> stopRecurring(int id, {required YearMonth from}) async {
    final bill = await recurringBill(id);
    if (bill == null) return;
    if (bill.startDate.yearMonth.compareTo(from) >= 0) {
      await (_db.delete(_db.recurring)..where((r) => r.id.equals(id))).go();
      return;
    }
    final lastDay = from.previous.lastDay;
    final end = bill.endDate;
    if (end != null && end.isBefore(lastDay)) return;
    await (_db.update(_db.recurring)..where((r) => r.id.equals(id))).write(
      RecurringCompanion(endDate: Value(lastDay.startInstant)),
    );
  }

  @override
  Future<int> saveBudgetItem(plan.BudgetItem item) async {
    final row = BudgetItemsCompanion(
      month: Value(item.month.key),
      name: Value(item.name),
      categoryId: Value(item.categoryId),
      amountMinor: Value(item.amountMinor),
      kind: Value(item.kind),
      isPaid: Value(item.isPaid),
    );
    // The day it was ticked paid, kept inside its month (D-15): stamped
    // when it is ticked, cleared when it is unticked, kept otherwise.
    final today = CalendarDate.local(_now());
    final paidOn =
        (today.isBefore(item.month.firstDay)
                ? item.month.firstDay
                : today.isAfter(item.month.lastDay)
                ? item.month.lastDay
                : today)
            .startInstant;
    final id = item.id;
    if (id == null) {
      return _db
          .into(_db.budgetItems)
          .insert(row.copyWith(paidOn: Value(item.isPaid ? paidOn : null)));
    }
    return _db.transaction(() async {
      final before = await (_db.select(
        _db.budgetItems,
      )..where((b) => b.id.equals(id))).getSingleOrNull();
      final ticked = item.isPaid && !(before?.isPaid ?? false);
      await (_db.update(_db.budgetItems)..where((b) => b.id.equals(id))).write(
        !item.isPaid
            ? row.copyWith(paidOn: const Value(null))
            : ticked
            ? row.copyWith(paidOn: Value(paidOn))
            : row,
      );
      await _revise(
        kind: 'item',
        id: id,
        previous: before?.amountMinor,
        amount: item.amountMinor,
        categoryId: item.categoryId,
        month: item.month.key,
      );
      return id;
    });
  }

  @override
  Future<void> deleteBudgetItem(int id) =>
      (_db.delete(_db.budgetItems)..where((b) => b.id.equals(id))).go();

  /// Where [carriedArrears] were kept as JSON before version 102; still
  /// written for one release, read no more (DB-43).
  static const carriedArrearsKey = 'plan.carried_arrears';

  /// From [CarriedArrears] (version 102, DB-43), in Plan's order.
  @override
  Future<List<CarriedArrear>> carriedArrears() async => [
    for (final r in await (_db.select(
      _db.carriedArrears,
    )..orderBy([(r) => OrderingTerm.asc(r.position)])).get())
      CarriedArrear(
        itemId: r.budgetItemId,
        month: YearMonth.fromKey(r.month),
        name: r.name,
        categoryId: r.categoryId,
        frozenMinor: r.frozenMinor,
        leftMinor: r.leftMinor,
      ),
  ];

  /// Plan's whole list of carried arrears, as it now stands: into
  /// [CarriedArrears] in its order, and into the [carriedArrearsKey]
  /// setting as before, for one release. The list is Plan's working state
  /// and is written whole, as the setting always was; the closed months'
  /// frozen figures are in `budget_snapshots` and never change here.
  @override
  Future<void> saveCarriedArrears(List<CarriedArrear> arrears) =>
      _db.transaction(() async {
        await _db
            .into(_db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(
                key: carriedArrearsKey,
                value: jsonEncode([for (final a in arrears) a.toJson()]),
              ),
            );
        await writeCarriedArrears(_db, arrears);
      });

  /// Where [leftOver] is kept: `yyyymm:categoryId` keys.
  static const leftOverKey = 'plan.left_over';

  Future<Set<String>> _leftOverKeys() async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(leftOverKey))).getSingleOrNull();
    if (row == null) return {};
    try {
      return {for (final k in jsonDecode(row.value) as List<Object?>) '$k'};
    } on Object {
      return {};
    }
  }

  @override
  Future<Set<int>> leftOver(YearMonth month) async => {
    for (final k in await _leftOverKeys())
      if (k.split(':') case [final m, final id] when m == '${month.key}')
        ?int.tryParse(id),
  };

  @override
  Future<void> setLeftOver(
    YearMonth month,
    int categoryId, {
    required bool on,
  }) => _db.transaction(() async {
    final keys = await _leftOverKeys();
    final key = '${month.key}:$categoryId';
    on ? keys.add(key) : keys.remove(key);
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: leftOverKey,
            value: jsonEncode(keys.toList()..sort()),
          ),
        );
  });

  static const surplusShareKey = 'plan.surplus_debt_share_bp';

  @override
  Future<int> surplusDebtShareBasisPoints() async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(surplusShareKey))).getSingleOrNull();
    final value = int.tryParse(row?.value ?? '');
    if (value == null || value < 0 || value > 10000) {
      return defaultDebtShareBasisPoints;
    }
    return value;
  }

  @override
  Future<void> setRecurringColour(int id, String? colour) async {
    checkCalendarColour(colour);
    final changed =
        await (_db.update(_db.recurring)..where((r) => r.id.equals(id))).write(
          RecurringCompanion(colour: Value(colour)),
        );
    if (changed == 0) throw StateError('No recurring bill $id');
  }

  @override
  Future<void> setSurplusDebtShareBasisPoints(int basisPoints) {
    if (basisPoints < 0 || basisPoints > 10000) {
      throw ArgumentError.value(basisPoints, 'basisPoints');
    }
    return _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: surplusShareKey,
            value: '$basisPoints',
          ),
        );
  }
}

plan.BudgetItem _budgetItem(BudgetItem b) => plan.BudgetItem(
  id: b.id,
  month: YearMonth.fromKey(b.month),
  name: b.name,
  categoryId: b.categoryId,
  amountMinor: b.amountMinor,
  kind: b.kind,
  isPaid: b.isPaid,
);

final planRepositoryProvider = Provider<PlanRepository>(
  (ref) => DriftPlanRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Makes [arrears] the rows of [CarriedArrears], in their order.
Future<void> writeCarriedArrears(
  AppDatabase db,
  List<CarriedArrear> arrears,
) async {
  await db.delete(db.carriedArrears).go();
  for (final (i, a) in arrears.indexed) {
    await db
        .into(db.carriedArrears)
        .insert(
          CarriedArrearsCompanion.insert(
            position: i,
            month: a.month.key,
            name: a.name,
            categoryId: Value(a.categoryId),
            budgetItemId: Value(a.itemId),
            frozenMinor: a.frozenMinor,
            leftMinor: a.leftMinor,
          ),
        );
  }
}
