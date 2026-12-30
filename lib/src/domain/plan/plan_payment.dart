import 'dart:typed_data';

import '../time/calendar.dart';
import 'bill_placements.dart';

/// Where a plan item marked paid without a transaction stands (mockup 17).
enum PlanPaymentStatus {
  /// Marked paid; the app still looks for the message or statement line.
  waiting,

  /// A real transaction was found for it: that transaction counts, this
  /// does not.
  matched,

  /// The person said no message will ever come; the app stops looking.
  final_;

  /// As the `plan_payments.status` column keeps it.
  String get stored => this == final_ ? 'final' : name;

  static PlanPaymentStatus of(String stored) =>
      stored == 'final' ? final_ : PlanPaymentStatus.values.byName(stored);
}

/// How far from the day marked paid a transaction may be to be the same
/// payment.
const planMatchDays = 3;

/// What a pasted confirmation message says, for the person to check. Any
/// part it cannot read is null; nothing is guessed.
class PastedConfirmation {
  const PastedConfirmation({this.amountMinor, this.date, this.reference});

  /// Reads [text] such as "TLA4XZ91QK Confirmed. Ksh32,000.00 sent to J.
  /// MWANGI on 1/12/26 at 9:15 AM". Amounts in minor units (2 digits).
  factory PastedConfirmation.read(String text) {
    final amount = RegExp(
      r'(?:Ksh|KES|KSh)\s?([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    int? minor;
    if (amount != null) {
      final parts = amount.group(1)!.replaceAll(',', '').split('.');
      final cents = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
      minor = int.parse(parts[0]) * 100 + int.parse(cents);
    }
    final day = RegExp(r'\b(\d{1,2})/(\d{1,2})/(\d{2}|\d{4})\b')
        .firstMatch(text);
    CalendarDate? date;
    if (day != null) {
      final y = int.parse(day.group(3)!);
      final d = int.parse(day.group(1)!);
      final m = int.parse(day.group(2)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        date = CalendarDate(y < 100 ? 2000 + y : y, m, d);
      }
    }
    final code = RegExp(r'\b([A-Z0-9]{10})\b').firstMatch(text);
    final reference = code != null && RegExp('[A-Z]').hasMatch(code.group(1)!)
        ? code.group(1)
        : null;
    return PastedConfirmation(
      amountMinor: minor,
      date: date,
      reference: reference,
    );
  }

  final int? amountMinor;
  final CalendarDate? date;
  final String? reference;

  bool get isEmpty => amountMinor == null && date == null && reference == null;
}

/// A photo or PDF kept as a payment's one proof (mockup 22).
typedef ProofFile = ({String name, String mimeType, Uint8List bytes});

/// A bill marked paid with no transaction matched to it yet: what it adds
/// to its category, and the day it was paid.
class MarkedPaidBill {
  const MarkedPaidBill({
    required this.categoryId,
    required this.paidOn,
    required this.amountMinor,
    this.bill,
  });

  final int? categoryId;
  final CalendarDate paidOn;
  final int amountMinor;

  /// The bill it was marked on, which it pays and no other (SB-6c).
  final BillRef? bill;
}

/// Bills marked paid that count now, and the transactions held out of the
/// categories meanwhile (DB-20): one the app only guessed is a bill's
/// payment, whose "same payment?" question is still open. While it is
/// open the mark counts and the guess does not, so the payment counts
/// once. Yes matches the guess to the mark, which then stops counting;
/// No lets the guess count as any other payment.
class BillsMarkedPaid {
  const BillsMarkedPaid({
    this.bills = const [],
    this.heldOut = const {},
    this.placed = BillPlacements.none,
  });

  /// Payments placed on bills, and transactions matched to a mark, each
  /// on its bill (Phase 1, S3).
  final BillPlacements placed;

  /// [placed] with [bills], each mark on its own bill.
  BillPlacements get placements => placed.withMarks(bills);

  final List<MarkedPaidBill> bills;

  /// Transaction ids left out of every category actual while open.
  final Set<int> heldOut;

  /// What [bills] add to each category ([markedPaidTotals]).
  Map<int?, int> get byCategory => markedPaidTotals(bills);
}

/// What [bills] add to each category, counting only those paid on or before
/// [upTo] when it is given.
Map<int?, int> markedPaidTotals(
  Iterable<MarkedPaidBill> bills, {
  CalendarDate? upTo,
}) {
  final out = <int?, int>{};
  for (final b in bills) {
    if (upTo != null && b.paidOn.isAfter(upTo)) continue;
    out[b.categoryId] = (out[b.categoryId] ?? 0) + b.amountMinor;
  }
  return out;
}
