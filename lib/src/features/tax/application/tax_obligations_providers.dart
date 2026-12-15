import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/time/clock.dart';
import '../../../data/repositories/tax_obligations_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/enums.dart';
import '../../../domain/tax/kenyan_rules.dart';
import '../../../domain/tax/tax_estimate.dart';
import '../../../domain/tax/tax_obligations.dart';
import '../../../domain/time/calendar.dart';
import 'tax_providers.dart';

/// One kept obligation as the Tax screen lists it. Every figure: verify
/// with KRA.
class ObligationRow {
  const ObligationRow({
    required this.id,
    required this.kind,
    required this.period,
    required this.dueOn,
    required this.amountMinor,
    required this.allocatedMinor,
    required this.packVersion,
    required this.filed,
    this.filedOn,
    this.acknowledgement,
    this.changes = const [],
  });

  final int id;
  final ObligationKind kind;
  final String period;
  final CalendarDate dueOn;
  final int amountMinor;
  final int allocatedMinor;
  final String packVersion;
  final bool filed;

  /// When it was filed (mockup 09 D), and the KRA acknowledgement number
  /// given then (schema 87); null when not filed or none was given.
  final CalendarDate? filedOn;
  final String? acknowledgement;

  /// Its amendments, newest first (mockup 25 A, schema 86).
  final List<ObligationChange> changes;

  int get leftMinor => amountMinor - allocatedMinor;
}

/// One amendment of an obligation (mockup 25): from what figure to what,
/// who, when and why, with the amended return when it was filed.
class ObligationChange {
  const ObligationChange({
    required this.fromMinor,
    required this.toMinor,
    required this.by,
    required this.on,
    required this.reason,
    this.amendedReturn,
  });

  /// Splits a stored reason back into the reason and the amended return
  /// [TaxObligationsRepository.amend] appended to it.
  factory ObligationChange.of({
    required int fromMinor,
    required int toMinor,
    required String by,
    required DateTime at,
    required String reason,
  }) {
    final m = RegExp(r'^(.*) \(amended return (.+)\)$').firstMatch(reason);
    return ObligationChange(
      fromMinor: fromMinor,
      toMinor: toMinor,
      by: by,
      on: CalendarDate.local(at),
      reason: m?.group(1) ?? reason,
      amendedReturn: m?.group(2),
    );
  }

  final int fromMinor;
  final int toMinor;
  final String by;
  final CalendarDate on;
  final String reason;
  final String? amendedReturn;
}

/// A payment to KRA and how much of it is not allocated yet: a credit
/// until it is.
class KraPayment {
  const KraPayment({
    required this.transactionId,
    required this.day,
    required this.amountMinor,
    required this.allocatedMinor,
  });

  final int transactionId;
  final CalendarDate day;
  final int amountMinor;
  final int allocatedMinor;

  int get unallocatedMinor => amountMinor - allocatedMinor;
}

/// Obligations, KRA payments and income categories still to classify
/// (doc 15 §D.2).
class ObligationsView {
  const ObligationsView({
    required this.obligations,
    required this.payments,
    required this.unclassed,
    required this.canKeepLastMonth,
    required this.lastMonth,
    this.problems = const [],
  });

  final List<ObligationRow> obligations;
  final List<KraPayment> payments;
  final List<({int id, String name})> unclassed;

  /// Whether last month's Turnover Tax can be kept as an obligation: the
  /// space pays TOT and it is not kept yet.
  final bool canKeepLastMonth;
  final YearMonth lastMonth;

  /// Allocations that no longer count in full (the payment was edited,
  /// deleted, or is no longer marked as a tax payment), with the reason:
  /// shown so they are put right, never dropped silently.
  final List<AllocationProblem> problems;

  /// What all payments hold that is not allocated: a credit, carried.
  int get creditMinor => payments.fold(0, (s, p) => s + p.unallocatedMinor);
}

final obligationsViewProvider = FutureProvider<ObligationsView>((ref) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(taxObligationsRepositoryProvider);
  final view = await ref.watch(taxViewProvider.future);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final allocated = await repo.allocatedByObligation();
  final byPayment = await repo.allocatedByPayment();
  final kept = await repo.all();
  final owed = await repo.effectiveByObligation();
  final last = today.yearMonth.previous;
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(
        from: today.addDays(-400).startInstant,
        to: today.addDays(1).startInstant,
      );
  // Asked only for income categories that money came in under.
  final unclassed = [
    for (final c in await repo.unclassedIncome())
      if (entries.any((e) => e.isInflow && e.categoryId == c.id)) c,
  ];
  // TOT only when every income class that money came in under can be
  // under it: never professional fees or rent (owner brief 2026-12-15).
  final classes = await repo.incomeClasses();
  final incomeIn = {
    for (final e in entries)
      if (e.isInflow && classes.containsKey(e.categoryId)) e.categoryId!,
  };
  return ObligationsView(
    obligations: [
      for (final o in kept)
        ObligationRow(
          id: o.id,
          kind: ObligationKind.values.byName(o.kind),
          period: o.period,
          dueOn: CalendarDate.local(o.dueOn),
          amountMinor: owed[o.id] ?? o.amountMinor,
          allocatedMinor: allocated[o.id] ?? 0,
          packVersion: o.packVersion,
          filed: o.filedAt != null,
          filedOn: o.filedAt == null ? null : CalendarDate.local(o.filedAt!),
          acknowledgement: o.kraAcknowledgement,
          changes: [
            for (final a in (await repo.history(o.id)).reversed)
              ObligationChange.of(
                fromMinor: a.previousMinor,
                toMinor: a.amountMinor,
                by: a.amendedBy,
                at: a.amendedAt,
                reason: a.reason,
              ),
          ],
        ),
    ],
    payments: [
      for (final e in entries)
        if (e.categoryType == CategoryType.tax &&
            e.isOutflow &&
            e.currency == BaseCurrency.code)
          KraPayment(
            transactionId: e.id,
            day: e.date,
            amountMinor: e.amountMinor,
            allocatedMinor: byPayment[e.id] ?? 0,
          ),
    ]..sort((a, b) => b.day.compareTo(a.day)),
    unclassed: unclassed,
    problems: await repo.allocationProblems(),
    lastMonth: last,
    canKeepLastMonth:
        view.kind == TaxKind.turnover &&
        unclassed.isEmpty &&
        incomeIn.every((id) => totEligible(classes[id]!)) &&
        !kept.any((o) => o.kind == 'tot' && o.period == '$last'),
  );
});

/// Who amendments made on this phone are by.
const amendedByYou = 'You';

/// Keeping obligations, allocating KRA payments and classing income.
class ObligationActions {
  ObligationActions(this._ref);

  final Ref _ref;

  TaxObligationsRepository get _repo =>
      _ref.read(taxObligationsRepositoryProvider);

  void _refresh() => _ref.invalidate(obligationsViewProvider);

  /// Keeps last month's Turnover Tax, as the estimate computes it with the
  /// tax pack in this app, with that pack's version.
  Future<void> keepLastMonthTot() async {
    final view = await _ref.read(taxViewProvider.future);
    final last = view.lastMonth;
    await _repo.record(
      kind: ObligationKind.tot,
      period: '${last.month}',
      dueOn: last.due,
      amountMinor: last.taxMinor,
      packVersion: '${view.pack.version}',
      at: _ref.read(clockProvider)(),
    );
    _refresh();
  }

  /// The oldest-first suggestion for [payment].
  Future<AllocationSuggestion> suggest(KraPayment payment) async =>
      suggestAllocation(payment.unallocatedMinor, await _repo.open());

  /// Allocates [payment] as [parts], once the person confirms.
  Future<void> allocate(KraPayment payment, Map<int, int> parts) async {
    await _repo.allocate(
      payment.transactionId,
      paymentMinor: payment.amountMinor,
      parts: parts,
    );
    _refresh();
  }

  /// Amends obligation [id] to [amountMinor] for [reason] (mockup 25),
  /// with the [amendedReturn] a filed obligation needs. The obligation and
  /// its earlier amendments stay as they were.
  Future<void> amend(
    int id, {
    required int amountMinor,
    required String reason,
    String? amendedReturn,
  }) async {
    final view = await _ref.read(taxViewProvider.future);
    await _repo.amend(
      id,
      amountMinor: amountMinor,
      packVersion: '${view.pack.version}',
      reason: reason,
      by: amendedByYou,
      at: _ref.read(clockProvider)(),
      amendedReturn: amendedReturn,
    );
    _refresh();
  }

  Future<void> setIncomeClass(int categoryId, IncomeClass c) async {
    await _repo.setIncomeClass(categoryId, c);
    _refresh();
  }
}

final obligationActionsProvider = Provider<ObligationActions>(
  ObligationActions.new,
);
