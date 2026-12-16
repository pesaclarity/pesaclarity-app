import '../../core/money/money.dart';
import '../books/journal_balances.dart';
import '../insights/leakage.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';

/// How essential spending is (10-spending-priorities.md). Unset is
/// Unclassified; nothing is classified by default.
enum SpendingPriority {
  basic('Basic needs'),
  secondary('Secondary needs'),
  luxury('Luxuries');

  const SpendingPriority(this.label);

  final String label;
}

/// What a priority rule is set on.
enum PriorityTarget { category, payee, transaction, part }

/// One stored rule (`spending_priorities`).
class PriorityRule {
  const PriorityRule({
    required this.target,
    required this.targetId,
    required this.priority,
    this.partPosition,
    this.effectiveFrom,
  });

  final PriorityTarget target;
  final int targetId;
  final int? partPosition;
  final SpendingPriority priority;

  /// From when it applies; null for all time.
  final DateTime? effectiveFrom;

  bool appliesAt(DateTime at) {
    final from = effectiveFrom;
    return from == null || !at.isBefore(from);
  }
}

/// Resolves an entry's priority by precedence (10 §3): transaction, payee,
/// subcategory, category; else null (Unclassified). Rules are read at read
/// time, never stamped on rows.
class PriorityRules {
  PriorityRules(Iterable<PriorityRule> rules) {
    for (final r in rules) {
      switch (r.target) {
        case PriorityTarget.category:
          _category[r.targetId] = r;
        case PriorityTarget.payee:
          _payee[r.targetId] = r;
        case PriorityTarget.transaction:
          _transaction[r.targetId] = r;
        case PriorityTarget.part:
          // Split parts are read whole in the ledger today; a part rule
          // waits for the part's position to reach the entry.
          break;
      }
    }
  }

  final _category = <int, PriorityRule>{};
  final _payee = <int, PriorityRule>{};
  final _transaction = <int, PriorityRule>{};

  SpendingPriority? of(LedgerEntry e) {
    final at = e.occurredAt;
    PriorityRule? pick(PriorityRule? r) =>
        r != null && r.appliesAt(at) ? r : null;
    final rule =
        pick(_transaction[e.id]) ??
        (e.payeeId == null ? null : pick(_payee[e.payeeId])) ??
        (e.subcategoryId == null ? null : pick(_category[e.subcategoryId])) ??
        (e.categoryId == null ? null : pick(_category[e.categoryId]));
    return rule?.priority;
  }
}

/// Expenditure by priority in a period (10 §2): Basic + Secondary + Luxury
/// + Unclassified + Financial costs = total expenditure (spending with
/// fees), so the view reconciles to Insights and nothing counts twice.
class PriorityBreakdown {
  const PriorityBreakdown({
    required this.byPriority,
    required this.unclassifiedMinor,
    required this.financialCostsMinor,
  });

  factory PriorityBreakdown.of(
    Iterable<LedgerEntry> entries, {
    required PriorityRules rules,
    required DateTime from,
    required DateTime to,
    String? currency,
    JournalBalances? journal,
  }) {
    currency ??= BaseCurrency.code;
    // Costs exactly as Insights counts them (fees, charges, Fuliza,
    // exchange), so the lines add up to its expenditure.
    final costs = LeakageBreakdown.of(
      entries,
      from: from,
      to: to,
      currency: currency,
      journal: journal,
    ).costsMinor;
    final by = {for (final p in SpendingPriority.values) p: 0};
    var unclassified = 0;
    for (final e in entries) {
      if (e.currency != currency ||
          e.occurredAt.isBefore(from) ||
          !e.occurredAt.isBefore(to)) {
        continue;
      }
      final spent = spendingOf(e);
      if (spent == 0) continue;
      final p = rules.of(e);
      if (p == null) {
        unclassified += spent;
      } else {
        by[p] = by[p]! + spent;
      }
    }
    return PriorityBreakdown(
      byPriority: by,
      unclassifiedMinor: unclassified,
      financialCostsMinor: costs,
    );
  }

  final Map<SpendingPriority, int> byPriority;
  final int unclassifiedMinor;

  /// Fees and charges: their own line, never a priority bucket.
  final int financialCostsMinor;

  int get totalMinor =>
      byPriority.values.fold(0, (a, b) => a + b) +
      unclassifiedMinor +
      financialCostsMinor;

  /// The lines in the order Insights lists them.
  List<(String, int)> get lines => [
    for (final p in SpendingPriority.values) (p.label, byPriority[p]!),
    ('Unclassified', unclassifiedMinor),
    ('Financial costs', financialCostsMinor),
  ];
}
