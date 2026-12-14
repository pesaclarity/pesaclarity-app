import '../../money/amount_checks.dart';
import '../../time/calendar.dart';
import 'fx_choice.dart';

// Consulting billing core (doc 16). Pure domain: money is integer minor
// units, durations are whole minutes, days are exact fractions, and
// rounding to the minor unit happens once, half up, at the line.

int _gcd(int a, int b) => b == 0 ? a.abs() : _gcd(b, a % b);

/// An exact non-negative fraction, such as 22 days or half a day.
class Fraction {
  factory Fraction(int numerator, int denominator) {
    if (denominator <= 0) {
      throw ArgumentError.value(denominator, 'denominator', 'must be > 0');
    }
    final g = _gcd(numerator, denominator);
    return Fraction._(numerator ~/ g, denominator ~/ g);
  }

  const Fraction._(this.numerator, this.denominator);

  final int numerator;
  final int denominator;

  bool get isWhole => denominator == 1;

  @override
  bool operator ==(Object other) =>
      other is Fraction &&
      other.numerator == numerator &&
      other.denominator == denominator;

  @override
  int get hashCode => Object.hash(numerator, denominator);

  @override
  String toString() => isWhole ? '$numerator' : '$numerator/$denominator';
}

/// One piece of logged work. [minutes] is exact; nothing is rounded to
/// days until a line is priced.
class TimeEntry {
  TimeEntry({
    required this.id,
    required this.date,
    required int minutes,
    required this.task,
    this.billable = true,
  }) : minutes = positive(minutes, 'minutes');

  final int id;
  final CalendarDate date;
  final int minutes;
  final String task;
  final bool billable;
}

/// A day rate from [effectiveFrom]: [amountMinor] in [currency] for a
/// standard day of [minutesPerDay] (8 h = 480 by default).
class DayRate {
  DayRate({
    required int amountMinor,
    required String currency,
    required this.effectiveFrom,
    int minutesPerDay = 480,
  }) : amountMinor = notNegative(amountMinor, 'amountMinor'),
       currency = currencyCode(currency, 'currency'),
       minutesPerDay = positive(minutesPerDay, 'minutesPerDay');

  final int amountMinor;
  final String currency;
  final CalendarDate effectiveFrom;
  final int minutesPerDay;
}

/// Effective-dated rates for one engagement.
class RateSchedule {
  RateSchedule(Iterable<DayRate> rates)
    : _rates = [...rates]
        ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));

  final List<DayRate> _rates;

  /// The rate in force on [date]; StateError when none is.
  DayRate rateOn(CalendarDate date) {
    DayRate? found;
    for (final r in _rates) {
      if (!r.effectiveFrom.isAfter(date)) found = r;
    }
    if (found == null) throw StateError('No rate in force on $date');
    return found;
  }

  /// A later rate; earlier snapshots are unaffected.
  void add(DayRate rate) {
    _rates
      ..add(rate)
      ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
  }
}

/// A fee line: the entries it bills and the rate snapshot it used.
class FeeLine {
  FeeLine._(this.entryIds, this.minutes, this.rate);

  final List<int> entryIds;
  final int minutes;

  /// The rate as it was when the line was made (a snapshot).
  final DayRate rate;

  Fraction get days => Fraction(minutes, rate.minutesPerDay);

  /// Exact minutes × day rate ÷ minutes a day, rounded once.
  int get amountMinor =>
      mulDivRound(minutes, rate.amountMinor, rate.minutesPerDay);

  String get currency => rate.currency;
}

/// Fee lines for entries priced at their own stored rate snapshots (a
/// rate changed later never reprices them): one line per distinct rate,
/// in first-seen order. Non-billable entries are left out.
List<FeeLine> feeLinesFromSnapshots(Iterable<(TimeEntry, DayRate)> priced) {
  final groups =
      <(int, String, int, CalendarDate), (DayRate, List<TimeEntry>)>{};
  for (final (entry, rate) in priced) {
    if (!entry.billable) continue;
    final key = (
      rate.amountMinor,
      rate.currency,
      rate.minutesPerDay,
      rate.effectiveFrom,
    );
    (groups[key] ??= (rate, [])).$2.add(entry);
  }
  return [
    for (final (rate, es) in groups.values)
      FeeLine._(
        List.unmodifiable([for (final e in es) e.id]),
        es.fold(0, (s, e) => s + e.minutes),
        rate,
      ),
  ];
}

/// Remembers which entries were billed, so none is billed twice, and
/// which were settled outside an invoice.
class BillingRegister {
  final Map<int, int> _billedBy = {};
  final Set<int> _paidOutside = {};

  /// The invoice key an entry was billed on, or null.
  int? invoiceOf(int entryId) => _billedBy[entryId];

  bool isPaidOutside(int entryId) => _paidOutside.contains(entryId);

  /// Fee lines for [entries] under [schedule], one per rate in force,
  /// recorded against [invoiceKey]. Refuses (StateError) any entry already
  /// billed or settled outside an invoice, and non-billable entries are
  /// left out.
  List<FeeLine> bill({
    required int invoiceKey,
    required Iterable<TimeEntry> entries,
    required RateSchedule schedule,
  }) {
    final all = entries.toList();
    // Validated before any pricing or recording: an entry named twice in
    // one request would otherwise be billed twice.
    final seen = <int>{};
    final repeated = <int>{
      for (final e in all)
        if (!seen.add(e.id)) e.id,
    };
    if (repeated.isNotEmpty) throw DuplicateEntryError(repeated.toList());
    final billable = [
      for (final e in all)
        if (e.billable) e,
    ];
    for (final e in billable) {
      if (_billedBy.containsKey(e.id) || _paidOutside.contains(e.id)) {
        throw StateError('Entry ${e.id} is already billed or settled');
      }
    }
    final groups = <DayRate, List<TimeEntry>>{};
    for (final e in billable) {
      (groups[schedule.rateOn(e.date)] ??= []).add(e);
    }
    for (final e in billable) {
      _billedBy[e.id] = invoiceKey;
    }
    return [
      for (final MapEntry(key: rate, value: es) in groups.entries)
        FeeLine._(
          List.unmodifiable([for (final e in es) e.id]),
          es.fold(0, (s, e) => s + e.minutes),
          rate,
        ),
    ];
  }

  /// Records [entryIds] as paid outside an invoice (a receipt against the
  /// client), so they can never be billed later.
  /// The whole request is checked before anything is recorded.
  void payOutsideInvoice(Iterable<int> entryIds) {
    final ids = entryIds.toList();
    final seen = <int>{};
    final repeated = <int>{
      for (final id in ids)
        if (!seen.add(id)) id,
    };
    if (repeated.isNotEmpty) throw DuplicateEntryError(repeated.toList());
    for (final id in ids) {
      if (_billedBy.containsKey(id)) {
        throw StateError('Entry $id is billed; pay its invoice instead');
      }
      if (_paidOutside.contains(id)) {
        throw StateError('Entry $id is already paid outside an invoice');
      }
    }
    _paidOutside.addAll(ids);
  }
}

/// Where a reimbursement amount came from.
enum AmountSource {
  /// Given by the person (or the client's approval); never derived.
  supplied,
}

/// A supplier's invoice behind a reimbursement, in its own currency.
class SupplierCost {
  SupplierCost({
    required String supplier,
    required this.date,
    required int amountMinor,
    required String currency,
  }) : supplier = notBlank(supplier, 'supplier'),
       amountMinor = positive(amountMinor, 'amountMinor'),
       currency = currencyCode(currency, 'currency');

  final String supplier;
  final CalendarDate date;
  final int amountMinor;
  final String currency;
}

/// Approved reimbursable expenses billed as one line, with the supplier
/// costs it traces to. [amountMinor] is in the invoice currency and is
/// supplied, never converted by the app. Recoveries are not revenue.
class Reimbursement {
  Reimbursement({
    required int amountMinor,
    required String currency,
    required Iterable<SupplierCost> costs,
    this.source = AmountSource.supplied,
  }) : amountMinor = notNegative(amountMinor, 'amountMinor'),
       currency = currencyCode(currency, 'currency'),
       costs = List.unmodifiable(costs);

  final int amountMinor;
  final String currency;
  final List<SupplierCost> costs;
  final AmountSource source;

  /// The supplier costs added up per currency, for traceability.
  Map<String, int> get costTotals {
    final totals = <String, int>{};
    for (final c in costs) {
      totals[c.currency] = (totals[c.currency] ?? 0) + c.amountMinor;
    }
    return totals;
  }
}

/// A billing request that names the same entry more than once.
class DuplicateEntryError extends ArgumentError {
  DuplicateEntryError(this.entryIds)
    : super('Entries named more than once: ${entryIds.join(', ')}');

  final List<int> entryIds;
}

/// A missing exchange rate: an error, never substituted.
class MissingRateError extends StateError {
  MissingRateError(String from, String to, CalendarDate on)
    : super('No $from/$to rate for $on');
}

/// An exchange rate snapshot: 1 [from] = [rateMicros] / 1,000,000 [to],
/// from [source], on [date].
class FxSnapshot {
  FxSnapshot({
    required this.from,
    required this.to,
    required int rateMicros,
    required this.date,
    required this.source,
  }) : rateMicros = checkRateMicros(rateMicros) {
    checkCurrencyPair(from, to);
  }

  final String from;
  final String to;
  final int rateMicros;
  final CalendarDate date;
  final String source;

  int convert(int amountMinor) =>
      convertMinor(amountMinor, from, to, rateMicros);
}

/// Known rates. [snapshot] throws [MissingRateError] when it has none.
class FxRates {
  FxRates(Iterable<FxSnapshot> rates) : _rates = List.of(rates);

  final List<FxSnapshot> _rates;

  FxSnapshot snapshot(String from, String to, CalendarDate on) {
    for (final r in _rates) {
      if (r.from == from && r.to == to && r.date == on) return r;
    }
    throw MissingRateError(from, to, on);
  }
}

/// An invoice's figures in its own currency and, with a snapshot, in the
/// reference (statutory) currency, component by component.
class InvoiceFigures {
  InvoiceFigures({
    required Iterable<FeeLine> fees,
    Iterable<Reimbursement> reimbursements = const [],
    this.reference,
  }) : fees = List.unmodifiable(fees),
       reimbursements = List.unmodifiable(reimbursements) {
    final currencies = {
      for (final f in this.fees) f.currency,
      for (final r in this.reimbursements) r.currency,
    };
    if (currencies.length > 1) {
      throw ArgumentError('An invoice has one currency, got $currencies');
    }
    currency = currencies.isEmpty ? reference?.from ?? '' : currencies.first;
    if (reference != null && reference!.from != currency) {
      throw ArgumentError('The snapshot is not from $currency');
    }
  }

  final List<FeeLine> fees;
  final List<Reimbursement> reimbursements;
  late final String currency;

  /// The rate snapshot taken at issue; null for no reference currency.
  final FxSnapshot? reference;

  int get feesMinor => fees.fold(0, (s, f) => s + f.amountMinor);
  int get reimbursedMinor =>
      reimbursements.fold(0, (s, r) => s + r.amountMinor);
  int get totalMinor => feesMinor + reimbursedMinor;

  /// Professional revenue: fees only. Reimbursements are recoveries.
  int get revenueMinor => feesMinor;

  FxSnapshot get _ref =>
      reference ?? (throw StateError('No reference currency snapshot'));

  /// Each component converted at the snapshot, rounded per component; the
  /// total is the sum of the components.
  int get feesReferenceMinor => _ref.convert(feesMinor);
  int get reimbursedReferenceMinor => _ref.convert(reimbursedMinor);
  int get totalReferenceMinor => feesReferenceMinor + reimbursedReferenceMinor;
}

/// What an eTIMS document matches on an invoice.
enum EtimsMatch { professionalFees, reimbursements, total, none }

/// An eTIMS invoice issued outside the app and attached as evidence. It
/// never adds revenue.
class EtimsDocument {
  EtimsDocument({
    required String reference,
    required this.date,
    required int amountMinor,
    required String currency,
  }) : reference = notBlank(reference, 'reference'),
       amountMinor = positive(amountMinor, 'amountMinor'),
       currency = currencyCode(currency, 'currency');

  final String reference;
  final CalendarDate date;
  final int amountMinor;
  final String currency;

  /// Which component of [invoice] (in its reference currency) this
  /// document's amount equals.
  EtimsMatch reconcile(InvoiceFigures invoice) {
    if (currency != invoice._ref.to) return EtimsMatch.none;
    if (amountMinor == invoice.feesReferenceMinor) {
      return EtimsMatch.professionalFees;
    }
    if (amountMinor == invoice.reimbursedReferenceMinor) {
      return EtimsMatch.reimbursements;
    }
    if (amountMinor == invoice.totalReferenceMinor) return EtimsMatch.total;
    return EtimsMatch.none;
  }
}
