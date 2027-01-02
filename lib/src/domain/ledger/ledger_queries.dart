import '../../core/money/exchange_rates.dart';
import '../books/book_account.dart';
import '../books/books.dart';
import '../books/business_report.dart';
import '../books/journal_balances.dart';
import '../debts/what_you_owe.dart';
import '../goals/net_worth.dart';
import '../plan/month_plan.dart';
import '../plan/plan_payment.dart';
import '../tax/withheld.dart';
import '../time/calendar.dart';
import 'balances.dart';
import 'financial_scope.dart';
import 'ledger_entry.dart';
import 'ledger_totals.dart';

export 'financial_scope.dart';

/// One figure read from the journal, with the journal generation it was
/// read at and why it may not be the whole story (doc 20 §7.1). Two pages
/// that show the same [generation] read the same snapshot.
class LedgerFigure<T> {
  LedgerFigure(
    this.value, {
    required this.generation,
    Iterable<Incomplete>? incomplete,
  }) : incomplete = List.unmodifiable(
         {...?incomplete}.toList()..sort((a, b) => a.index - b.index),
       );

  final T value;
  final int generation;
  final List<Incomplete> incomplete;

  /// This figure's [value] made into another, read at the same generation.
  LedgerFigure<R> map<R>(R Function(T value) f) =>
      LedgerFigure(f(value), generation: generation, incomplete: incomplete);

  @override
  bool operator ==(Object other) =>
      other is LedgerFigure<T> &&
      other.value == value &&
      other.generation == generation &&
      _sameList(other.incomplete, incomplete);

  @override
  int get hashCode =>
      Object.hash(value, generation, Object.hashAll(incomplete));

  @override
  String toString() =>
      'LedgerFigure($value, generation: $generation, incomplete: $incomplete)';
}

bool _sameList<E>(List<E> a, List<E> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A gap a reported balance left in Not yet sorted that nobody sorted:
/// the account and the instant it opened.
typedef OpenReconItem = ({int accountId, DateTime at, String currency});

/// The journal as one ledger generation holds it, read once and shared by
/// every query (doc 20 §7.3): its balances (the whole journal, adjustment
/// entries included, DB-16) and its live entries, which the books read.
class LedgerSnapshot {
  const LedgerSnapshot({
    required this.generation,
    required this.journal,
    this.books = const [],
    this.openItems = const [],
  });

  /// How many changes the ledger had seen when this was read.
  final int generation;

  /// The journal's balances, with Fuliza shown or hidden as the space shows
  /// it (a widget's flag, never a scope's: D12).
  final JournalBalances journal;

  /// The journal's live entries (neither reversed nor reversals), as the
  /// books read them.
  final List<JournalEntry> books;

  /// Gaps reported balances left that nobody sorted.
  final List<OpenReconItem> openItems;
}

/// The register sub-ledgers net worth and debt read beside the journal
/// until loans post per loan (doc 20 Phase 3): debts owed and repaid, and
/// money lent, by currency.
class LoanRegisters {
  const LoanRegisters({
    this.debtsOwedMinor = 0,
    this.debtsOwedElsewhere = const {},
    this.overdraftAccountIds = const {},
    this.debtsRepaidThisMonthMinor = 0,
    this.debtsRepaidThisMonthElsewhere = const {},
    this.lentOutstandingMinor = 0,
    this.lentOutstandingAtMonthStartMinor = 0,
    this.notBorrowed = const {},
  });

  /// Debts in Debts in the figure's currency, and in others by currency,
  /// less those linked to an account (NW-2, NW-3).
  final int debtsOwedMinor;
  final Map<String, int> debtsOwedElsewhere;

  /// The accounts an overdraft in Debts is linked to: what each is
  /// overdrawn is owed, counted once (NW-3).
  final Set<int> overdraftAccountIds;
  final int debtsRepaidThisMonthMinor;
  final Map<String, int> debtsRepaidThisMonthElsewhere;
  final int lentOutstandingMinor;
  final int lentOutstandingAtMonthStartMinor;

  /// Transactions the person said were not borrowed money, answering "Is
  /// this one of your debts?" (NW-1).
  final Set<int> notBorrowed;
}

/// The books of [live] entries dated before [to]: the Books screen's,
/// which leaves out what is dated after today.
Books booksBefore(Iterable<JournalEntry> live, DateTime to) => Books.of(
  const [],
  accounts: const [],
  categories: const {},
  journal: [
    for (final e in live)
      if (e.at.isBefore(to)) e,
  ],
);

/// The adjustment entries that are a period's income, spending, fees or tax
/// on accrual: interest a lender added (and what repayments later paid of
/// it, D-40) or that was paid by hand, bills paid
/// from outside the app, credit sales and purchases and withheld tax.
/// Stock bought to sell and stock moves reclassify money already counted
/// when it was paid (the books' cost of sales, not spending), and what was
/// owed before the records opens balances: neither is a period's flow.
const periodAdjustmentSources = {
  JournalSource.handPayment,
  JournalSource.interestAdjustment,
  JournalSource.outsidePayment,
  JournalSource.creditSale,
  JournalSource.creditPurchase,
  JournalSource.withheld,
};

/// Of [periodAdjustmentSources], those that moved cash, though on no
/// account the app keeps: what a cash figure counts.
const cashAdjustmentSources = {
  JournalSource.handPayment,
  JournalSource.outsidePayment,
};

/// One query layer over the full journal (doc 20 §7): every money figure a
/// page shows, for one [FinancialScope], from one [LedgerSnapshot]. It is
/// not a second engine: the journal builder applies the posting rules once
/// (`roleOf` stays there), and every figure here sums what it posted.
///
/// A filter changes which postings are summed, never the rules:
/// - [FinancialScope.accounts] picks accounts as records
///   ([entriesOnAccounts]): daily Fuliza charges count on the accounts
///   picked, a move to an account not picked is money out or in, and
///   entries on no account (adjustments) count for the whole space only.
/// - [FinancialScope.recon] leaves records out ([ReconFilter.admits]).
/// - [FinancialScope.basis] is the one choice of rules, and a cash figure
///   is named so.
class LedgerQueries {
  LedgerQueries(
    this.snapshot, {
    required List<LedgerEntry> history,
    this.accounts = const [],
    this.untracked = const {},
    this.converter,
  }) : _history = history; // ignore: prefer_initializing_formals

  final LedgerSnapshot snapshot;

  /// The space's transactions as the journal reads them (each whole, not
  /// split into parts), oldest first, reaching back before any period
  /// asked for so Fuliza repayments find their draws.
  final List<LedgerEntry> _history;

  /// The space's accounts.
  final List<AccountOpening> accounts;

  /// The accounts no longer tracked.
  final Set<int> untracked;

  /// Rates for net worth in other currencies.
  final CurrencyConverter? converter;

  int get generation => snapshot.generation;
  JournalBalances get journal => snapshot.journal;

  Books? _books;

  /// The books of the snapshot's live entries.
  Books get books => _books ??= Books.of(
    const [],
    accounts: const [],
    categories: const {},
    journal: snapshot.books,
  );

  final _booksBefore = <DateTime, Books>{};

  /// The books of the live entries dated before [to] ([booksBefore]).
  Books booksBeforeOf(DateTime to) =>
      _booksBefore[to] ??= booksBefore(snapshot.books, to);

  LedgerFigure<T> _figure<T>(T value, Iterable<Incomplete> incomplete) =>
      LedgerFigure(value, generation: generation, incomplete: incomplete);

  /// The entries [scope] sums, as its accounts see them, and the journal
  /// to read them by.
  (List<LedgerEntry>, JournalBalances, Set<int>?) _select(
    FinancialScope scope,
  ) {
    final picked = scope.accounts.pick(accounts, untracked: untracked);
    final every = scope.accounts == AccountScope.everyAccount;
    final admitted = [
      for (final e in _history)
        if (scope.recon.admits(e) &&
            !(every && (e.isOffAccount || e.isOutsidePayment)))
          e,
    ];
    if (picked == null) return (admitted, journal, null);
    final shown = entriesOnAccounts(admitted, picked);
    final kept = Set<LedgerEntry>.identity()..addAll(admitted);
    return (
      shown,
      journal.onAccounts(
        picked,
        readAlone: {
          for (final e in shown)
            if (!kept.contains(e)) e.id,
        },
      ),
      picked,
    );
  }

  /// Why figures of [scope] over [entries] may not be the whole story.
  Set<Incomplete> _incomplete(
    FinancialScope scope,
    List<LedgerEntry> entries,
    Set<int>? picked,
  ) {
    final out = <Incomplete>{};
    for (final e in entries) {
      if (e.occurredAt.isBefore(scope.from) ||
          !e.occurredAt.isBefore(scope.to)) {
        continue;
      }
      if (e.currency != scope.currency) out.add(Incomplete.unconvertedCurrency);
      if (e.guessedPairId != null) out.add(Incomplete.inferredCounted);
    }
    for (final a in accounts) {
      if (picked != null && !picked.contains(a.id)) continue;
      if (!a.openingKnown) out.add(Incomplete.unknownOpening);
    }
    for (final item in snapshot.openItems) {
      if (picked != null && !picked.contains(item.accountId)) continue;
      if (item.at.isBefore(scope.asOf)) out.add(Incomplete.openReconItems);
    }
    return out;
  }

  /// The period's totals (income, money in, spending, fees, tax, saving,
  /// debt repaid, borrowing, own moves, money awaiting a name), by the
  /// shared money rules ([LedgerTotals.of]) on the journal's postings of
  /// each transaction, plus what the journal's adjustment entries posted
  /// in the period for the whole space ([JournalBalances.adjustmentsIn],
  /// DB-16): never added apart by a page.
  LedgerFigure<LedgerTotals> totals(FinancialScope scope) {
    final (entries, view, picked) = _select(scope);
    var totals = LedgerTotals.of(
      entries,
      from: scope.from,
      to: scope.to,
      currency: scope.currency,
      journal: view,
    );
    if (scope.accounts == AccountScope.all &&
        scope.recon != ReconFilter.verifiedOnly) {
      totals = totals.plus(
        journal.adjustmentsIn(
          currency: scope.currency,
          from: scope.from,
          to: scope.to,
          sources: scope.basis == Basis.cash
              ? cashAdjustmentSources
              : periodAdjustmentSources,
        ),
      );
    }
    return _figure(totals, _incomplete(scope, entries, picked));
  }

  /// Income: what came in as earnings, net of money sent back.
  LedgerFigure<int> income(FinancialScope scope) =>
      totals(scope).map((t) => t.incomeMinor);

  /// Money in: income and money from people not named yet; own moves and
  /// borrowing stay out.
  LedgerFigure<int> moneyIn(FinancialScope scope) =>
      totals(scope).map((t) => t.moneyInMinor);

  /// Spending, net of refunds, split payments by their parts.
  LedgerFigure<int> spending(FinancialScope scope) =>
      totals(scope).map((t) => t.spendingMinor);

  /// Financial costs: transaction costs, Fuliza's charges, what exchanges
  /// cost and loan interest incurred (HX-35), each counted once.
  LedgerFigure<int> charges(FinancialScope scope) =>
      totals(scope).map((t) => t.feesMinor);

  /// Money out: spending and charges, with loan interest as it was paid:
  /// interest a lender added to a loan moved no money (D-40,
  /// [LedgerTotals.moneyOutMinor]).
  LedgerFigure<int> moneyOut(FinancialScope scope) =>
      totals(scope).map((t) => t.moneyOutMinor);

  /// Totals for each day of [shown] (entries of the scope's accounts the
  /// page lists), by the rules of [totals]: only those entries count, so
  /// a day's figures are the sum of its lines. Daily Fuliza charges and
  /// entries on no account belong to no line.
  Map<CalendarDate, LedgerTotals> byDay(
    FinancialScope scope,
    Iterable<LedgerEntry> shown,
  ) {
    final (selected, view, picked) = _select(scope);
    // Each line as the scope's accounts see it: a move to an account not
    // picked is money out or in, as in [totals].
    final seen = picked == null ? null : {for (final e in selected) e.id: e};
    return LedgerTotals.byDay(
      [
        for (final e in shown)
          if (scope.recon.admits(e))
            if (seen == null) e else ?seen[e.id],
      ],
      history: _history,
      currency: scope.currency,
      journal: view,
    );
  }

  /// Cash: what the scope's money accounts hold just before
  /// [FinancialScope.asOf], in the scope's currency, before any Fuliza
  /// owed (the wallet).
  LedgerFigure<int> cash(FinancialScope scope) {
    final picked = scope.accounts.pick(accounts, untracked: untracked);
    final own = [
      for (final a in accounts)
        if ((picked == null || picked.contains(a.id)) &&
            a.currency == scope.currency)
          a,
    ];
    return _figure(
      journal.totalWalletAt(own, at: scope.asOf, where: (_) => true),
      {
        for (final a in accounts)
          if ((picked == null || picked.contains(a.id)) &&
              a.currency != scope.currency)
            Incomplete.unconvertedCurrency,
        for (final a in own)
          if (!a.openingKnown) Incomplete.unknownOpening,
      },
    );
  }

  /// Net worth at [FinancialScope.asOf]: every tracked account (Fuliza owed
  /// taken off whenever it is counted, D12), money in transit, savings
  /// held elsewhere and money lent, less every debt ([NetWorth.at]). Debts
  /// and lending come from [registers] until loans post per loan.
  LedgerFigure<NetWorth> netWorth(
    FinancialScope scope, {
    required LoanRegisters registers,
  }) {
    final monthStart = YearMonth.local(scope.asOf).startInstant;
    final picked = scope.accounts.pick(accounts, untracked: untracked);
    final counted = [
      for (final a in accounts)
        if (!untracked.contains(a.id) &&
            (picked == null || picked.contains(a.id)))
          a,
    ];
    final history = [
      for (final e in _history)
        if (e.occurredAt.isBefore(scope.asOf)) e,
    ];
    final worth = NetWorth.at(
      now: scope.asOf,
      accounts: counted,
      balances: journal,
      entries: history,
      converter: converter,
      currency: scope.currency,
      debtsOwedMinor: registers.debtsOwedMinor,
      debtsOwedElsewhere: registers.debtsOwedElsewhere,
      debtsRepaidThisMonthMinor: registers.debtsRepaidThisMonthMinor,
      debtsRepaidThisMonthElsewhere: registers.debtsRepaidThisMonthElsewhere,
      debtsTakenThisMonthMinor: borrowedInto(counted, [
        for (final e in history)
          if (!e.occurredAt.isBefore(monthStart)) e,
      ]),
      lentOutstandingMinor: registers.lentOutstandingMinor,
      lentOutstandingAtMonthStartMinor:
          registers.lentOutstandingAtMonthStartMinor,
      notBorrowed: registers.notBorrowed,
    );
    return _figure(worth, {
      if (worth.leftOutAccountIds.isNotEmpty ||
          worth.leftOutDebtCurrencies.isNotEmpty)
        Incomplete.unconvertedCurrency,
      for (final a in counted)
        if (!a.openingKnown) Incomplete.unknownOpening,
    });
  }

  /// Money borrowed into the tracked accounts, still owed at [asOf], that
  /// no debt holds and the person has not answered "Not borrowed" for
  /// ([notBorrowed]): what "Is this one of your debts?" asks about, oldest
  /// first, in every account currency (NW-1). Net worth counts each beside
  /// the debts until it is answered.
  List<({LedgerEntry entry, int leftMinor})> borrowingQuestions({
    required DateTime asOf,
    Set<int> notBorrowed = const {},
  }) {
    final tracked = [
      for (final a in accounts)
        if (!untracked.contains(a.id)) a,
    ];
    return [
      for (final c in {for (final a in tracked) a.currency})
        ...borrowingOutsideDebts(
          tracked,
          _history,
          currency: c,
          at: asOf,
          notBorrowed: notBorrowed,
        ),
    ]..sort((a, b) => a.entry.occurredAt.compareTo(b.entry.occurredAt));
  }

  /// Debt at [FinancialScope.asOf] in the scope's currency: Fuliza owed
  /// whenever it is counted (D12, whatever Track Fuliza shows), and every
  /// debt in Debts, plus the borrowed money no debt holds (as net worth
  /// counts debts, NW-1).
  LedgerFigure<int> debt(
    FinancialScope scope, {
    required LoanRegisters registers,
  }) {
    final worth = netWorth(scope, registers: registers);
    final fuliza = accounts
        .where((a) => !untracked.contains(a.id) && a.currency == scope.currency)
        .fold(
          0,
          (sum, a) => sum + journal.fulizaOwedCountedAt(a, at: scope.asOf),
        );
    // Net worth's debts leave out the Fuliza owed M-Pesa's balance already
    // takes off and what a linked overdraft's account is overdrawn: each
    // counts here once.
    return worth.map(
      (w) =>
          w.debtsMinor +
          fuliza +
          _overdrawn(
            registers.overdraftAccountIds,
            scope,
          ).fold(0, (sum, o) => sum + o.minor),
    );
  }

  /// What each tracked account in [ids], in [scope]'s currency, is
  /// overdrawn at its [FinancialScope.asOf]; nothing for one in credit.
  List<({int accountId, int minor})> _overdrawn(
    Set<int> ids,
    FinancialScope scope,
  ) => [
    for (final a in accounts)
      if (ids.contains(a.id) &&
          !untracked.contains(a.id) &&
          a.currency == scope.currency)
        if (journal.worthAt(a, at: scope.asOf) case final worth when worth < 0)
          (accountId: a.id, minor: -worth),
  ];

  /// "What you owe" at [FinancialScope.asOf] in the scope's currency, line
  /// by line: [debts] (the register [registers] sums), Fuliza owed on each
  /// tracked M-Pesa line ([names] by account id) and the borrowed money no
  /// debt holds. Its total is [debt]'s (Phase 1, NW-4).
  LedgerFigure<WhatYouOwe> whatYouOwe(
    FinancialScope scope, {
    required LoanRegisters registers,
    required Iterable<OwedDebt> debts,
    Map<int, String> names = const {},
  }) {
    final worth = netWorth(scope, registers: registers);
    final w = worth.value;
    final base = scope.currency;
    final leftOut = <String>{};
    final lines = [
      ...owedDebtLines(
        debts,
        base: base,
        convert: (minor, from) =>
            converter?.convertTo(minor, from, base, scope.asOf)?.minor,
        leftOut: leftOut,
      ),
    ];
    final mpesa = [
      for (final a in accounts)
        if (!untracked.contains(a.id) && a.currency == base)
          if (journal.fulizaOwedCountedAt(a, at: scope.asOf) case final owed
              when owed != 0)
            (a, owed),
    ];
    for (final (a, owed) in mpesa) {
      lines.add(
        OwedLine(
          kind: OwedKind.fuliza,
          name: mpesa.length == 1 || names[a.id] == null
              ? 'Fuliza'
              : 'Fuliza · ${names[a.id]}',
          minor: owed,
          accountId: a.id,
        ),
      );
    }
    final lenderOf = {for (final d in debts) ?d.accountId: d.lender};
    for (final o in _overdrawn(registers.overdraftAccountIds, scope)) {
      lines.add(
        OwedLine(
          kind: OwedKind.debt,
          name: lenderOf[o.accountId] ?? names[o.accountId] ?? 'Overdraft',
          minor: o.minor,
          accountId: o.accountId,
        ),
      );
    }
    if (w.outsideDebtsMinor != 0) {
      lines.add(
        OwedLine(
          kind: OwedKind.borrowed,
          name: 'Borrowed, not in Debts',
          minor: w.outsideDebtsMinor,
        ),
      );
    }
    return worth.map(
      (_) => WhatYouOwe(
        lines: lines,
        leftOutCurrencies: {...leftOut, ...w.leftOutDebtCurrencies},
      ),
    );
  }

  /// Budget actuals for [plan]'s month: spending, tax, saving and debt
  /// payments by category, split payments by their parts, as the journal
  /// posted them, with bills marked paid whose payment no message shows
  /// ([BillsMarkedPaid], held-out guesses kept out: DB-20). [entries] are
  /// the month's records split into their parts.
  LedgerFigure<MonthReview> budgetActuals(
    FinancialScope scope,
    MonthPlan plan, {
    required List<LedgerEntry> entries,
    required BillsMarkedPaid markedPaid,
  }) => _figure(
    MonthReview.of(
      plan,
      entries,
      currency: scope.currency,
      journal: journal,
      markedPaidMinor: markedPaid.byCategory,
      heldOut: markedPaid.heldOut,
      placements: markedPaid.placements,
    ),
    {
      for (final e in entries)
        if (e.currency != scope.currency) Incomplete.unconvertedCurrency,
    },
  );

  /// Profit on accrual for the scope's period: the books' income less
  /// their costs, tax below the line ([profitAndLoss]). On cash: money in
  /// less money out, a figure named "cash" where it shows.
  LedgerFigure<int> profit(FinancialScope scope) {
    if (scope.basis == Basis.cash) {
      return totals(scope).map((t) => t.moneyInMinor - t.moneyOutMinor);
    }
    return profitAndLossOf(scope).map((p) => p.profitMinor);
  }

  /// The books' profit and loss for the scope's period ([profitAndLoss]).
  LedgerFigure<ProfitAndLoss> profitAndLossOf(
    FinancialScope scope, {
    Map<int, String> categoryNames = const {},
  }) => _figure(
    profitAndLoss(
      books,
      ReportPeriod(
        CalendarDate.local(scope.from),
        CalendarDate.local(scope.to),
        '',
      ),
      categoryNames: categoryNames,
      currency: scope.currency,
    ),
    const {},
  );

  /// Receivables at [FinancialScope.asOf]: Owed to you, every source.
  LedgerFigure<int> receivables(FinancialScope scope) => _figure(
    books.balanceOf(
      BookAccount.owedToYou,
      currency: scope.currency,
      to: scope.asOf,
    ),
    const {},
  );

  /// Withholding: tax clients kept back in the period, as the Tax screen
  /// counts it ([withheldIn], DB-31, DB-32).
  LedgerFigure<int> withholding(FinancialScope scope) => _figure(
    withheldIn(
      snapshot.books,
      from: scope.from,
      to: scope.to,
      currency: scope.currency,
    ),
    const {},
  );

  /// Cash received from clients in the period: what came into a money
  /// account or Payments to match against what a client owed, a client
  /// credit or income, reversals netted. Intentionally not revenue: an
  /// unpaid invoice is revenue and no cash; a payment of an older invoice
  /// is cash and no revenue.
  LedgerFigure<int> cashReceivedFromClients(FinancialScope scope) {
    var sum = 0;
    for (final e in snapshot.books) {
      if (e.currency != scope.currency ||
          e.at.isBefore(scope.from) ||
          !e.at.isBefore(scope.to)) {
        continue;
      }
      final fromClient = e.lines.any(
        (l) =>
            l.amountMinor < 0 &&
            switch (l.account.kind) {
              BookAccountKind.owedToYou ||
              BookAccountKind.clientCredit ||
              BookAccountKind.incomeCategory ||
              BookAccountKind.uncategorisedIncome ||
              BookAccountKind.professionalFees => true,
              _ => false,
            },
      );
      if (!fromClient) continue;
      for (final l in e.lines) {
        if (l.account.kind == BookAccountKind.money ||
            l.account.kind == BookAccountKind.paymentsToMatch) {
          sum += l.amountMinor;
        }
      }
    }
    return _figure(sum, const {});
  }

  /// Cash paid to suppliers in the period: what came off Owed to suppliers
  /// in entries that moved one of the space's money accounts, money back
  /// from a supplier netted. It settles costs and stock bought on credit,
  /// so it is neither a cost nor spending; stock bought for cash is
  /// already spending on the cash basis.
  LedgerFigure<int> paidToSuppliers(FinancialScope scope) {
    var sum = 0;
    for (final e in snapshot.books) {
      if (e.currency != scope.currency ||
          e.at.isBefore(scope.from) ||
          !e.at.isBefore(scope.to) ||
          // Paid from the business's money, its own or held on the
          // owner's account (decision 0027).
          !e.lines.any(
            (l) =>
                l.account.kind == BookAccountKind.money ||
                l.account.kind == BookAccountKind.ownersAccount,
          )) {
        continue;
      }
      for (final l in e.lines) {
        if (l.account.kind == BookAccountKind.owedToSuppliers) {
          sum += l.amountMinor;
        }
      }
    }
    return _figure(sum, const {});
  }

  /// The owner's own money put into the space in the period (Put money in,
  /// "Put in by you") and taken out of it (Paid yourself), each on its
  /// own: never revenue, costs, money in or money out.
  LedgerFigure<({int inMinor, int outMinor})> ownerMoney(
    FinancialScope scope,
  ) => _figure((
    inMinor: books.balanceOf(
      BookAccount.ownerCapital,
      currency: scope.currency,
      from: scope.from,
      to: scope.to,
    ),
    outMinor: -books.balanceOf(
      BookAccount.ownerPay,
      currency: scope.currency,
      from: scope.from,
      to: scope.to,
    ),
  ), const {});

  /// Stock value at [FinancialScope.asOf]: the balance of Stock.
  LedgerFigure<int> stockValue(FinancialScope scope) => _figure(
    books.balanceOf(
      BookAccount.stock,
      currency: scope.currency,
      to: scope.asOf,
    ),
    const {},
  );
}
