import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/tax/tax_obligations.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Tax obligations, KRA payment allocations and income classes (doc 15
/// §D.2, schema 81). Every figure is a working estimate: verify with KRA.
/// Obligations whose due dates are unsourced: never kept (owner decision
/// 2026-12-15, doc 15 §D).
const unsourcedDueDates = {ObligationKind.vat, ObligationKind.income};

class TaxObligationsRepository {
  TaxObligationsRepository(this._db);

  final AppDatabase _db;

  /// Keeps the obligation for [kind] and [period], computed as
  /// [amountMinor] with tax pack [packVersion]. One already kept is never
  /// changed: a newer pack does not rewrite an earlier period (TX-11).
  /// Returns its id.
  ///
  /// VAT and income tax return obligations are refused: their due dates
  /// are not in a source the app holds, and the owner decided (2026-12-15,
  /// doc 15 §D) they stay "Verify with KRA" and are not kept.
  Future<int> record({
    required ObligationKind kind,
    required String period,
    required CalendarDate dueOn,
    required int amountMinor,
    required String packVersion,
    required DateTime at,
  }) => _db.transaction(() async {
    if (unsourcedDueDates.contains(kind)) {
      throw ArgumentError.value(kind, 'kind', 'due date not sourced');
    }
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

  /// What is allocated to each obligation, counting from each KRA payment
  /// only what that payment still holds ([allocationProblems]).
  Future<Map<int, int>> allocatedByObligation() async {
    final out = <int, int>{};
    for (final (a, counted) in await _counted()) {
      out[a.obligationId] = (out[a.obligationId] ?? 0) + counted;
    }
    return out;
  }

  /// What is allocated from each KRA payment (transaction id), as kept.
  Future<Map<int, int>> allocatedByPayment() async {
    final out = <int, int>{};
    for (final a in await _db.select(_db.taxPaymentAllocations).get()) {
      out[a.transactionId] = (out[a.transactionId] ?? 0) + a.amountMinor;
    }
    return out;
  }

  /// Why [transactionId] cannot pay KES tax, or null when it can: it must
  /// be a live KES outflow in the records, not deleted, classified as a
  /// tax payment ([_isTaxPayment]).
  Future<String?> _unfit(int transactionId) async {
    final t = await (_db.select(
      _db.transactions,
    )..where((r) => r.id.equals(transactionId))).getSingleOrNull();
    // Deleted and not put back (Phase 1, S4 keeps a restored deletion as
    // history).
    final deleted =
        await (_db.select(_db.deletedTransactions)..where(
              (d) =>
                  d.transactionId.equals(transactionId) & d.restoredAt.isNull(),
            ))
            .getSingleOrNull();
    if (t == null || deleted != null) return 'is not in your records';
    if (t.direction != TransactionDirection.outflow) return 'is not money out';
    if (t.currency != 'KES') return 'is in ${t.currency}, not KES';
    // A KES outflow alone is not evidence of a KRA payment (owner review
    // at 827a676): it must be put under a Tax category, or be paid to KRA.
    if (!await _isTaxPayment(t)) {
      return 'is not marked as a tax payment (Tax category or KRA payee)';
    }
    return null;
  }

  /// KRA's M-Pesa paybill number, as printed on iTax payment slips.
  static const kraPaybill = '572572';

  static final _kraName = RegExp(
    r'(^|[^a-z])(kra|itax)([^a-z]|$)|kenya revenue authority',
    caseSensitive: false,
  );

  /// Whether [t] is classified as a tax payment: its category (the
  /// person's choice, else the suggestion) is a Tax category or sits
  /// under one, or it is paid to KRA by name.
  Future<bool> _isTaxPayment(TransactionRecord t) async {
    var categoryId = t.categoryOverrideId ?? t.autoCategoryId;
    for (var depth = 0; categoryId != null && depth < 8; depth++) {
      final c = await (_db.select(
        _db.categories,
      )..where((r) => r.id.equals(categoryId!))).getSingleOrNull();
      if (c == null) break;
      if (c.type == CategoryType.tax) return true;
      categoryId = c.parentId;
    }
    // KRA's M-Pesa paybill 572572 (iTax payment slips; verify with KRA).
    if ((t.counterpartyValue ?? '').trim() == kraPaybill) return true;
    final names = [t.counterpartyName];
    if (t.payeeId case final payeeId?) {
      final p = await (_db.select(
        _db.payees,
      )..where((r) => r.id.equals(payeeId))).getSingleOrNull();
      names.add(p?.displayName);
    }
    return names.any((n) => n != null && _kraName.hasMatch(n));
  }

  /// Every allocation with what of it counts: allocations from one payment
  /// count oldest first up to the payment's amount as it is now; from a
  /// payment that cannot pay KES tax ([_unfit]), nothing counts.
  Future<List<(TaxPaymentAllocation, int)>> _counted() async {
    final rows = await (_db.select(
      _db.taxPaymentAllocations,
    )..orderBy([(a) => OrderingTerm.asc(a.id)])).get();
    final room = <int, int>{};
    final out = <(TaxPaymentAllocation, int)>[];
    for (final a in rows) {
      if (!room.containsKey(a.transactionId)) {
        room[a.transactionId] = await _unfit(a.transactionId) != null
            ? 0
            : (await (_db.select(
                    _db.transactions,
                  )..where((r) => r.id.equals(a.transactionId))).getSingle())
                  .amountMinor;
      }
      final counted = a.amountMinor.clamp(0, room[a.transactionId]!);
      room[a.transactionId] = room[a.transactionId]! - counted;
      out.add((a, counted));
    }
    return out;
  }

  /// Allocations the canonical transaction no longer covers (edited,
  /// deleted, another currency or direction): kept as they were, never
  /// deleted, counted only as far as the payment holds, and listed here
  /// so they can be put right.
  Future<List<AllocationProblem>> allocationProblems() async => [
    for (final (a, counted) in await _counted())
      if (counted != a.amountMinor)
        AllocationProblem(
          allocationId: a.id,
          transactionId: a.transactionId,
          obligationId: a.obligationId,
          keptMinor: a.amountMinor,
          countedMinor: counted,
          reason:
              await _unfit(a.transactionId) ??
              'the payment no longer covers it',
        ),
  ];

  /// Obligations with something left, oldest due first.
  Future<List<OpenObligation>> open() async {
    final allocated = await allocatedByObligation();
    final owed = await effectiveByObligation();
    return [
      for (final o in await all())
        if (owed[o.id]! - (allocated[o.id] ?? 0) > 0)
          OpenObligation(
            id: o.id,
            period: o.period,
            dueOn: CalendarDate.local(o.dueOn),
            leftMinor: owed[o.id]! - (allocated[o.id] ?? 0),
          ),
    ];
  }

  /// What each obligation comes to now: its latest amendment's figure,
  /// else its own (schema 86).
  Future<Map<int, int>> effectiveByObligation() async {
    final out = {for (final o in await all()) o.id: o.amountMinor};
    for (final a in await _amendments()) {
      out[a.obligationId] = a.amountMinor;
    }
    return out;
  }

  /// What is allocated to an obligation beyond what it comes to after an
  /// amendment down: a credit, never deleted (doc 15 §A.6 item 3).
  Future<Map<int, int>> excessByObligation() async {
    final allocated = await allocatedByObligation();
    final owed = await effectiveByObligation();
    return {
      for (final MapEntry(:key, :value) in allocated.entries)
        if (value > (owed[key] ?? 0)) key: value - (owed[key] ?? 0),
    };
  }

  /// Every amendment, oldest first (by id, which follows the chain).
  Future<List<TaxObligationAmendment>> _amendments([int? obligationId]) {
    final q = _db.select(_db.taxObligationAmendments)
      ..orderBy([(a) => OrderingTerm.asc(a.id)]);
    if (obligationId != null) {
      q.where((a) => a.obligationId.equals(obligationId));
    }
    return q.get();
  }

  /// Obligation [obligationId]'s amendments in order: who, when, why, and
  /// from what figure to what.
  Future<List<TaxObligationAmendment>> history(int obligationId) =>
      _amendments(obligationId);

  /// Amends obligation [obligationId] to [amountMinor] (KES) with tax pack
  /// [packVersion], by [by], for [reason]. The obligation row and every
  /// earlier amendment stay as they are; the new row records the figure it
  /// replaces and the amendment it supersedes. A filed obligation needs
  /// [amendedReturn], the amended return it follows. Allocations stay on
  /// the obligation; any past the new figure count as credit. Returns the
  /// amendment's id.
  Future<int> amend(
    int obligationId, {
    required int amountMinor,
    required String packVersion,
    required String reason,
    required String by,
    required DateTime at,
    String? amendedReturn,
  }) => _db.transaction(() async {
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'is blank');
    }
    if (by.trim().isEmpty) throw ArgumentError.value(by, 'by', 'is blank');
    if (amountMinor < 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'is negative');
    }
    final o = await (_db.select(
      _db.taxObligations,
    )..where((r) => r.id.equals(obligationId))).getSingleOrNull();
    if (o == null) throw StateError('No obligation $obligationId');
    final ret = amendedReturn?.trim() ?? '';
    if (o.filedAt != null && ret.isEmpty) {
      throw StateError(
        'A filed obligation is amended only by an amended return',
      );
    }
    final chain = await _amendments(obligationId);
    final previous = chain.isEmpty ? o.amountMinor : chain.last.amountMinor;
    return _db
        .into(_db.taxObligationAmendments)
        .insert(
          TaxObligationAmendmentsCompanion.insert(
            obligationId: obligationId,
            previousMinor: previous,
            amountMinor: amountMinor,
            packVersion: packVersion,
            reason: ret.isEmpty
                ? reason.trim()
                : '${reason.trim()} (amended return $ret)',
            amendedAt: at,
            amendedBy: by.trim(),
            supersedesId: Value(chain.isEmpty ? null : chain.last.id),
          ),
        );
  });

  /// Allocates KRA payment [transactionId] of [paymentMinor] as [parts]
  /// (obligation id to amount), all or nothing. Refuses more than the
  /// payment has left or more than an obligation has left; what is not
  /// allocated stays as a credit.
  Future<void> allocate(
    int transactionId, {
    required int paymentMinor,
    required Map<int, int> parts,
  }) => _db.transaction(() async {
    // Checked against the transaction as recorded, never the caller's
    // figure alone.
    if (await _unfit(transactionId) case final why?) {
      throw StateError('That payment $why');
    }
    final t = await (_db.select(
      _db.transactions,
    )..where((r) => r.id.equals(transactionId))).getSingle();
    if (t.amountMinor != paymentMinor) {
      throw StateError(
        'The payment is ${t.amountMinor} in the records, not $paymentMinor',
      );
    }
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

/// A tax payment allocation its transaction does not cover in full.
class AllocationProblem {
  const AllocationProblem({
    required this.allocationId,
    required this.transactionId,
    required this.obligationId,
    required this.keptMinor,
    required this.countedMinor,
    required this.reason,
  });

  final int allocationId;
  final int transactionId;
  final int obligationId;
  final int keptMinor;
  final int countedMinor;
  final String reason;
}

final taxObligationsRepositoryProvider = Provider<TaxObligationsRepository>(
  (ref) => TaxObligationsRepository(ref.watch(appDatabaseProvider)),
);
