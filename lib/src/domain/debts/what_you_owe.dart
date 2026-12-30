import '../enums.dart';

/// What a line of [WhatYouOwe] is.
enum OwedKind { debt, fuliza, borrowed }

/// One part of what is owed, in the base currency.
class OwedLine {
  const OwedLine({
    required this.kind,
    required this.name,
    required this.minor,
    this.debtId,
    this.accountId,
  });

  final OwedKind kind;
  final String name;

  /// In the figure's currency; a debt in another currency at today's rate.
  final int minor;
  final int? debtId;

  /// The M-Pesa account a Fuliza line is owed on.
  final int? accountId;
}

/// "What you owe", the one figure Debts, Goals and Ask show (Phase 1,
/// NW-4): every debt in Debts, Fuliza owed on each M-Pesa line, and the
/// borrowed money no debt holds (NW-1), added up. The lines add up to
/// [totalMinor] exactly; a currency with no rate is left out and named in
/// [leftOutCurrencies], never counted as base units.
class WhatYouOwe {
  const WhatYouOwe({required this.lines, this.leftOutCurrencies = const {}});

  final List<OwedLine> lines;
  final Set<String> leftOutCurrencies;

  int get totalMinor => lines.fold(0, (sum, l) => sum + l.minor);

  bool get isComplete => leftOutCurrencies.isEmpty;
}

/// A debt as [WhatYouOwe] reads it.
typedef OwedDebt = ({
  int id,
  String lender,
  DebtType type,
  int balanceMinor,
  String currency,
  int? accountId,
});

/// The debt lines of [WhatYouOwe] in [base]: those in [base] as they are;
/// those in another currency at [convert]'s rate for their currency's
/// total, shared out so they add up to it. A currency [convert] has no rate
/// for goes in [leftOut]. A debt linked to an account is left out: the
/// account counts it (NW-2, NW-3).
List<OwedLine> owedDebtLines(
  Iterable<OwedDebt> debts, {
  required String base,
  required int? Function(int minor, String currency) convert,
  Set<String>? leftOut,
}) {
  final out = <OwedLine>[];
  final byCurrency = <String, List<OwedDebt>>{};
  for (final d in debts) {
    if (d.balanceMinor <= 0 || d.accountId != null) continue;
    if (d.currency != base) {
      (byCurrency[d.currency] ??= []).add(d);
      continue;
    }
    out.add(_line(d, d.balanceMinor));
  }
  for (final MapEntry(key: c, value: own) in byCurrency.entries) {
    final total = convert(own.fold(0, (s, d) => s + d.balanceMinor), c);
    if (total == null) {
      leftOut?.add(c);
      continue;
    }
    var left = total;
    for (final (i, d) in own.indexed) {
      final minor = i == own.length - 1 ? left : convert(d.balanceMinor, c)!;
      left -= minor;
      out.add(_line(d, minor));
    }
  }
  return out;
}

OwedLine _line(OwedDebt d, int minor) =>
    OwedLine(kind: OwedKind.debt, name: d.lender, minor: minor, debtId: d.id);
