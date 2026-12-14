import '../../money/amount_checks.dart';
import '../../time/calendar.dart';

/// An invoice's status as one label, for a list: overdue wins over part
/// paid. Use [PaymentStatus] and [Overdue] where both matter. Derived from
/// the invoice's dates, allocations and write-offs; never stored as a
/// manual flag (doc 16).
enum InvoiceStatus { draft, issued, partPaid, paid, overdue, forfeited }

/// How much of an invoice is settled, whatever its due date.
enum PaymentStatus { draft, unpaid, partPaid, paid, forfeited }

/// An invoice past its due date (and grace) with something still owed.
class Overdue {
  const Overdue(this.daysLate);

  /// Days since the due date (grace days included).
  final int daysLate;

  @override
  bool operator ==(Object other) =>
      other is Overdue && other.daysLate == daysLate;

  @override
  int get hashCode => daysLate.hashCode;

  @override
  String toString() => 'Overdue($daysLate days)';
}

/// A time entry's payment status, inherited from its invoice.
enum EntryPaymentStatus { unbilled, billed, partPaid, paid, forfeited }

/// What settles part of an invoice.
enum AllocationKind {
  /// Money the client paid.
  payment,

  /// Tax the client withheld and recorded (a credit, not a shortfall).
  withheldTax,

  /// A bank charge taken on the way, recorded as such.
  bankCharge,
}

/// An amount applied to an invoice on a day. A payment short only by a
/// recorded withholding or bank charge therefore leaves nothing
/// outstanding and counts as Paid (owner default 9).
class Allocation {
  Allocation({
    required this.on,
    required int amountMinor,
    this.kind = AllocationKind.payment,
  }) : amountMinor = positive(amountMinor, 'amountMinor');

  final CalendarDate on;
  final int amountMinor;
  final AllocationKind kind;

  /// When it was reversed; null while it stands. The row stays.
  CalendarDate? reversedOn;

  bool get isActive => reversedOn == null;

  /// Whether it counted on [day]: made by then, not yet reversed.
  bool countsOn(CalendarDate day) =>
      !on.isAfter(day) && (reversedOn == null || reversedOn!.isAfter(day));
}

/// A write-off of what the client will not pay: bad debt expense, with a
/// reason. Reversible; nothing is deleted.
class WriteOff {
  WriteOff._(this.on, this.amountMinor, this.reason);

  final CalendarDate on;
  final int amountMinor;
  final String reason;

  /// When it was reversed; null while it stands.
  CalendarDate? reversedOn;
  String? reversalReason;

  bool get isActive => reversedOn == null;

  /// Whether it counted on [day]: made by then, not yet reversed.
  bool countsOn(CalendarDate day) =>
      !on.isAfter(day) && (reversedOn == null || reversedOn!.isAfter(day));
}

/// One invoice's receivable: what was invoiced, what was paid and what was
/// written off. Revenue is never changed by payment or write-off.
class InvoiceAccount {
  InvoiceAccount({
    required int totalMinor,
    this.issuedOn,
    this.dueOn,
    int graceDays = 0,
  }) : totalMinor = notNegative(totalMinor, 'totalMinor'),
       graceDays = notNegative(graceDays, 'graceDays');

  final int totalMinor;
  final CalendarDate? issuedOn;
  final CalendarDate? dueOn;

  /// Days after [dueOn] before it is overdue: none by default, set per
  /// client (owner default 10).
  final int graceDays;
  final List<Allocation> _allocations = [];
  final List<WriteOff> _writeOffs = [];

  List<Allocation> get allocations => List.unmodifiable(_allocations);
  List<WriteOff> get writeOffs => List.unmodifiable(_writeOffs);

  /// Everything applied and not reversed: cash, recorded withholding and
  /// bank charges. This settles the receivable; it is not the cash
  /// collected.
  int get paidMinor => _allocations
      .where((a) => a.isActive)
      .fold(0, (s, a) => s + a.amountMinor);

  /// What was applied of [kind] and not reversed.
  int appliedOf(AllocationKind kind) => _allocations
      .where((a) => a.isActive && a.kind == kind)
      .fold(0, (s, a) => s + a.amountMinor);

  /// Applied as at the end of [day]: later payments and reversals do not
  /// change it.
  int paidMinorOn(CalendarDate day) => _allocations
      .where((a) => a.countsOn(day))
      .fold(0, (s, a) => s + a.amountMinor);

  /// What was applied of [kind] as at the end of [day].
  int appliedOfOn(AllocationKind kind, CalendarDate day) => _allocations
      .where((a) => a.kind == kind && a.countsOn(day))
      .fold(0, (s, a) => s + a.amountMinor);

  /// Bad debt standing at the end of [day].
  int badDebtMinorOn(CalendarDate day) => _writeOffs
      .where((w) => w.countsOn(day))
      .fold(0, (s, w) => s + w.amountMinor);

  /// The receivable left at the end of [day]: nothing before issue.
  int outstandingMinorOn(CalendarDate day) {
    final issued = issuedOn;
    if (issued == null || issued.isAfter(day)) return 0;
    final left = totalMinor - paidMinorOn(day) - badDebtMinorOn(day);
    return left < 0 ? 0 : left;
  }

  /// Money the client actually paid: excludes withholding, bank charges
  /// and write-offs.
  int get cashReceivedMinor => appliedOf(AllocationKind.payment);

  /// Withholding tax credited (a tax asset, not cash).
  int get withheldTaxMinor => appliedOf(AllocationKind.withheldTax);

  /// Bank charges taken on the way (an expense, not cash).
  int get bankChargesMinor => appliedOf(AllocationKind.bankCharge);

  /// Bad debt expense recognised: active write-offs.
  int get badDebtMinor =>
      _writeOffs.where((w) => w.isActive).fold(0, (s, w) => s + w.amountMinor);

  /// The receivable left: never negative.
  int get outstandingMinor {
    final left = totalMinor - paidMinor - badDebtMinor;
    return left < 0 ? 0 : left;
  }

  /// Applies a payment. Refused on a draft, past the outstanding amount
  /// (an overpayment is a separate credit), or while forfeited.
  void pay(Allocation allocation) {
    _checkDated(allocation.on);
    if (allocation.amountMinor > outstandingMinor ||
        !_fitsFrom(allocation.on, allocation.amountMinor)) {
      throw StateError('More than is outstanding');
    }
    _allocations.add(allocation);
  }

  /// Writes off the whole remaining balance (owner default 11: a partial
  /// forfeit is only ever of what remains), with a reason. The receivable
  /// is cleared; revenue stays as invoiced.
  WriteOff forfeit({required CalendarDate on, required String reason}) {
    final clean = reason.trim();
    if (clean.isEmpty) throw ArgumentError.value(reason, 'reason');
    _checkDated(on);
    // What was outstanding on the write-off's own day, and it must still
    // fit on every later day with an event.
    final amount = outstandingMinorOn(on);
    if (amount <= 0) throw StateError('Nothing outstanding to write off');
    if (amount > outstandingMinor || !_fitsFrom(on, amount)) {
      throw StateError('Later payments leave less to write off');
    }
    final w = WriteOff._(on, amount, clean);
    _writeOffs.add(w);
    return w;
  }

  /// A write-off kept earlier, restored with its own amount (at most
  /// what is outstanding).
  WriteOff restoreWriteOff({
    required CalendarDate on,
    required int amountMinor,
    required String reason,
  }) {
    _checkDated(on);
    if (amountMinor <= 0 ||
        amountMinor > outstandingMinor ||
        !_fitsFrom(on, amountMinor)) {
      throw StateError('Write-off does not fit the balance');
    }
    final w = WriteOff._(on, amountMinor, reason);
    _writeOffs.add(w);
    return w;
  }

  /// Refuses an event on a draft or dated before the invoice was issued.
  void _checkDated(CalendarDate on) {
    final issued = issuedOn;
    if (issued == null) throw StateError('A draft cannot be settled');
    if (on.isBefore(issued)) {
      throw StateError('Dated before the invoice was issued');
    }
  }

  /// Whether [amountMinor] more settled from [from] on keeps every later
  /// day within the invoice total: a back-dated event is checked against
  /// all the receivable history after it.
  bool _fitsFrom(CalendarDate from, int amountMinor) {
    final days = <CalendarDate>{from};
    for (final a in _allocations) {
      days.add(a.on);
      if (a.reversedOn != null) days.add(a.reversedOn!);
    }
    for (final w in _writeOffs) {
      days.add(w.on);
      if (w.reversedOn != null) days.add(w.reversedOn!);
    }
    for (final d in days) {
      if (d.isBefore(from)) continue;
      if (totalMinor - paidMinorOn(d) - badDebtMinorOn(d) < amountMinor) {
        return false;
      }
    }
    return true;
  }

  /// Reverses [allocation] on [on]: it stops counting from that day; the
  /// record stays, and reports before [on] are unchanged.
  void reverseAllocation(Allocation allocation, {required CalendarDate on}) {
    if (!_allocations.contains(allocation) || !allocation.isActive) {
      throw StateError('Not an active allocation of this invoice');
    }
    if (on.isBefore(allocation.on)) {
      throw StateError('A reversal cannot come before its allocation');
    }
    allocation.reversedOn = on;
  }

  /// Reverses [writeOff]: the receivable comes back; the record stays.
  void reverse(WriteOff writeOff, {required CalendarDate on, String? reason}) {
    if (!_writeOffs.contains(writeOff) || !writeOff.isActive) {
      throw StateError('Not an active write-off of this invoice');
    }
    if (on.isBefore(writeOff.on)) {
      throw StateError('A reversal cannot come before its write-off');
    }
    writeOff
      ..reversedOn = on
      ..reversalReason = reason;
  }

  /// How much is settled as at the end of [day], apart from overdue.
  PaymentStatus paymentStatusOn(CalendarDate day) {
    final issued = issuedOn;
    if (issued == null || issued.isAfter(day)) return PaymentStatus.draft;
    if (outstandingMinorOn(day) == 0) {
      return badDebtMinorOn(day) > 0
          ? PaymentStatus.forfeited
          : PaymentStatus.paid;
    }
    return paidMinorOn(day) > 0 ? PaymentStatus.partPaid : PaymentStatus.unpaid;
  }

  /// Overdue as at the end of [day], with days late; null when not due
  /// yet, within grace, settled, written off or a draft. An invoice can be
  /// part paid and overdue at once.
  Overdue? overdueOn(CalendarDate day) {
    final payment = paymentStatusOn(day);
    if (payment != PaymentStatus.unpaid && payment != PaymentStatus.partPaid) {
      return null;
    }
    final due = dueOn;
    if (due == null || !day.isAfter(due.addDays(graceDays))) return null;
    return Overdue(due.daysUntil(day));
  }

  /// One label for [today], from [paymentStatusOn] and [overdueOn].
  InvoiceStatus statusOn(CalendarDate today) {
    if (overdueOn(today) != null) return InvoiceStatus.overdue;
    return switch (paymentStatusOn(today)) {
      PaymentStatus.draft => InvoiceStatus.draft,
      PaymentStatus.unpaid => InvoiceStatus.issued,
      PaymentStatus.partPaid => InvoiceStatus.partPaid,
      PaymentStatus.paid => InvoiceStatus.paid,
      PaymentStatus.forfeited => InvoiceStatus.forfeited,
    };
  }

  /// Whether to remind the client on [today].
  bool remindOn(CalendarDate today) => overdueOn(today) != null;

  /// The status an entry billed on this invoice inherits: every day on a
  /// part-paid invoice is Part paid (owner default 8; no per-day split).
  EntryPaymentStatus entryStatus() {
    if (outstandingMinor == 0 && issuedOn != null) {
      return badDebtMinor > 0
          ? EntryPaymentStatus.forfeited
          : EntryPaymentStatus.paid;
    }
    return paidMinor > 0
        ? EntryPaymentStatus.partPaid
        : EntryPaymentStatus.billed;
  }
}

/// An entry's status: from its invoice when billed, paid when settled
/// outside an invoice, unbilled otherwise. Billed entries are never marked
/// paid directly: only their invoice's payments change them.
EntryPaymentStatus entryPaymentStatus({
  InvoiceAccount? invoice,
  bool paidOutsideInvoice = false,
}) {
  if (invoice != null) return invoice.entryStatus();
  if (paidOutsideInvoice) return EntryPaymentStatus.paid;
  return EntryPaymentStatus.unbilled;
}
