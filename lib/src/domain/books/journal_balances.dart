import '../../core/money/exchange_rates.dart';
import '../ledger/balances.dart';
import '../ledger/ledger_entry.dart';
import 'adjustment_postings.dart';
import 'book_account.dart';
import 'books.dart';
import 'journal.dart';

/// What one transaction did by the postings of its journal entry
/// (decision 0018, stage 4): the figures Plan, Insights, Activity, reports
/// and tax count it for. Each is positive in the account's normal
/// direction, so a refund is negative spending and money sent back is
/// negative income. Reversals and the entries they cancel net out, so only
/// what the entry says now counts.
class PostedParts {
  const PostedParts({
    this.incomeMinor = 0,
    this.spendingMinor = 0,
    this.feesMinor = 0,
    this.fulizaChargesMinor = 0,
    this.taxMinor = 0,
    this.savingMinor = 0,
    this.fulizaRepaidMinor = 0,
    this.collectedMinor = 0,
    this.loanInterestMinor = 0,
    this.capitalisedInterestMinor = 0,
    this.capitalisedInterestPaidMinor = 0,
  });

  /// Reads one transaction's net postings, by account.
  factory PostedParts.of(Map<BookAccount, int> lines) {
    var income = 0;
    var spending = 0;
    var fees = 0;
    var charges = 0;
    var tax = 0;
    var saving = 0;
    var repaid = 0;
    var collected = 0;
    for (final MapEntry(key: account, value: amount) in lines.entries) {
      switch (account.kind) {
        case BookAccountKind.incomeCategory ||
            BookAccountKind.uncategorisedIncome:
          income -= amount;
        case BookAccountKind.spendingCategory ||
            BookAccountKind.uncategorisedSpending:
          spending += amount;
        case BookAccountKind.fees:
          fees += amount;
        case BookAccountKind.fulizaCharges:
          charges += amount;
        case BookAccountKind.tax:
          tax += amount;
        case BookAccountKind.savings:
          saving += amount;
        case BookAccountKind.fulizaOwed:
          repaid += amount;
        // Money that arrived and settled what was owed to the space: a
        // customer's debt, or a receipt waiting for its invoice.
        case BookAccountKind.owedToYou || BookAccountKind.paymentsToMatch:
          collected -= amount;
        case _:
          break;
      }
    }
    return PostedParts(
      incomeMinor: income,
      spendingMinor: spending,
      feesMinor: fees,
      fulizaChargesMinor: charges,
      taxMinor: tax,
      savingMinor: saving,
      fulizaRepaidMinor: repaid,
      collectedMinor: collected,
    );
  }

  /// Income, net of money sent back.
  final int incomeMinor;

  /// Spending on its category (or Uncategorised), net of refunds.
  final int spendingMinor;

  /// Transaction costs and charges, without Fuliza's.
  final int feesMinor;

  /// What Fuliza charged in this entry: its access fee. Daily charges post
  /// on their own days ([JournalBalances.fulizaChargesApart]).
  final int fulizaChargesMinor;
  final int taxMinor;

  /// Money put into savings held elsewhere.
  final int savingMinor;

  /// What came off Fuliza owed: the net debit on it, negative when the
  /// entry added to what is owed.
  final int fulizaRepaidMinor;

  /// What came in against money owed to the space rather than as income:
  /// a customer paying what they owed, or a receipt linked to an invoice
  /// (the net credit to Owed to you and Payments to match).
  final int collectedMinor;

  /// Loan interest a lender added or that was paid by hand, less what
  /// repayments paid of interest a lender had added (D-40), from the
  /// journal's adjustments ([JournalBalances.adjustmentsIn]); never in
  /// [spendingMinor] (HX-35). Zero for a transaction's own postings: its
  /// interest is read from its role (`LedgerTotals`).
  final int loanInterestMinor;

  /// Of [loanInterestMinor], interest a lender added to a loan: the debt
  /// rose and it is a cost, but no money moved (D-40). Never money out.
  final int capitalisedInterestMinor;

  /// Interest a repayment paid that the lender had added earlier (D-40):
  /// money out and off what is owed, taken off [loanInterestMinor] here
  /// because the interest added already counted as the cost.
  final int capitalisedInterestPaidMinor;

  /// Every fee and charge, Fuliza's included.
  int get allFeesMinor => feesMinor + fulizaChargesMinor;
}

/// Balances read from a space's journal (decision 0018, stage 2): every
/// figure is a sum of postings. Built from the stored journal in the app,
/// or from the records with [JournalBalances.ofRecords].
class JournalBalances {
  /// Reads [entries], in any order. [posted] adds transactions the journal
  /// posted with no postings, which a stored journal keeps as entries
  /// without lines.
  JournalBalances(Iterable<JournalEntry> entries, {Set<int> posted = const {}})
    : _data = _JournalData({...posted}),
      fulizaShown = true,
      fulizaCounted = true,
      accounts = null,
      _readAlone = const {} {
    final _JournalData(
      :_posted,
      :_byTransaction,
      :_lines,
      :_running,
      :_charges,
      :_chargesOn,
      :_entriesOf,
      :_dated,
      :_adjustments,
    ) = _data;
    for (final e in entries) {
      if (e.source == JournalSource.transaction) _posted.add(e.sourceId);
      if (adjustmentSources.contains(e.source)) {
        (_adjustments[e.currency] ??= []).add(e);
      }
      if (e.source == JournalSource.fulizaCharge) {
        for (final l in e.lines) {
          if (l.account.kind == BookAccountKind.fulizaCharges) {
            (_charges[e.currency] ??= []).add((e.at, l.amountMinor));
            (_chargesOn[(e.currency, e.accountId)] ??= []).add((
              e.at,
              l.amountMinor,
            ));
          }
        }
      }
      final own = e.source == JournalSource.transaction
          ? _byTransaction[(e.sourceId, e.currency)] ??= {}
          : null;
      if (own != null) {
        // A transaction's entries on more than one date: an edit to a
        // closed month, reversed and posted again in the open one (B5).
        final key = (e.sourceId, e.currency);
        final list = _entriesOf[key] ??= [];
        if (list.isNotEmpty && list.first.at != e.at) _dated.add(key);
        list.add(e);
      }
      for (final l in e.lines) {
        (_lines[(l.account, e.currency)] ??= []).add((e.at, l.amountMinor));
        if (own != null) own[l.account] = (own[l.account] ?? 0) + l.amountMinor;
      }
    }
    for (final list in _lines.values) {
      list.sort((a, b) => a.$1.compareTo(b.$1));
      var sum = 0;
      final sums = <int>[];
      for (final (_, amount) in list) {
        sums.add(sum += amount);
      }
      _running[list] = sums;
    }
  }

  /// The journal [postJournal] makes of the records, without storing it.
  factory JournalBalances.ofRecords(
    Iterable<AccountOpening> accounts,
    Iterable<LedgerEntry> history, {
    Map<int, BookCategory> categories = const {},
  }) => JournalBalances(
    postJournal(accounts: accounts, history: history, categories: categories),
  );

  JournalBalances._view(
    this._data, {
    required this.fulizaShown,
    required this.fulizaCounted,
    required this.accounts,
    required this._readAlone,
  });

  /// The postings, shared by every view of them ([withFuliza]).
  final _JournalData _data;

  /// Whether the space shows Fuliza (see `FulizaTracking`). Hidden, the
  /// postings stay as they are, but Fuliza owed reads as nothing on the
  /// screens and in On hand, so each M-Pesa account shows its wallet: the
  /// balance M-Pesa reports.
  final bool fulizaShown;

  /// Whether Fuliza owed counts in net worth ([worthAt]) whether or not it
  /// is shown: a real debt, which net worth never hides (D12). The app
  /// always counts it (owner's decision D-1, audit FZ-1); only a view of
  /// other records turns it off.
  final bool fulizaCounted;

  /// The money accounts a view reads daily Fuliza charges on
  /// ([onAccounts]); every account when null.
  final Set<int>? accounts;

  /// Transactions a view reads as their records say, not by their postings
  /// ([onAccounts]).
  final Set<int> _readAlone;

  /// These balances with Fuliza [shown] or hidden, and owed [counted] in
  /// net worth or not, read from the same postings.
  JournalBalances withFuliza({required bool shown, bool counted = true}) =>
      shown == fulizaShown && counted == fulizaCounted
      ? this
      : JournalBalances._view(
          _data,
          fulizaShown: shown,
          fulizaCounted: counted,
          accounts: accounts,
          readAlone: _readAlone,
        );

  /// These postings for a view of some money accounts (all when [picked]
  /// is null), so picking accounts picks records, never other rules (L1-1):
  /// daily Fuliza charges count on the accounts [picked] only, and the
  /// transactions in [readAlone], which the view recasts (an own transfer
  /// to an account not picked reads as money out or in), read as their
  /// records say.
  JournalBalances onAccounts(
    Set<int>? picked, {
    Set<int> readAlone = const {},
  }) => JournalBalances._view(
    _data,
    fulizaShown: fulizaShown,
    fulizaCounted: fulizaCounted,
    accounts: picked == null ? null : {...picked},
    readAlone: {...readAlone},
  );

  /// What transaction [e] did by its entry's postings, in [e]'s currency;
  /// null when the journal has no entry for it (not posted yet, or a
  /// journal of other records). An entry that posted nothing, such as a
  /// Fuliza repayment whose money in already paid what was owed, did
  /// nothing. Null for one part of a split payment, which reads as its own
  /// amount: the entry posted the whole payment.
  PostedParts? partsOf(LedgerEntry e) {
    final data = _data;
    if (e.isBalanceRecord ||
        e.isSplitPart ||
        !data._posted.contains(e.id) ||
        _readAlone.contains(e.id)) {
      return null;
    }
    final key = (e.id, e.currency);
    final known = data._parts[key];
    if (known != null) return known;
    return data._parts[key] = PostedParts.of(
      data._byTransaction[key] ?? const {},
    );
  }

  /// What transaction [e] did by the postings of its entries dated in
  /// `[from, to)`, as [partsOf] reads them; null when [partsOf] is.
  ///
  /// A closed month keeps its totals (B5): an edit to one of its
  /// transactions is reversed and posted again in the open month, so the
  /// closed month keeps what was posted in it, and the open month gets the
  /// difference. A transaction posted on one date reads as [partsOf] in
  /// the period that holds that date, and as nothing elsewhere.
  PostedParts? partsIn(
    LedgerEntry e, {
    required DateTime from,
    required DateTime to,
  }) {
    final all = partsOf(e);
    if (all == null) return null;
    bool inside(DateTime at) => !at.isBefore(from) && at.isBefore(to);
    final key = (e.id, e.currency);
    final entries = _data._entriesOf[key] ?? const <JournalEntry>[];
    if (!_data._dated.contains(key)) {
      final at = entries.firstOrNull?.at ?? e.occurredAt;
      return inside(at) ? all : const PostedParts();
    }
    final lines = <BookAccount, int>{};
    for (final entry in entries) {
      if (!inside(entry.at)) continue;
      for (final l in entry.lines) {
        lines[l.account] = (lines[l.account] ?? 0) + l.amountMinor;
      }
    }
    return PostedParts.of(lines);
  }

  /// Whether transaction [e] posted on another date than its own: on more
  /// than one date, or forward into the open month (see [partsIn]).
  bool isPostedApart(LedgerEntry e) {
    if (_readAlone.contains(e.id)) return false;
    final key = (e.id, e.currency);
    if (_data._dated.contains(key)) return true;
    final at = _data._entriesOf[key]?.firstOrNull?.at;
    return at != null && at != e.occurredAt;
  }

  /// Daily Fuliza charges in [currency], each posted on the day it accrued
  /// rather than with a transaction (audit D6), so [partsOf] has none of
  /// them: when, and how much. A view of some accounts ([onAccounts])
  /// has those posted on them.
  List<(DateTime, int)> fulizaChargesApart(String currency) {
    final picked = accounts;
    if (picked == null) return _data._charges[currency] ?? const [];
    return [for (final id in picked) ...?_data._chargesOn[(currency, id)]]
      ..sort((a, b) => a.$1.compareTo(b.$1));
  }

  /// The daily Fuliza charges in [currency] posted in `[from, to)` (see
  /// [fulizaChargesApart]).
  int fulizaChargesApartIn({
    required String currency,
    required DateTime from,
    required DateTime to,
  }) =>
      fulizaChargesApart(currency)
          .where((c) => !c.$1.isBefore(from) && c.$1.isBefore(to))
          .fold(0, (sum, c) => sum + c.$2);

  /// What the journal's adjustment entries ([adjustmentSources]) in
  /// [currency] posted in `[from, to)`, as [PostedParts] reads a
  /// transaction's (DB-16): interest a lender added or paid by hand (Loan
  /// interest), bills paid from outside the app, credit sales and
  /// purchases, stock and withheld tax. They are on no money account and
  /// belong to no transaction, so [partsOf] has none of them: a total of
  /// the whole space adds these, a view of some accounts never does.
  /// Only the [sources] given count, all of them when null.
  PostedParts adjustmentsIn({
    required String currency,
    required DateTime from,
    required DateTime to,
    Set<JournalSource>? sources,
  }) {
    final lines = <BookAccount, int>{};
    // Interest a lender added or paid by hand posts to Loan interest, an
    // expense in the books; read apart, as a financial cost (HX-35).
    final interestLines = <BookAccount, int>{};
    // Interest a lender added, and what repayments paid of it (D-40).
    var capitalised = 0;
    var capitalisedPaid = 0;
    for (final e in _data._adjustments[currency] ?? const <JournalEntry>[]) {
      if (e.at.isBefore(from) || !e.at.isBefore(to)) continue;
      if (sources != null && !sources.contains(e.source)) continue;
      final into = isLoanInterestAdjustment(e) ? interestLines : lines;
      for (final l in e.lines) {
        into[l.account] = (into[l.account] ?? 0) + l.amountMinor;
      }
      if (e.source == JournalSource.interestAdjustment) {
        var interest = 0;
        for (final l in e.lines) {
          if (l.account.kind == BookAccountKind.spendingCategory ||
              l.account.kind == BookAccountKind.uncategorisedSpending) {
            interest += l.amountMinor;
          }
        }
        if (isAddedInterestPaid(e)) {
          capitalisedPaid -= interest;
        } else {
          capitalised += interest;
        }
      }
    }
    final parts = PostedParts.of(lines);
    if (interestLines.isEmpty) return parts;
    return PostedParts(
      incomeMinor: parts.incomeMinor,
      spendingMinor: parts.spendingMinor,
      feesMinor: parts.feesMinor,
      fulizaChargesMinor: parts.fulizaChargesMinor,
      taxMinor: parts.taxMinor,
      savingMinor: parts.savingMinor,
      fulizaRepaidMinor: parts.fulizaRepaidMinor,
      collectedMinor: parts.collectedMinor,
      loanInterestMinor: PostedParts.of(interestLines).spendingMinor,
      capitalisedInterestMinor: capitalised,
      capitalisedInterestPaidMinor: capitalisedPaid,
    );
  }

  /// Debit-positive total of [account] in [currency] from postings dated
  /// before [at], or all of them.
  int _debits(BookAccount account, String currency, DateTime? at) {
    final list = _data._lines[(account, currency)];
    if (list == null || list.isEmpty) return 0;
    final sums = _data._running[list]!;
    if (at == null) return sums.last;
    // The last posting dated before [at].
    var lo = 0;
    var hi = list.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (list[mid].$1.isBefore(at)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo == 0 ? 0 : sums[lo - 1];
  }

  /// [account]'s balance in [currency] just before [at] (or after every
  /// posting), positive in its normal direction: what an asset holds, what
  /// is owed, what was earned or spent.
  int balanceOf(BookAccount account, {required String currency, DateTime? at}) {
    final debits = _debits(account, currency, at);
    return account.debitNormal ? debits : -debits;
  }

  /// What [account] moved by in `[from, to)`, in its normal direction.
  int flowOf(
    BookAccount account, {
    required String currency,
    required DateTime from,
    required DateTime to,
  }) =>
      balanceOf(account, currency: currency, at: to) -
      balanceOf(account, currency: currency, at: from);

  /// The money in [account] just before [at]: for M-Pesa, the wallet,
  /// before any Fuliza owed.
  int walletAt(AccountOpening account, {required DateTime at}) => balanceOf(
    BookAccount.money(account.id),
    currency: account.currency,
    at: at,
  );

  /// Fuliza owed on [account] just before [at]; nothing for accounts that
  /// cannot owe Fuliza, or while Fuliza is hidden.
  int fulizaOwedAt(AccountOpening account, {required DateTime at}) =>
      account.canOweFuliza && fulizaShown
      ? balanceOf(
          BookAccount.fulizaOwed(account.id),
          currency: account.currency,
          at: at,
        )
      : 0;

  /// What [account] is really worth just before [at]: its money less any
  /// Fuliza owed. The figure Balances and On hand show.
  int heldAt(AccountOpening account, {required DateTime at}) =>
      walletAt(account, at: at) - fulizaOwedAt(account, at: at);

  /// Fuliza owed on [account] just before [at] as net worth counts it:
  /// while [fulizaCounted], whether or not Fuliza is shown (D12).
  int fulizaOwedCountedAt(AccountOpening account, {required DateTime at}) =>
      account.canOweFuliza && fulizaCounted
      ? balanceOf(
          BookAccount.fulizaOwed(account.id),
          currency: account.currency,
          at: at,
        )
      : 0;

  /// What [account] is worth just before [at] for net worth: its money
  /// less the Fuliza owed [fulizaOwedCountedAt] counts.
  int worthAt(AccountOpening account, {required DateTime at}) =>
      walletAt(account, at: at) - fulizaOwedCountedAt(account, at: at);

  /// What the [accounts] that pass [where] are worth just before [at] for
  /// net worth ([worthAt]).
  int totalWorthAt(
    Iterable<AccountOpening> accounts, {
    required DateTime at,
    required bool Function(AccountOpening account) where,
  }) => accounts.where(where).fold(0, (sum, a) => sum + worthAt(a, at: at));

  /// The money in the [accounts] that pass [where] just before [at].
  int totalWalletAt(
    Iterable<AccountOpening> accounts, {
    required DateTime at,
    required bool Function(AccountOpening account) where,
  }) => accounts.where(where).fold(0, (sum, a) => sum + walletAt(a, at: at));

  /// What the [accounts] that pass [where] are really worth just before
  /// [at], Fuliza owed taken off.
  int totalHeldAt(
    Iterable<AccountOpening> accounts, {
    required DateTime at,
    required bool Function(AccountOpening account) where,
  }) => accounts.where(where).fold(0, (sum, a) => sum + heldAt(a, at: at));

  /// What the [accounts] that pass [where] are really worth just before
  /// [at] ([heldAt]), in [base]: an account in another currency counts at
  /// the [converter]'s rate for [at], and with no rate it is left out and
  /// named in `leftOut`, never added as if its units were [base]'s (E3).
  ({int minor, Set<int> leftOut}) totalHeldInBaseAt(
    Iterable<AccountOpening> accounts, {
    required DateTime at,
    required String base,
    CurrencyConverter? converter,
    bool Function(AccountOpening account)? where,
  }) => _totalInBaseAt(
    accounts,
    (a) => heldAt(a, at: at),
    at: at,
    base: base,
    converter: converter,
    where: where,
  );

  /// The money in the [accounts] that pass [where] just before [at]
  /// ([walletAt]), in [base], as [totalHeldInBaseAt] converts it.
  ({int minor, Set<int> leftOut}) totalWalletInBaseAt(
    Iterable<AccountOpening> accounts, {
    required DateTime at,
    required String base,
    CurrencyConverter? converter,
    bool Function(AccountOpening account)? where,
  }) => _totalInBaseAt(
    accounts,
    (a) => walletAt(a, at: at),
    at: at,
    base: base,
    converter: converter,
    where: where,
  );

  ({int minor, Set<int> leftOut}) _totalInBaseAt(
    Iterable<AccountOpening> accounts,
    int Function(AccountOpening account) of, {
    required DateTime at,
    required String base,
    CurrencyConverter? converter,
    bool Function(AccountOpening account)? where,
  }) {
    var total = 0;
    final leftOut = <int>{};
    for (final a in accounts) {
      if (where != null && !where(a)) continue;
      final own = of(a);
      final inBase = a.currency == base
          ? own
          : converter?.convertTo(own, a.currency, base, at)?.minor;
      if (inBase == null) {
        leftOut.add(a.id);
      } else {
        total += inBase;
      }
    }
    return (minor: total, leftOut: leftOut);
  }
}

/// What [JournalBalances] reads, kept once for all its views.
class _JournalData {
  _JournalData(this._posted);

  final _lines = <(BookAccount, String), List<(DateTime, int)>>{};
  final _running = Expando<List<int>>();

  /// Each transaction's net postings by account, by its id and currency.
  final _byTransaction = <(int, String), Map<BookAccount, int>>{};
  final _parts = <(int, String), PostedParts>{};

  /// Each transaction's entries, by its id and currency, and those posted
  /// on more than one date ([JournalBalances.partsIn]).
  final _entriesOf = <(int, String), List<JournalEntry>>{};
  final _dated = <(int, String)>{};

  /// The transactions the journal has an entry for, lines or not.
  final Set<int> _posted;

  /// Daily Fuliza charges posted on their own days (audit D6), by
  /// currency: when, and how much.
  final _charges = <String, List<(DateTime, int)>>{};

  /// The same charges by currency and the money account they post on.
  final _chargesOn = <(String, int?), List<(DateTime, int)>>{};

  /// The adjustment entries ([adjustmentSources]) by currency
  /// ([JournalBalances.adjustmentsIn]).
  final _adjustments = <String, List<JournalEntry>>{};
}
