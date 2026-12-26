import '../enums.dart';
import '../ledger/balances.dart';
import '../ledger/cross_currency_transfers.dart';
import '../ledger/fuliza_debt.dart';
import '../ledger/fuliza_terms.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/own_transfers.dart';
import 'adjustment_postings.dart';
import 'book_account.dart';
import 'books.dart';

/// The posting engine of a space's double-entry journal (decision 0018,
/// stage 1): every transaction becomes one entry whose postings sum to zero,
/// plus an opening entry per account and an entry wherever a reported
/// balance moved an account by more than its records.
///
/// Each money account moves as [WalletWalk] reads its entries, and each
/// reported balance is an assertion: where the records do not reach it, the
/// gap posts to Not yet sorted until the person adds what is missing or
/// confirms a correction. What the walk adds or takes away beyond a
/// transaction's own amount posts against the account that explains it:
///
/// * A Fuliza draw credits Fuliza owed with its amount and access fee; the
///   fee and any daily charges its total shows are Fuliza charges.
/// * A draw that funded the payment just before it ([WalletWalk.fundedBy])
///   reaches that payment through Money in transit: the payment's entry
///   takes the draw's amount from transit, the draw's entry puts it there.
/// * A repayment debits Fuliza owed by what was owed; the rest is Fuliza
///   charges. Money in that M-Pesa kept for Fuliza, with or without a
///   repayment message, posts the repayment in the money in's entry, as the
///   balance shows it.
/// * A payment Fuliza covered with no draw message credits Fuliza owed with
///   what it covered plus the access fee.
/// * A reported balance that clears Fuliza with no repayment seen debits
///   Fuliza owed against Not yet sorted.
/// * A balance correction posts everything it changes, wallet and Fuliza
///   owed, against Balance corrections.
/// * Any other gap between a reported balance and the records posts against
///   Not yet sorted, in an entry of its own.
/// * Each side of an own transfer goes through Money in transit, and once
///   both sides are paired the money out's entry clears what the transfer
///   lost on the way ([transferShortfall]) to Not yet sorted, whichever
///   way: only a fee a message prints is a fee (C2).
/// * A paired transfer between two currencies posts one exchange entry per
///   currency, dated when the money arrived ([JournalSource.exchange]):
///   the money out's currency moves what left from transit to Currency
///   exchange, less what the exchange cost against the day's rate
///   ([arrivedInOutCurrency], from [rateOn]), which goes to Exchange cost;
///   the money in's currency moves what arrived from Currency exchange
///   back into transit. Every entry sums to zero in its currency, and
///   transit clears in each. With no rate for that day, or only an
///   approximate one, the cost is not known: the whole money out goes to
///   Currency exchange.
///
/// * A transaction that moved in another currency than its account, such
///   as a card payment abroad, is in [history] as what it moved the
///   account by, in the account's currency, and in [moved] as it moved.
///   The account walks it like any other, so the next reported balance
///   adds up. It posts by its own meaning in the currency it moved in,
///   with Currency exchange in the account's place, and an exchange entry
///   ([JournalSource.exchange]) moves the account against Currency
///   exchange in the account's currency. Fuliza draws, repayments and
///   corrections post in the account's currency alone.
///
/// Transactions on no known account, in another currency than their account
/// with no rate to read them in its currency, or before its opening date
/// still post, as they read alone.
///
/// [partners] holds the other sides of the own transfers in [history] that
/// [history] leaves out, by id, for posting only some accounts: a money
/// out's entry needs what arrived, and an exchange entry needs both sides.
///
/// With [borrowedBefore], the entries end with the Borrowed owed from
/// before the records ([borrowedBeforeRecords]). It reads every account,
/// so posting only some accounts leaves it out (the stored journal posts
/// it apart).
List<JournalEntry> postJournal({
  required Iterable<AccountOpening> accounts,
  required Iterable<LedgerEntry> history,
  required Map<int, BookCategory> categories,
  Map<int, LedgerEntry> partners = const {},
  Map<int, LedgerEntry> moved = const {},
  DayRate? rateOn,
  bool borrowedBefore = true,
  FulizaRules? fulizaRules,
}) {
  final all = history.toList();
  final byId = {for (final e in all) e.id: e};
  LedgerEntry? partnerOf(LedgerEntry e) => switch (e.transferPairId) {
    null => null,
    final id => byId[id] ?? partners[id],
  };
  final out = <JournalEntry>[];
  final walked = <int>{};
  for (final account in accounts) {
    final walk = WalletWalk.of(account, all, rules: fulizaRules);
    out.addAll(_postAccount(account, walk, all, categories, partnerOf, moved));
    walked.addAll(walk.entries.map((e) => e.id));
  }
  for (final e in all) {
    if (walked.contains(e.id)) continue;
    final asMoved = _asMoved(moved[e.id]);
    out.add(
      _postOne(
        e,
        categories: categories,
        moneyChange: _plainChange(e),
        owedDelta: _plainOwed(e),
        partner: partnerOf(e),
        accountSide: asMoved == null ? null : _accountSide(e),
      ),
    );
    if (asMoved != null) out.add(_postAsMoved(asMoved, categories));
  }
  for (final e in all) {
    if (_exchange(e, partnerOf(e), categories, rateOn) case final entry?) {
      out.add(entry);
    }
  }
  final posted = postedBetweenSpaces(out, accounts);
  if (!borrowedBefore) return posted;
  return [...posted, ...borrowedBeforeRecords(posted)];
}

/// The memo of a [JournalSource.borrowedBefore] entry, before its currency.
const borrowedBeforeMemo = 'borrowed-before/';

/// Borrowed owed from before the records (audit D16), one entry per
/// currency, from [journal]: loan repayments for a loan the records never
/// saw borrowed take Borrowed below zero, as if money were owed to the
/// person. The deepest it goes, in date order, was owed when the books
/// start: Opening balances against Borrowed, dated at the earliest
/// opening in that currency, or the first Borrowed line if that is
/// earlier, so Borrowed is never below zero at any date.
///
/// Adjustment entries ([adjustmentSources]) and consulting entries are
/// left out, as the journal's balances leave them out; an earlier
/// [JournalSource.borrowedBefore] entry is too. So are the transactions
/// of [onLoans]: those linked to a loan whose own sub-ledger opens it
/// ([JournalSource.loanOpening], D14), which never needs one for all.
List<JournalEntry> borrowedBeforeRecords(
  Iterable<JournalEntry> journal, {
  Set<int> onLoans = const {},
}) {
  // Borrowed lines, credit positive, by currency.
  final moves = <String, List<(DateTime, int)>>{};
  final opened = <String, DateTime>{};
  for (final e in journal) {
    if (e.source == JournalSource.borrowedBefore ||
        e.source == JournalSource.consulting ||
        adjustmentSources.contains(e.source) ||
        (e.source == JournalSource.transaction &&
            onLoans.contains(e.sourceId))) {
      continue;
    }
    if (e.source == JournalSource.opening) {
      final at = opened[e.currency];
      if (at == null || e.at.isBefore(at)) opened[e.currency] = e.at;
    }
    for (final l in e.lines) {
      if (l.account != BookAccount.borrowed) continue;
      (moves[e.currency] ??= []).add((e.at, -l.amountMinor));
    }
  }
  final out = <JournalEntry>[];
  for (final MapEntry(key: currency, value: lines) in moves.entries) {
    lines.sort((a, b) => a.$1.compareTo(b.$1));
    var held = 0;
    var deepest = 0;
    for (var i = 0; i < lines.length; i++) {
      held += lines[i].$2;
      // Lines at the same instant count together.
      final last = i == lines.length - 1 || lines[i + 1].$1 != lines[i].$1;
      if (last && held < deepest) deepest = held;
    }
    if (deepest == 0) continue;
    final first = lines.first.$1;
    final start = opened[currency];
    out.add(
      JournalEntry(
        source: JournalSource.borrowedBefore,
        sourceId: 0,
        at: start != null && start.isBefore(first) ? start : first,
        currency: currency,
        memo: '$borrowedBeforeMemo$currency',
        lines: [
          JournalLine(BookAccount.openingBalances, -deepest),
          JournalLine(BookAccount.borrowed, deepest),
        ],
      ),
    );
  }
  return out;
}

/// [entries] with each account kept for money between spaces (decision
/// 0027) posted as what it is: Held for another space, the owner's account,
/// or Paid by another space, rather than a money account of the space's
/// own.
List<JournalEntry> postedBetweenSpaces(
  List<JournalEntry> entries,
  Iterable<AccountOpening> accounts,
) {
  final kept = {
    for (final a in accounts)
      if (a.type.isBetweenSpaces)
        BookAccount.money(a.id): BookAccount.forAccount(a.id, a.type),
  };
  if (kept.isEmpty) return entries;
  return [
    for (final e in entries)
      if (!e.lines.any((l) => kept.containsKey(l.account)))
        e
      else
        JournalEntry(
          source: e.source,
          sourceId: e.sourceId,
          at: e.at,
          currency: e.currency,
          memo: e.memo,
          accountId: e.accountId,
          lines: [
            for (final l in e.lines)
              JournalLine(kept[l.account] ?? l.account, l.amountMinor),
          ],
        ),
  ];
}

/// [e]'s currency's exchange entry, when [e] and [partner] are the two
/// sides of an own transfer across currencies that both go through Money
/// in transit; null otherwise. Dated when the money arrived.
JournalEntry? _exchange(
  LedgerEntry e,
  LedgerEntry? partner,
  Map<int, BookCategory> categories,
  DayRate? rateOn,
) {
  if (partner == null) return null;
  final (out, into) = e.isOutflow ? (e, partner) : (partner, e);
  if (!isCrossCurrencyPair(out, into)) return null;
  bool viaTransit(LedgerEntry side) => _ownLines(
    side,
    categories,
  ).any((l) => l.account == BookAccount.moneyInTransit);
  if (!viaTransit(out) || !viaTransit(into)) return null;
  final List<JournalLine> lines;
  if (e.isOutflow) {
    final arrived = rateOn == null
        ? null
        : arrivedInOutCurrency(out, into, rateOn);
    final cost = arrived == null ? 0 : out.amountMinor - arrived;
    lines = [
      JournalLine(BookAccount.currencyExchange, out.amountMinor - cost),
      JournalLine(BookAccount.exchangeCost, cost),
      JournalLine(BookAccount.moneyInTransit, -out.amountMinor),
    ];
  } else {
    lines = [
      JournalLine(BookAccount.moneyInTransit, into.amountMinor),
      JournalLine(BookAccount.currencyExchange, -into.amountMinor),
    ];
  }
  return JournalEntry(
    source: JournalSource.exchange,
    sourceId: e.id,
    at: into.occurredAt,
    currency: e.currency,
    accountId: e.accountId,
    lines: lines,
  );
}

/// The balance of [account] in [currency] from [entries] dated before [at],
/// positive in the account's normal direction (see [Books.balanceOf]).
int journalBalance(
  Iterable<JournalEntry> entries,
  BookAccount account, {
  required String currency,
  DateTime? at,
}) {
  var sum = 0;
  for (final e in entries) {
    if (e.currency != currency) continue;
    if (at != null && !e.at.isBefore(at)) continue;
    for (final l in e.lines) {
      if (l.account == account) sum += l.amountMinor;
    }
  }
  return account.debitNormal ? sum : -sum;
}

/// What [e] moves what is owed by, read alone.
int _plainOwed(LedgerEntry e) => switch (e.kind) {
  TransactionKind.fulizaDraw => e.amountMinor + e.feeMinor,
  TransactionKind.fulizaRepayment => -e.amountMinor,
  _ => 0,
};

/// What [e] moves its money account by, read alone.
int _plainChange(LedgerEntry e) => e.kind == TransactionKind.fulizaDraw
    ? e.signedMinor
    : e.signedMinor - e.feeMinor;

List<JournalEntry> _postAccount(
  AccountOpening account,
  WalletWalk walk,
  List<LedgerEntry> all,
  Map<int, BookCategory> categories,
  LedgerEntry? Function(LedgerEntry e) partnerOf,
  Map<int, LedgerEntry> abroad,
) {
  final money = BookAccount.money(account.id);
  final own = walk.entries;
  final out = <JournalEntry>[];
  // Corrections already named by a confirmed gap's entry.
  final confirmedIds = <int>{};

  // Entries before the opening date post, but the opening balance already
  // holds them, as balances read it.
  var before = 0;
  for (final e in all) {
    if (e.accountId == account.id &&
        e.currency == account.currency &&
        e.occurredAt.isBefore(account.openingDate)) {
      before += _plainChange(e);
    }
  }
  // What each entry moves the wallet by. A draw that funded the payment
  // just before it moves the wallet with that payment, whether or not the
  // payment's balance was trusted: the draw is real money either way.
  int change(LedgerEntry e) => walk.change(e) + walk.fundedBy(e);

  // Unless the person or the bank gave the opening, the first
  // reported balance says what the account started from, so the opening
  // is that figure, as the person would have typed it. A given opening
  // stays: what the first balance shows beyond it is a gap (B2).
  var start = account.openingBalanceMinor;
  final first = account.openingFixed ? -1 : own.indexWhere(walk.isCheckpoint);
  if (first >= 0) {
    final upToFirst = own.take(first + 1).fold(0, (s, e) => s + change(e));
    start = walk.checkpoints[own[first].id]! - upToFirst;
  }
  out.add(
    JournalEntry(
      source: JournalSource.opening,
      sourceId: account.id,
      at: account.openingDate,
      currency: account.currency,
      accountId: account.id,
      lines: [
        JournalLine(money, start - before),
        JournalLine(BookAccount.openingBalances, -(start - before)),
      ],
    ),
  );

  var running = start;
  var owed = 0;
  for (final e in own) {
    final fundedBy = walk.fundedBy(e);
    final moved = change(e);
    final owedNow = walk.owedAfter(e);
    running += moved;
    var gap = 0;
    final reported = walk.checkpoints[e.id];
    if (reported != null) {
      gap = reported - running;
      running = reported;
    }
    final asMoved = _asMoved(abroad[e.id]);
    // Daily charges post on the days they accrued, each its own entry
    // (audit D6); what [e] owes beyond them is its own.
    final daily = account.canOweFuliza
        ? walk.fuliza.dailyOn(e.id)
        : const <FulizaDailyCharge>[];
    var accrued = 0;
    for (final c in daily) {
      accrued += c.amountMinor;
      out.add(
        JournalEntry(
          source: JournalSource.fulizaCharge,
          sourceId: e.id,
          at: c.date.startInstant,
          currency: account.currency,
          accountId: account.id,
          memo: '$fulizaChargeMemo${c.date}',
          lines: [
            JournalLine(BookAccount.fulizaCharges, c.amountMinor),
            JournalLine(BookAccount.fulizaOwed(account.id), -c.amountMinor),
          ],
        ),
      );
    }
    out.add(
      _postOne(
        e,
        categories: categories,
        moneyChange: moved + (e.isCorrection ? gap : 0),
        // Only M-Pesa's walk keeps Fuliza; elsewhere a draw or repayment
        // moves what is borrowed by its own amount.
        owedDelta: account.canOweFuliza
            ? owedNow - owed - accrued
            : _plainOwed(e),
        fuliza: account.canOweFuliza
            ? BookAccount.fulizaOwed(account.id)
            : BookAccount.borrowed,
        fundedBy: fundedBy,
        funded: walk.isFunded(e),
        fulizaCharges: account.canOweFuliza
            ? walk.fuliza.chargesOn(e.id) - accrued
            : 0,
        fulizaBefore: account.canOweFuliza
            ? walk.fuliza.beforeRecordsOn(e.id)
            : 0,
        partner: partnerOf(e),
        accountSide: asMoved == null ? null : _accountSide(e),
      ),
    );
    if (asMoved != null) out.add(_postAsMoved(asMoved, categories));
    owed = owedNow;
    if (gap != 0 && !e.isCorrection) {
      // A gap the person confirmed is their correction, and its entry
      // names that correction, the act that authorised it (audit B9); a
      // correction that confirmed an earlier gap leaves this one keyed to
      // its message, so no two entries share a source.
      final by = confirmingCorrection(e, own, account);
      final key = by != null && confirmedIds.add(by.id) ? by.id : e.id;
      out.add(
        JournalEntry(
          source: JournalSource.balanceDifference,
          sourceId: key,
          at: e.occurredAt,
          currency: account.currency,
          accountId: account.id,
          lines: [
            JournalLine(money, gap),
            JournalLine(
              by != null
                  ? BookAccount.balanceCorrections
                  : BookAccount.notYetSorted,
              -gap,
            ),
          ],
        ),
      );
    }
  }
  return out;
}

/// The start of a [JournalSource.fulizaCharge] entry's memo; the day
/// follows.
const fulizaChargeMemo = 'fuliza-charge/';

/// One transaction's entry. [moneyChange] is what it moves its money
/// account by and [owedDelta] what it moves Fuliza owed by; [fundedBy] is
/// a Fuliza draw that funded it, and [funded] says it is such a draw.
/// What Fuliza work leaves over is Fuliza charges up to [fulizaCharges]
/// (what the evidence shows, see [FulizaBook]), then Fuliza owed from
/// before the records up to [fulizaBefore], then Not yet sorted: never a
/// charge only because it closes the entry (audit D1, D2, D7).
/// [partner] is the other side of the own transfer it is half of.
///
/// With [accountSide] (see [_accountSide]), [e] moved in another currency
/// than its account: the entry is its exchange entry, which moves the
/// account in the account's currency, and its own meaning posts apart
/// ([_postAsMoved]).
JournalEntry _postOne(
  LedgerEntry e, {
  required Map<int, BookCategory> categories,
  required int moneyChange,
  required int owedDelta,
  BookAccount? fuliza,
  int fundedBy = 0,
  bool funded = false,
  int fulizaCharges = 0,
  int fulizaBefore = 0,
  LedgerEntry? partner,
  List<JournalLine>? accountSide,
}) {
  final money = BookAccount.money(e.accountId);
  final owedAccount = fuliza ?? BookAccount.fulizaOwed(e.accountId);
  final lines = <JournalLine>[...accountSide ?? _ownLines(e, categories)];
  int moneyIn(Iterable<JournalLine> ls) => ls
      .where((l) => l.account == money)
      .fold(0, (sum, l) => sum + l.amountMinor);

  // Both sides are here: what the transfer lost on the way leaves transit.
  final lost = accountSide != null
      ? 0
      : _lostOnTheWay(e, partner, lines, categories);
  if (lost != 0) {
    lines
      ..add(JournalLine(BookAccount.moneyInTransit, -lost))
      ..add(JournalLine(BookAccount.notYetSorted, lost));
  }

  final extra = moneyChange - moneyIn(lines);
  lines.add(JournalLine(money, extra));
  lines.add(JournalLine(owedAccount, -owedDelta));
  // A draw that funded the payment before it: transit carries it there.
  lines.add(JournalLine(BookAccount.moneyInTransit, -fundedBy));
  if (funded) lines.add(JournalLine(BookAccount.moneyInTransit, e.amountMinor));

  var rest = -lines.fold(0, (sum, l) => sum + l.amountMinor);
  if (rest != 0 && e.isCorrection) {
    lines.add(JournalLine(BookAccount.balanceCorrections, rest));
    rest = 0;
  }
  final fulizaWork =
      e.kind == TransactionKind.fulizaDraw ||
      e.kind == TransactionKind.fulizaRepayment ||
      extra - fundedBy != 0;
  if (rest > 0 && fulizaWork) {
    for (final (account, most) in [
      (BookAccount.fulizaCharges, fulizaCharges),
      (BookAccount.openingBalances, fulizaBefore),
    ]) {
      final part = most <= 0 ? 0 : (rest < most ? rest : most);
      if (part == 0) continue;
      lines.add(JournalLine(account, part));
      rest -= part;
    }
  }
  if (rest != 0) lines.add(JournalLine(BookAccount.notYetSorted, rest));
  return JournalEntry(
    source: accountSide != null
        ? JournalSource.exchange
        : e.isBalanceRecord
        ? JournalSource.balanceRecord
        : JournalSource.transaction,
    sourceId: e.balanceRecordId ?? e.id,
    at: e.occurredAt,
    currency: e.currency,
    accountId: e.accountId,
    lines: _merged(lines),
  );
}

/// [native], a transaction that moved in another currency than its account
/// (as it moved), when it posts by its own meaning in that currency (see
/// [_postAsMoved]); null otherwise. Fuliza draws, repayments and
/// corrections take their other side from what they change on the account,
/// so they post in the account's currency alone.
LedgerEntry? _asMoved(LedgerEntry? native) => switch (native?.kind) {
  null ||
  TransactionKind.fulizaDraw ||
  TransactionKind.fulizaRepayment ||
  TransactionKind.correction => null,
  _ => native,
};

/// What [e], a transaction in its account's currency that moved in
/// another, moves the account by, against Currency exchange: the account's
/// side of the exchange the bank made for it.
List<JournalLine> _accountSide(LedgerEntry e) {
  final change = _plainChange(e);
  return [
    JournalLine(BookAccount.money(e.accountId), change),
    JournalLine(BookAccount.currencyExchange, -change),
  ];
}

/// [e], a transaction that moved in another currency than its account, by
/// its own meaning in the currency it moved in, with Currency exchange in
/// its account's place: spending and income count it as it moved, at the
/// rates of its day (decision 0014), and the account's side posts in the
/// account's currency ([_accountSide]).
JournalEntry _postAsMoved(LedgerEntry e, Map<int, BookCategory> categories) {
  final money = BookAccount.money(e.accountId);
  return JournalEntry(
    source: JournalSource.transaction,
    sourceId: e.id,
    at: e.occurredAt,
    currency: e.currency,
    accountId: e.accountId,
    lines: _merged([
      for (final l in _ownLines(e, categories))
        l.account == money
            ? JournalLine(BookAccount.currencyExchange, l.amountMinor)
            : l,
    ]),
  );
}

/// What the own transfer money out [e] lost on the way to [partner], its
/// other side (see [transferShortfall]): zero unless both sides go through
/// Money in transit by their own meaning ([lines] are [e]'s own lines).
int _lostOnTheWay(
  LedgerEntry e,
  LedgerEntry? partner,
  List<JournalLine> lines,
  Map<int, BookCategory> categories,
) {
  if (partner == null) return 0;
  final lost = transferShortfall(e, partner);
  if (lost == null || lost == 0) return 0;
  bool viaTransit(Iterable<JournalLine> ls) =>
      ls.any((l) => l.account == BookAccount.moneyInTransit);
  return viaTransit(lines) && viaTransit(_ownLines(partner, categories))
      ? lost
      : 0;
}

/// What [e] posts by its own meaning, before what balances read into it.
/// Fuliza draws, repayments and corrections leave their other side to
/// [_postOne], which works it out from what they change.
List<JournalLine> _ownLines(LedgerEntry e, Map<int, BookCategory> categories) {
  final money = BookAccount.money(e.accountId);
  switch (e.kind) {
    case TransactionKind.fulizaDraw:
      return const [];
    case TransactionKind.fulizaRepayment:
      return [
        JournalLine(money, -(e.amountMinor + e.feeMinor)),
        JournalLine(BookAccount.fees, e.feeMinor),
      ];
    case TransactionKind.correction:
      return [JournalLine(money, e.signedMinor)];
    case _:
      // A split payment posts one line per part, each in its category.
      final parts = e.splitParts ?? [e];
      return [
        for (final part in parts)
          for (final l in postEntry(part, categories: categories).lines)
            l.account == BookAccount.awaitingPayee
                ? JournalLine(BookAccount.notYetSorted, l.amountMinor)
                : l,
      ];
  }
}

/// [lines] with one line per account, zeros dropped, in first-seen order.
List<JournalLine> _merged(List<JournalLine> lines) {
  final sums = <BookAccount, int>{};
  for (final l in lines) {
    sums[l.account] = (sums[l.account] ?? 0) + l.amountMinor;
  }
  return [
    for (final MapEntry(:key, :value) in sums.entries)
      if (value != 0) JournalLine(key, value),
  ];
}
