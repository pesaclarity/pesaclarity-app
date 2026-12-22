import '../../core/money/money.dart';
import '../debts/debt.dart';
import '../enums.dart';

/// How far the user has come on one debt.
class DebtLine {
  const DebtLine(this.debt, this.originalMinor);

  final Debt debt;

  /// What was owed at the start, or what is owed now if that is more.
  final int originalMinor;

  int get paidMinor => originalMinor - debt.balanceMinor;

  bool get isCleared => debt.balanceMinor == 0;

  /// Paid over original, from 0 to 1.
  double get paidFraction => originalMinor == 0 ? 1 : paidMinor / originalMinor;
}

/// Progress across every debt, for the debt-free card on Goals.
class DebtProgress {
  const DebtProgress._(this.lines);

  /// [startingBalances] maps a debt id to what was first owed on it.
  factory DebtProgress.of(
    Iterable<Debt> debts,
    Map<int, int> startingBalances,
  ) => DebtProgress._([
    for (final debt in debts)
      DebtLine(debt, _atLeast(startingBalances[debt.id], debt.balanceMinor)),
  ]);

  /// Every debt, in the order given.
  final List<DebtLine> lines;

  /// The debts with something still owed.
  List<DebtLine> get open => [
    for (final line in lines)
      if (!line.isCleared) line,
  ];

  int get count => lines.length;

  int get clearedCount => lines.where((l) => l.isCleared).length;

  /// The debts in the base currency ([BaseCurrency.code]).
  Iterable<DebtLine> get _inBase =>
      lines.where((l) => l.debt.currency == BaseCurrency.code);

  /// What is owed on the debts in the base currency. Debts in another
  /// currency are in [remainingElsewhere], never added as base units
  /// (audit E12).
  int get remainingMinor =>
      _inBase.fold(0, (sum, l) => sum + l.debt.balanceMinor);

  /// What is owed on debts in other currencies than the base, by currency.
  Map<String, int> get remainingElsewhere {
    final out = <String, int>{};
    for (final l in lines) {
      final currency = l.debt.currency;
      if (currency == BaseCurrency.code || l.debt.balanceMinor == 0) continue;
      out[currency] = (out[currency] ?? 0) + l.debt.balanceMinor;
    }
    return out;
  }

  /// Whether every debt, in any currency, is cleared.
  bool get allCleared => lines.every((l) => l.isCleared);

  /// What the debts registered as Fuliza say is owed: the same debt M-Pesa
  /// holds when its messages are read, so net worth counts it once (D11).
  int get fulizaMinor => _inBase
      .where((l) => l.debt.type == DebtType.fuliza)
      .fold(0, (sum, l) => sum + l.debt.balanceMinor);

  /// What was first owed on the debts in the base currency.
  int get originalMinor => _inBase.fold(0, (sum, l) => sum + l.originalMinor);

  /// Paid over original across the debts in the base currency, from 0 to 1.
  double get paidFraction {
    final original = originalMinor;
    return original == 0 ? 1 : (original - remainingMinor) / original;
  }
}

int _atLeast(int? starting, int now) =>
    starting == null || starting < now ? now : starting;
