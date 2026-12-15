import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/tax/tax_obligations.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Tax obligations, KRA payment allocations and income classes (doc 15
/// §D.2, schema 81). Every figure is a working estimate: verify with KRA.
class TaxObligationsRepository {
  TaxObligationsRepository(this._db);

  final AppDatabase _db;

  /// Keeps the obligation for [kind] and [period], computed as
  /// [amountMinor] with tax pack [packVersion]. One already kept is never
  /// changed: a newer pack does not rewrite an earlier period (TX-11).
  /// Returns its id.
  Future<int> record({
    required ObligationKind kind,
    required String period,
    required CalendarDate dueOn,
    required int amountMinor,
    required String packVersion,
    required DateTime at,
  }) => _db.transaction(() async {
    if (amountMinor < 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'is negative');
    }
    final kept = await _find(kind, period);
    if (kept != null) return kept.id;
    return _db
        .into(_db.taxObligations)
        .insert(
          TaxObligationsCompanion.insert(
            kind: kind.name,
            period: period,
            dueOn: dueOn.startInstant,
            amountMinor: amountMinor,
            packVersion: packVersion,
            computedAt: at,
          ),
        );
  });

  Future<TaxObligation?> _find(ObligationKind kind, String period) =>
      (_db.select(_db.taxObligations)
            ..where((o) => o.kind.equals(kind.name) & o.period.equals(period)))
          .getSingleOrNull();

  /// Every obligation, oldest due first.
  Future<List<TaxObligation>> all() => (_db.select(
    _db.taxObligations,
  )..orderBy([(o) => OrderingTerm.asc(o.dueOn)])).get();

  /// What is allocated to each obligation.
  Future<Map<int, int>> allocatedByObligation() async {
    final out = <int, int>{};
    for (final a in await _db.select(_db.taxPaymentAllocations).get()) {
      out[a.obligationId] = (out[a.obligationId] ?? 0) + a.amountMinor;
    }
    return out;
  }

  /// What is allocated from each KRA payment (transaction id).
  Future<Map<int, int>> allocatedByPayment() async {
    final out = <int, int>{};
    for (final a in await _db.select(_db.taxPaymentAllocations).get()) {
      out[a.transactionId] = (out[a.transactionId] ?? 0) + a.amountMinor;
    }
    return out;
  }

  /// Obligations with something left, oldest due first.
  Future<List<OpenObligation>> open() async {
    final allocated = await allocatedByObligation();
    return [
      for (final o in await all())
        if (o.amountMinor - (allocated[o.id] ?? 0) > 0)
          OpenObligation(
            id: o.id,
            period: o.period,
            dueOn: CalendarDate.local(o.dueOn),
            leftMinor: o.amountMinor - (allocated[o.id] ?? 0),
          ),
    ];
  }

  /// Allocates KRA payment [transactionId] of [paymentMinor] as [parts]
  /// (obligation id to amount), all or nothing. Refuses more than the
  /// payment has left or more than an obligation has left; what is not
  /// allocated stays as a credit.
  Future<void> allocate(
    int transactionId, {
    required int paymentMinor,
    required Map<int, int> parts,
  }) => _db.transaction(() async {
    final used = (await allocatedByPayment())[transactionId] ?? 0;
    final total = parts.values.fold(0, (s, v) => s + v);
    if (parts.values.any((v) => v <= 0)) {
      throw ArgumentError.value(parts, 'parts', 'has an amount <= 0');
    }
    if (used + total > paymentMinor) {
      throw StateError('More than the payment has left');
    }
    final left = {for (final o in await open()) o.id: o.leftMinor};
    for (final MapEntry(:key, :value) in parts.entries) {
      if (value > (left[key] ?? 0)) {
        throw StateError('More than obligation $key has left');
      }
    }
    for (final MapEntry(:key, :value) in parts.entries) {
      await _db
          .into(_db.taxPaymentAllocations)
          .insert(
            TaxPaymentAllocationsCompanion.insert(
              transactionId: transactionId,
              obligationId: key,
              amountMinor: value,
            ),
          );
    }
  });

  /// Marks obligation [id] filed; its figures never change after.
  Future<void> markFiled(int id, DateTime at) =>
      (_db.update(_db.taxObligations)..where((o) => o.id.equals(id))).write(
        TaxObligationsCompanion(
          filedAt: Value(at),
          status: const Value('filed'),
        ),
      );

  /// Income categories with no income class yet: to ask, never default.
  Future<List<({int id, String name})>> unclassedIncome() async => [
    for (final c
        in await (_db.select(_db.categories)..where(
              (c) =>
                  c.type.equalsValue(CategoryType.income) &
                  c.incomeClass.isNull() &
                  c.parentId.isNull(),
            ))
            .get())
      (id: c.id, name: c.name),
  ];

  /// Each income category's class, where the person gave one.
  Future<Map<int, IncomeClass>> incomeClasses() async => {
    for (final c
        in await (_db.select(_db.categories)..where(
              (c) =>
                  c.type.equalsValue(CategoryType.income) &
                  c.incomeClass.isNotNull(),
            ))
            .get())
      c.id: IncomeClass.values.byName(c.incomeClass!),
  };

  /// The person's answer for category [id].
  Future<void> setIncomeClass(int id, IncomeClass incomeClass) =>
      (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(incomeClass: Value(incomeClass.name)),
      );
}

final taxObligationsRepositoryProvider = Provider<TaxObligationsRepository>(
  (ref) => TaxObligationsRepository(ref.watch(appDatabaseProvider)),
);
