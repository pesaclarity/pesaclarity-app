import 'money_type.dart';
import 'year_figures.dart';

/// What "Compare with a friend" swaps by QR code: the spending personality,
/// the year and how many days its records cover, and a few whole percents
/// and a count, never an amount or a name. Two years are compared only
/// when they cover the same number of days ([comparableWith]).
class YearCompareCard {
  const YearCompareCard({
    required this.type,
    required this.year,
    required this.days,
    required this.savingsPercent,
    required this.familyPercent,
    required this.billPercent,
    required this.weekendPercent,
    required this.cashPercent,
    required this.quietDays,
  });

  /// The card for [year]'s [figures].
  factory YearCompareCard.of(int year, YearFigures figures) {
    int percent(double share) => (share * 100).round().clamp(0, 100);
    final p = figures.pattern;
    final days = figures.coverage.coveredDays.clamp(0, 366);
    return YearCompareCard(
      type: figures.moneyType.type,
      year: year,
      days: days,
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

  /// The start of every code, with its version: a later version gets a
  /// new prefix, and this one reads only its own.
  static const prefix = 'pcyear2:';

  /// The first version's prefix: its codes hold no period, so they are
  /// never compared.
  static const olderPrefix = 'pcyear1:';

  final MoneyType type;
  final int year;

  /// Days of the year its records cover.
  final int days;

  /// Of income, the part put into savings; null with no income.
  final int? savingsPercent;
  final int familyPercent;
  final int billPercent;
  final int weekendPercent;
  final int cashPercent;

  /// Days with no recorded spending.
  final int quietDays;

  /// Whether the two years cover the same stretch: the same year, and
  /// exactly as many covered days (HX-62). A day apart is not the same
  /// stretch.
  bool comparableWith(YearCompareCard other) =>
      other.year == year && other.days == days;

  /// The QR code's text, e.g. `pcyear2:provider.2026.339.12.30.18.41.9.44`.
  /// A year with no income has `-` for savings.
  String encode() =>
      '$prefix${[type.name, year, days, savingsPercent?.toString() ?? '-', familyPercent, billPercent, weekendPercent, cashPercent, quietDays].join('.')}';

  /// The card in [text], or null when it is not one this version reads:
  /// another prefix, the wrong number of parts, an unknown type or a
  /// number out of range.
  static YearCompareCard? decode(String? text) {
    if (text == null) return null;
    final t = text.trim();
    if (t.length > 64 || !t.startsWith(prefix)) return null;
    final parts = t.substring(prefix.length).split('.');
    if (parts.length != 9) return null;
    final type = MoneyType.values.where((m) => m.name == parts[0]).firstOrNull;
    int? number(String s, int max, {int digits = 3}) {
      if (!RegExp('^\\d{1,$digits}\$').hasMatch(s)) return null;
      final n = int.parse(s);
      return n <= max ? n : null;
    }

    final year = number(parts[1], 9999, digits: 4);
    final days = number(parts[2], 366);
    final saved = parts[3] == '-' ? -1 : number(parts[3], 100);
    final shares = [for (final s in parts.sublist(4, 8)) number(s, 100)];
    final quiet = number(parts[8], 366);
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
    return YearCompareCard(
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

/// Two to three lines on what [mine] and [theirs] have in common and where
/// they differ, in words and whole percents only. Years that cover
/// different stretches compare only their spending personalities.
List<String> compareLines(YearCompareCard mine, YearCompareCard theirs) {
  final lines = <String>[];
  if (mine.type == theirs.type) {
    lines.add('You are both ${mine.type.label}.');
  }
  if (!mine.comparableWith(theirs)) {
    lines.add(
      mine.year != theirs.year
          ? 'Your friend\'s code is for ${theirs.year}, yours for '
                '${mine.year}, so nothing else is compared.'
          : 'Your records cover ${mine.days} days and your friend\'s '
                '${theirs.days}, so nothing else is compared.',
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
