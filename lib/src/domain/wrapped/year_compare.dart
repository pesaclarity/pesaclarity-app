import '../time/calendar.dart';
import 'money_type.dart';
import 'year_figures.dart';

/// How far two years can be compared ([YearCompareCard.matchWith]).
enum YearMatch {
  /// Both cover the same dates, with enough records: everything is
  /// compared.
  figures,

  /// Only the spending personalities: the dates differ, or the friend's
  /// code is an older one with no dates.
  typeOnly,

  /// Nothing: one of the years has too few records
  /// ([YearCompareCard.enough]).
  none,
}

/// What "Annual comparison" swaps by QR code: the spending personality,
/// the year, the dates its records cover, whether it has enough records to
/// compare, and a few whole percents and a count, never an amount or a
/// name. Two years' figures are compared only when both have enough
/// records and cover exactly the same dates ([matchWith]).
class YearCompareCard {
  /// A card that carries its dates (a `pcyear3:` code). [firstDay] is the
  /// first day its records cover and [lastDay] the stretch's last day, each
  /// as the day of [year] (1 January is 1); [months] has bit `m - 1` set
  /// for each month `m` with covered days.
  const YearCompareCard({
    required this.type,
    required this.year,
    required int this.firstDay,
    required int this.lastDay,
    required this.months,
    required this.enough,
    required this.savingsPercent,
    required this.familyPercent,
    required this.billPercent,
    required this.weekendPercent,
    required this.cashPercent,
    required this.quietDays,
  }) : _undatedDays = null;

  /// A card read from an older `pcyear2:` code: the number of days its
  /// records cover, but not which. Only its spending personality is ever
  /// compared.
  const YearCompareCard.undated({
    required this.type,
    required this.year,
    required int days,
    required this.savingsPercent,
    required this.familyPercent,
    required this.billPercent,
    required this.weekendPercent,
    required this.cashPercent,
    required this.quietDays,
  }) : firstDay = null,
       lastDay = null,
       months = 0,
       enough = false,
       _undatedDays = days;

  /// The card for [year]'s [figures].
  factory YearCompareCard.of(int year, YearFigures figures) {
    int percent(double share) => (share * 100).round().clamp(0, 100);
    final p = figures.pattern;
    final coverage = figures.coverage;
    final jan1 = CalendarDate(year, 1, 1);
    final last = coverage.to.addDays(-1);
    final start = coverage.start ?? last;
    var months = 0, days = 0;
    for (var d = start; !d.isAfter(last); d = d.addDays(1)) {
      if (!coverage.covers(d)) continue;
      months |= 1 << (d.month - 1);
      days++;
    }
    return YearCompareCard(
      type: figures.moneyType.type,
      year: year,
      firstDay: jan1.daysUntil(start) + 1,
      lastDay: jan1.daysUntil(last) + 1,
      months: months,
      enough: days >= minCoveredDays && figures.hasPersonality,
      // Only a rate that reads as one: savings that went down, or beyond
      // the income recorded, are not compared.
      savingsPercent: switch (figures.savingsRatePercent) {
        final s? when s >= 0 && s <= 100 => s,
        _ => null,
      },
      familyPercent: percent(p.familyShare),
      billPercent: percent(p.billShare),
      weekendPercent: percent(p.weekendShare),
      cashPercent: percent(p.cashShare),
      quietDays: figures.noRecordedSpendDays.clamp(0, days),
    );
  }

  /// The least a year must have to be compared: 90 days its records cover
  /// and a spending personality (three months of spending,
  /// [YearFigures.hasPersonality]). Under that, a few weeks' shares would
  /// be set against a whole year's.
  static const minCoveredDays = 90;

  /// The start of every code this version makes.
  static const prefix = 'pcyear3:';

  /// The second version's prefix: its codes hold how many days their
  /// records cover but not which, so only the spending personality is
  /// compared ([undated]).
  static const undatedPrefix = 'pcyear2:';

  /// The first version's prefix: its codes hold no period, so they are
  /// never compared.
  static const olderPrefix = 'pcyear1:';

  final MoneyType type;
  final int year;

  /// The first day the records cover, as the day of [year]; null on a card
  /// from an older code.
  final int? firstDay;

  /// The stretch's last day, as the day of [year]; null on a card from an
  /// older code.
  final int? lastDay;

  /// The months with covered days: bit `m - 1` for month `m`.
  final int months;

  /// Whether the year has enough records to compare ([minCoveredDays]).
  /// Never on a card from an older code, which does not say.
  final bool enough;

  final int? _undatedDays;

  /// Of income, the part put into savings; null with no income.
  final int? savingsPercent;
  final int familyPercent;
  final int billPercent;
  final int weekendPercent;
  final int cashPercent;

  /// Days with no recorded spending.
  final int quietDays;

  /// Whether the card says which dates it covers: not one from a
  /// `pcyear2:` code.
  bool get hasDates => firstDay != null && lastDay != null;

  /// The first day the records cover; null on a card from an older code.
  CalendarDate? get from => _dayOf(firstDay);

  /// The stretch's last day; null on a card from an older code.
  CalendarDate? get to => _dayOf(lastDay);

  CalendarDate? _dayOf(int? n) =>
      n == null ? null : CalendarDate(year, 1, 1).addDays(n - 1);

  /// Days of the year its records cover: from [firstDay] to [lastDay], in
  /// the [months] set.
  int get days =>
      _undatedDays ?? _coveredDays(year, firstDay!, lastDay!, months);

  /// How far this year and [other] can be compared: nothing when either
  /// has too few records; the spending personality alone when [other] is
  /// an older code with no dates, or the two cover different dates; all
  /// the figures only when both cover exactly the same dates (HX-62): the
  /// same year, first and last day, and months.
  YearMatch matchWith(YearCompareCard other) {
    if (!enough) return YearMatch.none;
    if (!other.hasDates) return YearMatch.typeOnly;
    if (!other.enough) return YearMatch.none;
    return other.year == year &&
            other.firstDay == firstDay &&
            other.lastDay == lastDay &&
            other.months == months
        ? YearMatch.figures
        : YearMatch.typeOnly;
  }

  /// Whether the two years' figures are compared ([matchWith]).
  bool comparableWith(YearCompareCard other) =>
      matchWith(other) == YearMatch.figures;

  /// The QR code's text, e.g. `pcyear3:provider.2026.1.339.1fff.32.5.20.45.10.58`:
  /// type, year, first and last day, the months covered in hex with bit 12
  /// set when there are enough records, then savings (`-` with no income),
  /// family, bills, weekends, cash and quiet days. At most 64 characters.
  /// A card from an older code gives that code back.
  String encode() {
    final saved = savingsPercent?.toString() ?? '-';
    final shares = [familyPercent, billPercent, weekendPercent, cashPercent];
    if (!hasDates) {
      return '$undatedPrefix'
          '${[type.name, year, days, saved, ...shares, quietDays].join('.')}';
    }
    final flags = (months | (enough ? _enoughBit : 0)).toRadixString(16);
    return '$prefix'
        '${[type.name, year, firstDay, lastDay, flags, saved, ...shares, quietDays].join('.')}';
  }

  /// The card in [text], or null when it is not one this version reads:
  /// another prefix, the wrong number of parts, an unknown type, a number
  /// out of range or dates that do not hold together. A `pcyear2:` code
  /// reads as an [undated] card.
  static YearCompareCard? decode(String? text) {
    if (text == null) return null;
    final t = text.trim();
    if (t.length > 64) return null;
    if (t.startsWith(prefix)) return _decodeDated(t.substring(prefix.length));
    if (t.startsWith(undatedPrefix)) {
      return _decodeUndated(t.substring(undatedPrefix.length));
    }
    return null;
  }

  static YearCompareCard? _decodeDated(String body) {
    final parts = body.split('.');
    if (parts.length != 11) return null;
    final type = _typeOf(parts[0]);
    final year = _number(parts[1], 9999, digits: 4);
    if (type == null || year == null || year < 2000) return null;
    final yearDays = CalendarDate(
      year,
      1,
      1,
    ).daysUntil(CalendarDate(year + 1, 1, 1));
    final first = _number(parts[2], yearDays);
    final last = _number(parts[3], yearDays);
    final flags = RegExp(r'^[0-9a-f]{1,4}$').hasMatch(parts[4])
        ? int.parse(parts[4], radix: 16)
        : null;
    final saved = parts[5] == '-' ? -1 : _number(parts[5], 100);
    final shares = [for (final s in parts.sublist(6, 10)) _number(s, 100)];
    final quiet = _number(parts[10], 366);
    if (first == null ||
        last == null ||
        first < 1 ||
        first > last ||
        flags == null ||
        flags > (_enoughBit | 0xfff) ||
        saved == null ||
        quiet == null ||
        shares.contains(null)) {
      return null;
    }
    final months = flags & 0xfff;
    final enough = (flags & _enoughBit) != 0;
    // Months outside the first and last day's cannot be covered.
    final jan1 = CalendarDate(year, 1, 1);
    final firstMonth = jan1.addDays(first - 1).month;
    final lastMonth = jan1.addDays(last - 1).month;
    for (var m = 1; m <= 12; m++) {
      if ((months & (1 << (m - 1))) != 0 && (m < firstMonth || m > lastMonth)) {
        return null;
      }
    }
    final days = _coveredDays(year, first, last, months);
    if (quiet > days || (enough && days < minCoveredDays)) return null;
    return YearCompareCard(
      type: type,
      year: year,
      firstDay: first,
      lastDay: last,
      months: months,
      enough: enough,
      savingsPercent: saved < 0 ? null : saved,
      familyPercent: shares[0]!,
      billPercent: shares[1]!,
      weekendPercent: shares[2]!,
      cashPercent: shares[3]!,
      quietDays: quiet,
    );
  }

  static YearCompareCard? _decodeUndated(String body) {
    final parts = body.split('.');
    if (parts.length != 9) return null;
    final type = _typeOf(parts[0]);
    final year = _number(parts[1], 9999, digits: 4);
    final days = _number(parts[2], 366);
    final saved = parts[3] == '-' ? -1 : _number(parts[3], 100);
    final shares = [for (final s in parts.sublist(4, 8)) _number(s, 100)];
    final quiet = _number(parts[8], 366);
    if (type == null ||
        year == null ||
        year < 2000 ||
        days == null ||
        saved == null ||
        quiet == null ||
        quiet > days ||
        shares.contains(null)) {
      return null;
    }
    return YearCompareCard.undated(
      type: type,
      year: year,
      days: days,
      savingsPercent: saved < 0 ? null : saved,
      familyPercent: shares[0]!,
      billPercent: shares[1]!,
      weekendPercent: shares[2]!,
      cashPercent: shares[3]!,
      quietDays: quiet,
    );
  }

  /// Whether [text] is a code from the first version, which holds no
  /// period and so is never compared.
  static bool isOlder(String? text) =>
      text?.trim().startsWith(olderPrefix) ?? false;

  @override
  bool operator ==(Object other) =>
      other is YearCompareCard && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// The bit of a code's months field that says the year has enough records.
const _enoughBit = 0x1000;

MoneyType? _typeOf(String name) =>
    MoneyType.values.where((m) => m.name == name).firstOrNull;

int? _number(String s, int max, {int digits = 3}) {
  if (!RegExp('^\\d{1,$digits}\$').hasMatch(s)) return null;
  final n = int.parse(s);
  return n <= max ? n : null;
}

/// Days from day [first] to day [last] of [year] that fall in [months].
int _coveredDays(int year, int first, int last, int months) {
  final jan1 = CalendarDate(year, 1, 1);
  var n = 0;
  for (var i = first; i <= last; i++) {
    if ((months & (1 << (jan1.addDays(i - 1).month - 1))) != 0) n++;
  }
  return n;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _dates(YearCompareCard c) {
  String day(CalendarDate d) => '${d.day} ${_months[d.month - 1]}';
  return '${day(c.from!)} to ${day(c.to!)}';
}

/// Why nothing at all is compared ([YearMatch.none]); null when something
/// is.
String? compareRefusal(YearCompareCard mine, YearCompareCard theirs) {
  if (mine.matchWith(theirs) != YearMatch.none) return null;
  const needs =
      'It takes at least ${YearCompareCard.minCoveredDays} days of records '
      'and three months of spending.';
  return !mine.enough
      ? 'Your ${mine.year} records are too few to compare. $needs'
      : "Your friend's records are too few to compare. $needs";
}

/// Two to three lines on what [mine] and [theirs] have in common and where
/// they differ, in words and whole percents only. Years that cover
/// different dates, or a friend's code with no dates, compare only their
/// spending personalities; a year with too few records compares nothing
/// ([compareRefusal]).
List<String> compareLines(YearCompareCard mine, YearCompareCard theirs) {
  final match = mine.matchWith(theirs);
  if (match == YearMatch.none) return [compareRefusal(mine, theirs)!];
  final lines = <String>[];
  if (mine.type == theirs.type) {
    lines.add('You are both ${mine.type.label}.');
  }
  if (match == YearMatch.typeOnly) {
    lines.add(
      !theirs.hasDates
          ? "Your friend's code has no dates, so the figures can't be "
                'matched. Only spending personalities are compared.'
          : mine.year != theirs.year
          ? 'Your friend\'s code is for ${theirs.year}, yours for '
                '${mine.year}, so nothing else is compared.'
          : mine.firstDay != theirs.firstDay || mine.lastDay != theirs.lastDay
          ? 'Your records cover ${_dates(mine)} and your friend\'s '
                '${_dates(theirs)}, so nothing else is compared.'
          : "Your records and your friend's cover different months, so "
                'nothing else is compared.',
    );
    return lines;
  }
  if ((mine.savingsPercent, theirs.savingsPercent) case (final a?, final b?)) {
    lines.add(
      (a - b).abs() <= 5
          ? 'You both saved about ${((a + b) / 2).round()}% of income.'
          : a > b
          ? 'You saved $a% of income, your friend $b%.'
          : 'Your friend saved $b% of income, you $a%.',
    );
  }
  final shares = [
    ('weekends', mine.weekendPercent, theirs.weekendPercent),
    ('family', mine.familyPercent, theirs.familyPercent),
    ('bills', mine.billPercent, theirs.billPercent),
    ('cash', mine.cashPercent, theirs.cashPercent),
  ]..sort((x, y) => (y.$2 - y.$3).abs().compareTo((x.$2 - x.$3).abs()));
  final (what, a, b) = shares.first;
  if ((a - b).abs() >= 10) {
    lines.add(
      a > b
          ? 'More of your spending went on $what: $a% against $b%.'
          : 'More of your friend\'s spending went on $what: $b% against $a%.',
    );
  } else {
    lines.add('You spend alike on $what: $a% and $b%.');
  }
  if (lines.length < 3) {
    final (x, y) = (mine.quietDays, theirs.quietDays);
    lines.add(
      (x - y).abs() <= 7
          ? 'You both had about ${((x + y) / 2).round()} days with no '
                'recorded spending.'
          : 'Days with no recorded spending: you $x, your friend $y.',
    );
  }
  return lines.take(3).toList();
}
