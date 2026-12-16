/// Leakage lifecycle (docs/audit/intelligence/12-leakage-rules.md §2–§5).
///
/// An assessment targets one component of one transaction. Analytical
/// only: it never posts to the journal or changes a balance.
library;

/// Where an assessment sits. "Not assessed" is the absence of one.
enum LeakageState { potential, confirmed, dismissed }

/// The part of a transaction an assessment targets (11 §3).
enum LeakageComponent { whole, fee, interest, fulizaCharge, exchangeCost, part }

/// One assessed component of one transaction.
class LeakageAssessment {
  const LeakageAssessment({
    required this.transactionId,
    required this.component,
    required this.amountMinor,
    required this.state,
    required this.occurredAt,
    required this.currency,
    this.partPosition,
    this.recognisedMinor,
    this.rules = const [],
  });

  final int transactionId;
  final LeakageComponent component;
  final int? partPosition;

  /// What the user or a rule marked; never more than [recognisedMinor].
  final int amountMinor;

  /// The component's recognised amount now (refunds may lower it), when
  /// known. The counted amount is capped at it (§5.3).
  final int? recognisedMinor;
  final LeakageState state;
  final DateTime occurredAt;
  final String currency;
  final List<String> rules;

  /// The amount that counts: [amountMinor] capped at [recognisedMinor].
  int get countedMinor {
    final cap = recognisedMinor;
    final a = amountMinor < 0 ? 0 : amountMinor;
    return cap == null || a <= cap ? a : (cap < 0 ? 0 : cap);
  }

  /// Identity of the assessed component (§5.1).
  (int, LeakageComponent, int?) get key =>
      (transactionId, component, partPosition);
}
