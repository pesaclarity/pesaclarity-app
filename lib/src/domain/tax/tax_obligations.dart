import '../time/calendar.dart';

/// What a tax obligation is for (doc 15 §D.2.1).
enum ObligationKind { tot, vat, instalment, income, wht }

/// What kind of income a category holds, for TOT eligibility (§D.2.3).
/// Asked of the person; never defaulted.
enum IncomeClass {
  professional('Professional or consulting fees'),
  rent('Rent'),
  goods('Sales of goods'),
  other('Something else');

  const IncomeClass(this.label);

  final String label;
}

/// An obligation still open: what it was computed as, less what is
/// allocated to it.
class OpenObligation {
  const OpenObligation({
    required this.id,
    required this.period,
    required this.dueOn,
    required this.leftMinor,
  });

  final int id;
  final String period;
  final CalendarDate dueOn;
  final int leftMinor;
}

/// A suggested split of one KRA payment.
class AllocationSuggestion {
  const AllocationSuggestion(this.parts, this.creditMinor);

  /// Obligation id to amount, oldest due first.
  final Map<int, int> parts;

  /// What is left over: kept as a credit, never dropped.
  final int creditMinor;
}

/// Suggests how [paymentMinor] pays [open]: the oldest due first, each up
/// to what is left on it (never by the month it was paid in, TX-05). What
/// is over stays as a credit (TX-10). Only a suggestion: the person
/// confirms it.
AllocationSuggestion suggestAllocation(
  int paymentMinor,
  Iterable<OpenObligation> open,
) {
  if (paymentMinor <= 0) {
    throw ArgumentError.value(paymentMinor, 'paymentMinor', 'must be > 0');
  }
  final ordered = [...open.where((o) => o.leftMinor > 0)]
    ..sort((a, b) {
      final byDue = a.dueOn.compareTo(b.dueOn);
      return byDue != 0 ? byDue : a.id.compareTo(b.id);
    });
  var left = paymentMinor;
  final parts = <int, int>{};
  for (final o in ordered) {
    if (left == 0) break;
    final take = o.leftMinor < left ? o.leftMinor : left;
    parts[o.id] = take;
    left -= take;
  }
  return AllocationSuggestion(parts, left);
}
