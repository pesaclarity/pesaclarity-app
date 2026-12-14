import '../../time/calendar.dart';

/// An invoice's payment status. Derived from the invoice's dates,
/// allocations and write-offs; never stored as a manual flag (doc 16).
enum InvoiceStatus { draft, issued, partPaid, paid, overdue, forfeited }

/// A time entry's payment status, inherited from its invoice.
enum EntryPaymentStatus { unbilled, billed, partPaid, paid, forfeited }

/// Money applied to an invoice on a day.
class Allocation {
  const Allocation({required this.on, required this.amountMinor})
    : assert(amountMinor > 0, 'an allocation is positive');

  final CalendarDate on;
  final int amountMinor;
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
}

/// One invoice's receivable: what was invoiced, what was paid and what was
/// written off. Revenue is never changed by payment or write-off.
class InvoiceAccount {
  InvoiceAccount({required this.totalMinor, this.issuedOn, this.dueOn})
    : assert(totalMinor >= 0, 'a total is not negative');

  final int totalMinor;
  final CalendarDate? issuedOn;
  final CalendarDate? dueOn;
  final List<Allocation> _allocations = [];
  final List<WriteOff> _writeOffs = [];

  List<Allocation> get allocations => List.unmodifiable(_allocations);
  List<WriteOff> get writeOffs => List.unmodifiable(_writeOffs);

  int get paidMinor => _allocations.fold(0, (s, a) => s + a.amountMinor);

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
    if (issuedOn == null) throw StateError('A draft cannot be paid');
    if (allocation.amountMinor > outstandingMinor) {
      throw StateError('More than is outstanding');
    }
    _allocations.add(allocation);
  }

  /// Writes off what is still outstanding, or [amountMinor] of it, with a
  /// reason. The receivable is cleared; revenue stays as invoiced.
  WriteOff forfeit({
    required CalendarDate on,
    required String reason,
    int? amountMinor,
  }) {
    final clean = reason.trim();
    if (clean.isEmpty) throw ArgumentError.value(reason, 'reason');
    final amount = amountMinor ?? outstandingMinor;
    if (amount <= 0 || amount > outstandingMinor) {
      throw StateError('Nothing, or more than is outstanding, to write off');
    }
    final w = WriteOff._(on, amount, clean);
    _writeOffs.add(w);
    return w;
  }

  /// Reverses [writeOff]: the receivable comes back; the record stays.
  void reverse(WriteOff writeOff, {required CalendarDate on, String? reason}) {
    if (!_writeOffs.contains(writeOff) || !writeOff.isActive) {
      throw StateError('Not an active write-off of this invoice');
    }
    writeOff
      ..reversedOn = on
      ..reversalReason = reason;
  }

  /// The status on [today]. Overdue is derived from [dueOn]; overdue
  /// reminders stop once forfeited.
  InvoiceStatus statusOn(CalendarDate today) {
    if (issuedOn == null) return InvoiceStatus.draft;
    if (outstandingMinor == 0) {
      return badDebtMinor > 0 ? InvoiceStatus.forfeited : InvoiceStatus.paid;
    }
    final due = dueOn;
    if (due != null && today.isAfter(due)) return InvoiceStatus.overdue;
    return paidMinor > 0 ? InvoiceStatus.partPaid : InvoiceStatus.issued;
  }

  /// Whether to remind the client on [today].
  bool remindOn(CalendarDate today) => statusOn(today) == InvoiceStatus.overdue;

  /// The status an entry billed on this invoice inherits.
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
