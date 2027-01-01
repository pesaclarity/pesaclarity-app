import 'book_account.dart';
import 'books.dart';
import 'business_report.dart';

/// Expense names Business Home lists under Expenses.
const businessMonthTopExpenses = 3;

/// A business's month as Business Home shows it (HX-38, HX-39): revenue,
/// cost of sales, expenses and profit, all from the books' profit and loss
/// (on accrual: counted when sold or invoiced), so they add up to the
/// profit exactly; and beside them, on its own, the cash that came in and
/// what customers still owe on the books.
class BusinessMonth {
  const BusinessMonth({
    required this.revenueMinor,
    required this.costOfSalesMinor,
    required this.expensesMinor,
    required this.cashReceivedMinor,
    required this.owedToYouMinor,
    this.topExpenses = const [],
  });

  /// [pnl]'s lines: income is revenue, cost of stock sold is cost of
  /// sales, and every other cost is an expense.
  factory BusinessMonth.of(
    ProfitAndLoss pnl, {
    required int cashReceivedMinor,
    required int owedToYouMinor,
  }) {
    var costOfSales = 0;
    var expenses = 0;
    final named = <PnlLine>[];
    for (final line in pnl.costs) {
      if (line.kind == BookAccountKind.costOfSales) {
        costOfSales += line.amountMinor;
      } else {
        expenses += line.amountMinor;
        if (line.amountMinor > 0) named.add(line);
      }
    }
    named.sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
    return BusinessMonth(
      revenueMinor: pnl.incomeMinor,
      costOfSalesMinor: costOfSales,
      expensesMinor: expenses,
      cashReceivedMinor: cashReceivedMinor,
      owedToYouMinor: owedToYouMinor,
      topExpenses: [
        for (final l in named.take(businessMonthTopExpenses)) l.name,
      ],
    );
  }

  /// Income on the books in the period: counted when sold or invoiced.
  final int revenueMinor;

  /// What the stock sold cost.
  final int costOfSalesMinor;

  /// Every other cost on the books in the period.
  final int expensesMinor;

  /// The largest expenses' names, largest first.
  final List<String> topExpenses;

  /// Money that actually came in for sales in the period (see
  /// [cashReceived]); not part of the profit.
  final int cashReceivedMinor;

  /// What customers owe on the books now: unpaid invoices and sales on
  /// credit.
  final int owedToYouMinor;

  /// Revenue less cost of sales and expenses: the books' profit.
  int get profitMinor => revenueMinor - costOfSalesMinor - expensesMinor;
}

/// Money that came into the business's money accounts from customers in
/// `[from, to)`: the part of each entry's money in that income or Owed to
/// you (a customer paying what they owed) gives. Money put in by the
/// owner, borrowed or moved between the business's own accounts is not
/// money received for sales.
int cashReceived(
  Books books, {
  required DateTime from,
  required DateTime to,
  required String currency,
}) {
  var total = 0;
  for (final e in books.entries) {
    if (e.currency != currency || e.at.isBefore(from) || !e.at.isBefore(to)) {
      continue;
    }
    var moneyIn = 0;
    var fromCustomers = 0;
    for (final l in e.lines) {
      final kind = l.account.kind;
      if ((kind == BookAccountKind.money ||
              kind == BookAccountKind.ownersAccount) &&
          l.amountMinor > 0) {
        moneyIn += l.amountMinor;
      }
      if ((l.account.accountClass == BookAccountClass.income ||
              kind == BookAccountKind.owedToYou) &&
          l.amountMinor < 0) {
        fromCustomers -= l.amountMinor;
      }
    }
    total += moneyIn < fromCustomers ? moneyIn : fromCustomers;
  }
  return total;
}
