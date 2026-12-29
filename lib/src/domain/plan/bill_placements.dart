import '../time/calendar.dart';
import 'plan_payment.dart';

/// A bill a payment can be placed on (Phase 1, S3): a recurring bill on
/// one due date, or a budget item (a one-off or carried arrears).
class BillRef {
  const BillRef.recurring(int this.recurringId, CalendarDate this.dueOn)
    : budgetItemId = null;
  const BillRef.item(int this.budgetItemId) : recurringId = null, dueOn = null;

  final int? recurringId;
  final CalendarDate? dueOn;
  final int? budgetItemId;

  @override
  bool operator ==(Object other) =>
      other is BillRef &&
      other.recurringId == recurringId &&
      other.dueOn == dueOn &&
      other.budgetItemId == budgetItemId;

  @override
  int get hashCode => Object.hash(recurringId, dueOn, budgetItemId);

  @override
  String toString() => recurringId == null
      ? 'BillRef.item($budgetItemId)'
      : 'BillRef.recurring($recurringId, $dueOn)';
}

/// What has been placed on bills (Phase 1, S3; audits SB-6b, SB-6c, SB-9).
///
/// A bill is paid by what is placed on it: by the person ("Which bills?"),
/// by a bill marked paid, or by the transaction matched to that mark. Two
/// bills in one category no longer share one pot, and a payment can pay a
/// bill due in another month.
class BillPlacements {
  const BillPlacements({
    this.byEntry = const {},
    this.marks = const {},
    this.markedFromCategory = const {},
  });

  static const none = BillPlacements();

  /// What each transaction placed on each bill.
  final Map<int, Map<BillRef, int>> byEntry;

  /// What bills marked paid put on their own bill.
  final Map<BillRef, int> marks;

  /// What bills marked paid add to each category (as `markedPaidMinor`
  /// counts them) that pays their own bill and no other.
  final Map<int?, int> markedFromCategory;

  /// What is placed on each bill.
  Map<BillRef, int> get onBills {
    final out = {...marks};
    for (final bills in byEntry.values) {
      for (final MapEntry(key: bill, value: amount) in bills.entries) {
        out[bill] = (out[bill] ?? 0) + amount;
      }
    }
    return out;
  }

  /// What each transaction placed on bills, any bill and any month: that
  /// much of it pays no other bill.
  Map<int, int> get fromEntries => {
    for (final MapEntry(key: id, value: bills) in byEntry.entries)
      id: bills.values.fold(0, (s, a) => s + a),
  };

  bool get isEmpty =>
      byEntry.isEmpty && marks.isEmpty && markedFromCategory.isEmpty;

  /// These placements with only the transactions [keep] keeps, such as
  /// those made by a day.
  BillPlacements onlyEntries(bool Function(int id) keep) => BillPlacements(
    byEntry: {
      for (final MapEntry(key: id, value: bills) in byEntry.entries)
        if (keep(id)) id: bills,
    },
    marks: marks,
    markedFromCategory: markedFromCategory,
  );

  /// These placements with [more] added: what transaction [id] placed.
  BillPlacements withEntry(int id, Map<BillRef, int> more) {
    final bills = {...?byEntry[id]};
    for (final MapEntry(key: bill, value: amount) in more.entries) {
      bills[bill] = (bills[bill] ?? 0) + amount;
    }
    return BillPlacements(
      byEntry: {...byEntry, id: bills},
      marks: marks,
      markedFromCategory: markedFromCategory,
    );
  }

  /// These placements with [bills] marked paid, each placed on its own
  /// bill; only those paid on or before [upTo] when it is given, as
  /// `markedPaidTotals` counts them.
  BillPlacements withMarks(
    Iterable<MarkedPaidBill> bills, {
    CalendarDate? upTo,
  }) {
    final on = {...marks};
    final from = {...markedFromCategory};
    for (final m in bills) {
      final bill = m.bill;
      if (bill == null) continue;
      if (upTo != null && m.paidOn.isAfter(upTo)) continue;
      on[bill] = (on[bill] ?? 0) + m.amountMinor;
      from[m.categoryId] = (from[m.categoryId] ?? 0) + m.amountMinor;
    }
    return BillPlacements(
      byEntry: byEntry,
      marks: on,
      markedFromCategory: from,
    );
  }
}
