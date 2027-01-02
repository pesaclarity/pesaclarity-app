import '../../core/money/money.dart';
import '../books/journal_balances.dart';
import '../enums.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import '../time/calendar.dart';
import 'bill_placements.dart';
import 'plan_inputs.dart';

/// Where a plan line came from.
enum PlanLineSource { recurring, oneOff, arrears }

/// One planned amount in a month: a recurring due date, a one-off or an
/// arrear carried forward.
class PlanLine {
  const PlanLine({
    required this.source,
    required this.sourceId,
    required this.name,
    required this.amountMinor,
    this.categoryId,
    this.dueDate,
    this.isMarkedPaid = false,
    this.billName,
    this.isAbout = false,
    this.colour,
  });

  /// For a recurring bill, its colour on the bills calendar as a palette
  /// key; null for the default.
  final String? colour;

  /// For one part of a bill with parts, the bill's name, such as House;
  /// the line's [name] is the part's.
  final String? billName;

  /// Whether this part plans for about its recent average.
  final bool isAbout;

  final PlanLineSource source;

  /// The recurring bill or budget item id; null for unsaved items.
  final int? sourceId;
  final String name;
  final int? categoryId;
  final int amountMinor;

  /// Null for one-offs and arrears, which are due any time in the month.
  final CalendarDate? dueDate;
  final bool isMarkedPaid;
}

/// The plan for one month: recurring bills plus that month's one-offs and
/// carried-forward arrears.
class MonthPlan {
  const MonthPlan({
    required this.month,
    required this.lines,
    required this.categories,
    this.moved = const {},
    this.moves = const [],
    this.parts = const [],
    this.archives = const [],
    this.rollovers = const {},
  });

  /// Builds [month]'s plan. Budget items for other months are ignored.
  factory MonthPlan.build({
    required YearMonth month,
    required Iterable<RecurringBill> recurring,
    required Iterable<BudgetItem> items,
    required Iterable<PlanCategory> categories,
    Iterable<BudgetMove> moves = const [],
    Iterable<BudgetPart> parts = const [],
    Iterable<BudgetArchive> archives = const [],
    Iterable<int> rollovers = const [],
  }) {
    final byId = {for (final c in categories) c.id: c};
    bool dayToDay(int id) {
      final c = byId[id];
      return c != null && c.type == CategoryType.expense && c.isDailySpending;
    }

    // Archived day-to-day budgets plan nothing from their month on; their
    // lines are kept for a restore. Bills are never archived.
    final away = [
      for (final a in archives)
        if (a.fromMonth.compareTo(month) <= 0 && dayToDay(a.categoryId)) a,
    ];
    final archived = {for (final a in away) a.categoryId};
    final all = <PlanLine>[
      for (final bill in recurring)
        for (final due in bill.dueDatesIn(month))
          if (bill.parts.isNotEmpty)
            for (final part in bill.parts)
              PlanLine(
                source: PlanLineSource.recurring,
                sourceId: bill.id,
                name: part.name,
                categoryId: part.categoryId,
                amountMinor: part.amountMinor,
                dueDate: due,
                billName: bill.name,
                isAbout: part.isAbout,
                colour: bill.colour,
              )
          else
            PlanLine(
              source: PlanLineSource.recurring,
              sourceId: bill.id,
              name: bill.name,
              categoryId: bill.categoryId,
              amountMinor: bill.amountMinor,
              dueDate: due,
              colour: bill.colour,
            ),
      for (final item in items)
        if (item.month == month)
          PlanLine(
            source: item.kind == BudgetItemKind.carriedArrears
                ? PlanLineSource.arrears
                : PlanLineSource.oneOff,
            sourceId: item.id,
            name: item.name,
            categoryId: item.categoryId,
            amountMinor: item.amountMinor,
            isMarkedPaid: item.isPaid,
          ),
    ];
    final lines = [
      for (final l in all)
        if (!archived.contains(l.categoryId)) l,
    ];
    bool open(int id) => dayToDay(id) && !archived.contains(id);

    // Only moves between two day-to-day budgets count, so the day-to-day
    // pot behind safe-to-spend stays the same size.
    final kept = [
      for (final m in moves)
        if (m.month == month &&
            m.amountMinor > 0 &&
            m.fromCategoryId != m.toCategoryId &&
            open(m.fromCategoryId) &&
            open(m.toCategoryId))
          m,
    ];
    // Parts of an open day-to-day budget, for its own subcategories.
    final split = [
      for (final p in parts)
        if (p.covers(month) &&
            p.amountMinor > 0 &&
            p.categoryId != p.parentId &&
            byId.containsKey(p.categoryId) &&
            open(p.parentId))
          p,
    ];
    final moved = <int, int>{};
    for (final m in kept) {
      moved[m.fromCategoryId] = (moved[m.fromCategoryId] ?? 0) - m.amountMinor;
      moved[m.toCategoryId] = (moved[m.toCategoryId] ?? 0) + m.amountMinor;
    }
    return MonthPlan(
      month: month,
      lines: List.unmodifiable(lines),
      categories: byId,
      moved: Map.unmodifiable(moved),
      moves: List.unmodifiable(kept),
      parts: List.unmodifiable(split),
      archives: List.unmodifiable(away),
      rollovers: Set.unmodifiable({
        for (final id in rollovers)
          if (open(id)) id,
      }),
    );
  }

  final YearMonth month;
  final List<PlanLine> lines;
  final Map<int, PlanCategory> categories;

  /// What this month's moves add to (or take from) each day-to-day budget.
  /// They add up to zero.
  final Map<int, int> moved;

  /// This month's moves between day-to-day budgets, oldest first.
  final List<BudgetMove> moves;

  /// What moves added to [categoryId] this month; negative when moved out.
  int movedInto(int? categoryId) => moved[categoryId] ?? 0;

  /// Parts of open day-to-day budgets this month. They split a budget's
  /// plan and never add to it.
  final List<BudgetPart> parts;

  /// [budgetId]'s parts this month.
  List<BudgetPart> partsOf(int? budgetId) => [
    for (final p in parts)
      if (p.parentId == budgetId) p,
  ];

  /// Day-to-day budgets archived by this month, which plan nothing in it.
  final List<BudgetArchive> archives;

  /// Open day-to-day budgets that show what was left of them last month.
  /// What rolls over is only shown: it adds to no plan, so safe-to-spend
  /// stays the same.
  final Set<int> rollovers;

  bool rollsOver(int? budgetId) => rollovers.contains(budgetId);

  /// Lines in income categories.
  Iterable<PlanLine> get incomeLines => lines.where(isIncome);

  /// Every line that is not income, uncategorised ones included.
  Iterable<PlanLine> get outgoingLines => lines.where((l) => !isIncome(l));

  bool isIncome(PlanLine line) =>
      categories[line.categoryId]?.type == CategoryType.income;

  /// Whether lines in [categoryId] are bills that are owed: expense, debt and
  /// tax categories that are not day-to-day budgets. An unspent food budget
  /// is surplus, not a debt, and missed savings are not owed to anyone.
  /// Uncategorised lines count, since they are usually bills.
  bool isBillCategory(int? categoryId) {
    if (categoryId == null) return true;
    final category = categories[categoryId];
    if (category == null || category.isDailySpending) return false;
    return switch (category.type) {
      CategoryType.expense || CategoryType.debt || CategoryType.tax => true,
      CategoryType.income ||
      CategoryType.savings ||
      CategoryType.transfer => false,
    };
  }

  bool isDailySpending(PlanLine line) =>
      categories[line.categoryId]?.isDailySpending ?? false;

  int get expectedIncomeMinor => _sum(incomeLines);

  /// Moves add up to zero, so they never change this.
  int get plannedOutgoingMinor => _sum(outgoingLines);

  /// The pot behind safe-to-spend: lines in day-to-day categories. Moves
  /// are only between day-to-day budgets, so they never change it.
  int get dayToDayBudgetMinor => _sum(lines.where(isDailySpending));

  /// Planned outgoings by category type, with uncategorised lines under
  /// [CategoryType.expense].
  Map<CategoryType, int> get plannedByType {
    final totals = <CategoryType, int>{};
    for (final line in outgoingLines) {
      final type = categories[line.categoryId]?.type ?? CategoryType.expense;
      totals[type] = (totals[type] ?? 0) + line.amountMinor;
    }
    return totals;
  }

  static int _sum(Iterable<PlanLine> lines) =>
      lines.fold(0, (sum, l) => sum + l.amountMinor);
}

/// How a category is doing against its plan. Always shown with its [label],
/// never by colour alone.
enum PlanStatus {
  done('Done'),
  inProgress('In progress'),
  over('Over');

  const PlanStatus(this.label);

  final String label;
}

/// A plan line with what has been paid towards it.
class LineProgress {
  const LineProgress(
    this.line,
    this.paidMinor, {
    this.guessedMinor = 0,
    this.placedMinor = 0,
  });

  final PlanLine line;
  final int paidMinor;

  /// What of [paidMinor] was placed on this bill: by the person, a mark,
  /// or the transaction matched to it (Phase 1, S3).
  final int placedMinor;

  /// What payments whose category was only guessed would pay of this line
  /// beyond [paidMinor]. They never pay a bill on their own (audit SB-6):
  /// the bill stays owed until the person says it was this payment.
  final int guessedMinor;

  bool get isPaid => line.isMarkedPaid || paidMinor >= line.amountMinor;

  int get unpaidMinor => isPaid ? 0 : line.amountMinor - paidMinor;
}

/// One category's plan and actuals for the month. [categoryId] is null for
/// Uncategorised.
class CategoryProgress {
  const CategoryProgress({
    required this.categoryId,
    required this.plannedMinor,
    required this.actualMinor,
    required this.lines,
    this.movedMinor = 0,
    this.toPlaceMinor = 0,
  });

  final int? categoryId;
  final int plannedMinor;
  final int actualMinor;
  final List<LineProgress> lines;

  /// Payments in this category that pay no bill yet: it has more than one
  /// bill owing and they do not cover them all, so which bill they paid is
  /// the person's to say ("Which bills?", Phase 1, SB-6b).
  final int toPlaceMinor;

  /// What this month's moves added to [plannedMinor]; negative when money
  /// was moved out.
  final int movedMinor;

  /// Over when actuals pass the plan (unplanned spending is always over);
  /// Done when every line is paid or used up, and what was moved in too;
  /// otherwise In progress.
  PlanStatus get status {
    if (actualMinor > plannedMinor) return PlanStatus.over;
    if (lines.every((l) => l.isPaid) &&
        (movedMinor <= 0 || actualMinor >= plannedMinor)) {
      return PlanStatus.done;
    }
    return PlanStatus.inProgress;
  }

  int get leftMinor => plannedMinor - actualMinor;
}

/// A month's plan set against what actually happened.
class MonthReview {
  const MonthReview({
    required this.plan,
    required this.categories,
    this.paidOutsideMinor = const {},
  });

  /// Compares [plan] with the outgoings in [entries] whose Nairobi date falls
  /// in the plan's month.
  ///
  /// A category's actual is its spending, tax, savings and debt payments,
  /// less refunds. Money moved into the person's own savings account counts
  /// as savings too (see [isSavedByTransfer]), so a planned Savings line is
  /// met by it. Uncategorised actuals count only spending and refunds, so
  /// an unnamed Fuliza repayment does not land there. Each category's actual
  /// pays its lines in order: arrears first, then by due date, then one-offs;
  /// a line marked paid counts as paid and uses up what it can.
  ///
  /// With the space's [journal] (decision 0018, stage 4), what each entry
  /// paid towards its category is read from its journal entry's postings.
  /// Paying back a family or friend loan ([LedgerEntry.repaysFamilyLoan])
  /// is left out.
  ///
  /// [markedPaidMinor] is what bills marked paid without a transaction
  /// (mockup 17) add to each category: only payments with no transaction
  /// matched to them, so nothing counts twice. [heldOut] are transactions
  /// guessed as one of those bills' payments, whose question is still
  /// open: left out while the mark counts (DB-20, `BillsMarkedPaid`).
  ///
  /// A payment whose category was only guessed
  /// ([LedgerEntry.categoryIsAuto]) counts towards its category's actual,
  /// but never pays a bill on its own (audit SB-6): a 32,000 send guessed as
  /// Rent leaves Rent owed, with the guess in [LineProgress.guessedMinor]
  /// for the person to confirm.
  ///
  /// A bill is paid by what [placements] put on it (Phase 1, S3): a
  /// payment placed by the person, a bill marked paid, or the transaction
  /// matched to that mark, whatever month the payment is in (SB-9). The
  /// rest of a category's payments pay its bills in due order only while
  /// that is clear: one bill (with its parts and arrears) owing, or enough
  /// to pay every bill owing. Otherwise they pay none, and wait in
  /// [CategoryProgress.toPlaceMinor] for the person to place (SB-6b).
  ///
  /// A one-off or an arrear ticked paid counts as paid outside the app for
  /// what its transactions did not pay (SB-16, D-20): read once without
  /// it, then again with that rest as a mark on its own line, so nothing
  /// counts twice. The rest is in [paidOutsideMinor].
  factory MonthReview.of(
    MonthPlan plan,
    Iterable<LedgerEntry> entries, {
    String? currency,
    JournalBalances? journal,
    Map<int?, int> markedPaidMinor = const {},
    Set<int> heldOut = const {},
    BillPlacements placements = BillPlacements.none,
  }) {
    final list = entries is List<LedgerEntry> ? entries : entries.toList();
    MonthReview read(Map<int?, int> marked, BillPlacements placed) =>
        MonthReview._of(
          plan,
          list,
          currency: currency,
          journal: journal,
          markedPaidMinor: marked,
          heldOut: heldOut,
          placements: placed,
        );
    final first = read(markedPaidMinor, placements);
    final rest = <PlanLine, int>{};
    for (final c in first.categories) {
      for (final l in c.lines) {
        final id = l.line.sourceId;
        final left = l.line.amountMinor - l.paidMinor;
        if (l.line.isMarkedPaid &&
            l.line.source != PlanLineSource.recurring &&
            id != null &&
            left > 0) {
          rest[l.line] = left;
        }
      }
    }
    if (rest.isEmpty) return first;
    final marked = {...markedPaidMinor};
    final marks = {...placements.marks};
    final from = {...placements.markedFromCategory};
    for (final MapEntry(key: line, value: amount) in rest.entries) {
      final bill = BillRef.item(line.sourceId!);
      marked[line.categoryId] = (marked[line.categoryId] ?? 0) + amount;
      marks[bill] = (marks[bill] ?? 0) + amount;
      from[line.categoryId] = (from[line.categoryId] ?? 0) + amount;
    }
    final second = read(
      marked,
      BillPlacements(
        byEntry: placements.byEntry,
        marks: marks,
        markedFromCategory: from,
      ),
    );
    return MonthReview(
      plan: plan,
      categories: second.categories,
      paidOutsideMinor: {
        for (final MapEntry(key: line, value: amount) in rest.entries)
          line.sourceId!: amount,
      },
    );
  }

  factory MonthReview._of(
    MonthPlan plan,
    List<LedgerEntry> entries, {
    String? currency,
    JournalBalances? journal,
    Map<int?, int> markedPaidMinor = const {},
    Set<int> heldOut = const {},
    BillPlacements placements = BillPlacements.none,
  }) {
    currency ??= BaseCurrency.code;
    final actuals = <int?, int>{...markedPaidMinor};
    final guessed = <int?, int>{};
    // What of each category's actual pays only the bill it was placed on.
    final placedOut = <int?, int>{...placements.markedFromCategory};
    for (final entry in entries) {
      if (entry.currency != currency || !plan.month.contains(entry.date)) {
        continue;
      }
      // A bill paid outside the app counts through [markedPaidMinor].
      if (entry.isOutsidePayment) continue;
      // A guess at a marked bill's payment, while its question is open.
      if (heldOut.contains(entry.id)) continue;
      final amount = _actualOf(entry, journal?.partsOf(entry));
      if (amount != 0) {
        actuals[entry.categoryId] = (actuals[entry.categoryId] ?? 0) + amount;
        final wanted = placements.fromEntries[entry.id] ?? 0;
        final placed = amount <= 0
            ? 0
            : wanted < amount
            ? wanted
            : amount;
        if (placed > 0) {
          placedOut[entry.categoryId] =
              (placedOut[entry.categoryId] ?? 0) + placed;
        }
        if (entry.categoryIsAuto &&
            entry.categoryId != null &&
            plan.isBillCategory(entry.categoryId)) {
          guessed[entry.categoryId] =
              (guessed[entry.categoryId] ?? 0) + amount - placed;
        }
      }
    }

    // What is placed on each line: a bill's amount fills its parts in turn.
    final placedOn = Map<PlanLine, int>.identity();
    final left = {...placements.onBills};
    for (final line in plan.outgoingLines) {
      final bill = billOf(line);
      final have = bill == null ? 0 : left[bill] ?? 0;
      if (have <= 0) continue;
      final take = have < line.amountMinor ? have : line.amountMinor;
      placedOn[line] = take;
      left[bill!] = have - take;
    }

    final linesByCategory = <int?, List<PlanLine>>{};
    for (final line in plan.outgoingLines) {
      (linesByCategory[line.categoryId] ??= []).add(line);
    }

    final categoryIds = {
      ...linesByCategory.keys,
      ...actuals.keys,
      ...plan.moved.keys,
    };
    final progress = [
      for (final id in categoryIds)
        _progressOf(
          id,
          linesByCategory[id] ?? const [],
          actuals[id] ?? 0,
          guessed: guessed[id] ?? 0,
          moved: plan.movedInto(id),
          placedOut: placedOut[id] ?? 0,
          placedOn: placedOn,
          oneAtATime: plan.isBillCategory(id),
        ),
    ]..sort((a, b) => _categoryOrder(a.categoryId, b.categoryId));

    return MonthReview(plan: plan, categories: List.unmodifiable(progress));
  }

  final MonthPlan plan;
  final List<CategoryProgress> categories;

  /// Budget item id to what of a one-off or an arrear ticked paid counts as
  /// paid outside the app: its amount less what its transactions paid
  /// (SB-16, D-20).
  final Map<int, int> paidOutsideMinor;

  YearMonth get month => plan.month;

  int get plannedMinor => categories.fold(0, (s, c) => s + c.plannedMinor);

  int get actualMinor => categories.fold(0, (s, c) => s + c.actualMinor);

  /// Unpaid bills to carry into next month as arrears.
  ///
  /// Only lines in bill categories (see [MonthPlan.isBillCategory]) carry
  /// forward. Each arrear keeps the line's name and category and is the
  /// unpaid part only.
  List<BudgetItem> get arrearsToCarry {
    final next = month.next;
    return [
      for (final category in categories)
        if (plan.isBillCategory(category.categoryId))
          for (final line in category.lines)
            if (line.unpaidMinor > 0)
              BudgetItem(
                month: next,
                name: line.line.name,
                categoryId: category.categoryId,
                amountMinor: line.unpaidMinor,
                kind: BudgetItemKind.carriedArrears,
              ),
    ];
  }
}

/// What [entry] paid towards its category: from [posted], its journal
/// entry's postings, when the journal has it.
int _actualOf(LedgerEntry entry, PostedParts? posted) {
  final role = roleOf(entry);
  if ((role == LedgerRole.reversal || role == LedgerRole.loanInterest) &&
      entry.isInflow) {
    return posted?.spendingMinor ?? -entry.amountMinor;
  }
  if (!entry.isOutflow) return 0;
  // Paying a friend or relative back is not a debt payment in Plan; bank,
  // SACCO and app loans still are.
  if (role == LedgerRole.debtRepayment && entry.repaysFamilyLoan) return 0;
  if (entry.categoryId == null) {
    if (role != LedgerRole.spending) return 0;
    return posted?.spendingMinor ?? entry.amountMinor;
  }
  // A Plan line counts what was paid in its category: loan interest too,
  // a financial cost rather than spending (HX-35).
  if (posted != null) {
    return switch (role) {
      LedgerRole.spending || LedgerRole.loanInterest => posted.spendingMinor,
      LedgerRole.tax => posted.taxMinor,
      LedgerRole.saving => posted.savingMinor,
      // What the person paid towards the debt, as its message says: the
      // journal can post a Fuliza repayment with the money in it came
      // out of.
      LedgerRole.debtRepayment => entry.amountMinor,
      LedgerRole.ownTransfer when isSavedByTransfer(entry) => savedByTransferOf(
        entry,
      ),
      _ => 0,
    };
  }
  return switch (role) {
    LedgerRole.spending ||
    LedgerRole.loanInterest ||
    LedgerRole.tax ||
    LedgerRole.saving ||
    LedgerRole.debtRepayment => entry.amountMinor,
    LedgerRole.ownTransfer when isSavedByTransfer(entry) => savedByTransferOf(
      entry,
    ),
    _ => 0,
  };
}

/// The bill [line] is, for placing payments on; null for an unsaved line.
BillRef? billOf(PlanLine line) {
  final id = line.sourceId;
  if (id == null) return null;
  return switch (line.source) {
    PlanLineSource.recurring => switch (line.dueDate) {
      final due? => BillRef.recurring(id, due),
      null => null,
    },
    PlanLineSource.oneOff || PlanLineSource.arrears => BillRef.item(id),
  };
}

/// Which bill [line] belongs to when filling in due order: a bill's parts
/// and its carried arrears are one bill.
String _billGroup(PlanLine line) => line.billName ?? line.name;

CategoryProgress _progressOf(
  int? categoryId,
  List<PlanLine> lines,
  int actual, {
  int guessed = 0,
  int moved = 0,
  int placedOut = 0,
  Map<PlanLine, int> placedOn = const {},
  bool oneAtATime = false,
}) {
  final ordered = [...lines]..sort(_lineOrder);
  // Only payments whose category is confirmed pay the lines (SB-6); the
  // guessed ones are offered against what is still owed. What was placed
  // on a bill pays that bill only (S3).
  final confirmed = actual - (guessed > 0 ? guessed : 0) - placedOut;
  var available = confirmed > 0 ? confirmed : 0;
  var offered = guessed > 0 ? guessed : 0;
  int placedFor(PlanLine l) => placedOn[l] ?? 0;
  int owing(PlanLine l) => l.isMarkedPaid ? 0 : l.amountMinor - placedFor(l);
  // Several bills owing and not enough for all of them: which one a
  // payment paid is not clear, so it pays none (SB-6b).
  final open = [
    for (final l in ordered)
      if (owing(l) > 0) l,
  ];
  final unclear =
      oneAtATime &&
      {for (final l in open) _billGroup(l)}.length > 1 &&
      available < open.fold(0, (s, l) => s + owing(l));
  final toPlace = unclear ? available : 0;
  if (unclear) available = 0;
  final progress = <LineProgress>[];
  for (final line in ordered) {
    final placed = placedFor(line);
    final due = line.amountMinor - placed;
    final fill = available < due ? available : due;
    available -= fill;
    final paid = placed + fill;
    final owed = line.isMarkedPaid ? 0 : line.amountMinor - paid;
    final guess = offered < owed ? offered : owed;
    offered -= guess;
    progress.add(
      LineProgress(line, paid, guessedMinor: guess, placedMinor: placed),
    );
  }
  return CategoryProgress(
    categoryId: categoryId,
    plannedMinor: lines.fold(0, (s, l) => s + l.amountMinor) + moved,
    actualMinor: actual,
    lines: List.unmodifiable(progress),
    movedMinor: moved,
    toPlaceMinor: toPlace,
  );
}

int _lineOrder(PlanLine a, PlanLine b) {
  int rank(PlanLine l) => switch (l.source) {
    PlanLineSource.arrears => 0,
    PlanLineSource.recurring => 1,
    PlanLineSource.oneOff => 2,
  };
  final byRank = rank(a).compareTo(rank(b));
  if (byRank != 0) return byRank;
  final aDue = a.dueDate;
  final bDue = b.dueDate;
  if (aDue != null && bDue != null && aDue != bDue) return aDue.compareTo(bDue);
  return (a.sourceId ?? 0).compareTo(b.sourceId ?? 0);
}

/// Categories by id, with Uncategorised last.
int _categoryOrder(int? a, int? b) {
  if (a == b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

/// What went to one payee in a category over a month.
class PayeeSpend {
  const PayeeSpend(this.name, this.amountMinor, this.count);

  final String name;
  final int amountMinor;

  /// Payments to them; a refund lowers [amountMinor] but is not counted.
  final int count;
}

/// Where each category's money went in [month]: payees by what they took,
/// largest first. Each entry counts what it paid towards its category, as
/// [MonthReview.of] reads it, so a category's payees add up to its actual
/// (bills marked paid without a transaction have no payee). Payees whose
/// refunds cancel what they took are left out.
Map<int?, List<PayeeSpend>> payeeSpending(
  YearMonth month,
  Iterable<LedgerEntry> entries, {
  String? currency,
  JournalBalances? journal,
}) {
  currency ??= BaseCurrency.code;
  final totals = <int?, Map<String, (int, int)>>{};
  for (final entry in entries) {
    if (entry.currency != currency || !month.contains(entry.date)) continue;
    final amount = _actualOf(entry, journal?.partsOf(entry));
    if (amount == 0) continue;
    final name = (entry.payeeName ?? entry.counterpartyName ?? '').trim();
    final byPayee = totals[entry.categoryId] ??= {};
    final key = name.isEmpty ? unnamedPayee : name;
    final (sum, count) = byPayee[key] ?? (0, 0);
    byPayee[key] = (sum + amount, count + (amount > 0 ? 1 : 0));
  }
  return {
    for (final MapEntry(:key, :value) in totals.entries)
      key: [
        for (final MapEntry(key: name, value: (sum, count)) in value.entries)
          if (sum > 0) PayeeSpend(name, sum, count),
      ]..sort((a, b) => b.amountMinor.compareTo(a.amountMinor)),
  };
}

/// How [payeeSpending] names a payment with no payee.
const unnamedPayee = 'Not named yet';

/// What each subcategory spent in [month], by subcategory id, for a
/// budget's parts. Counted as [MonthReview.of] counts its parent's.
Map<int, int> subcategorySpending(
  YearMonth month,
  Iterable<LedgerEntry> entries, {
  String? currency,
  JournalBalances? journal,
}) {
  currency ??= BaseCurrency.code;
  final out = <int, int>{};
  for (final entry in entries) {
    final sub = entry.subcategoryId;
    if (sub == null ||
        entry.currency != currency ||
        !month.contains(entry.date)) {
      continue;
    }
    final amount = _actualOf(entry, journal?.partsOf(entry));
    if (amount != 0) out[sub] = (out[sub] ?? 0) + amount;
  }
  return out;
}
