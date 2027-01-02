import '../enums.dart';
import '../time/calendar.dart';
import 'balances.dart';
import 'fuliza_terms.dart';
import 'ledger_entry.dart';

/// One day's Fuliza daily charge, worked out from what two Fuliza messages
/// said was owed. Not a transaction: a fee on the Fuliza debt, never taken
/// from the wallet and never a correction.
class FulizaDailyCharge {
  const FulizaDailyCharge(this.date, this.amountMinor);

  final CalendarDate date;
  final int amountMinor;

  @override
  bool operator ==(Object other) =>
      other is FulizaDailyCharge &&
      other.date == date &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(date, amountMinor);

  @override
  String toString() => 'FulizaDailyCharge($date, $amountMinor)';
}

/// The note on the correction "Fuliza is paid" records: the person says
/// nothing is owed to Fuliza.
const fulizaPaidNote = 'Fuliza is paid';

/// What M-Pesa's balances show Fuliza did, with no Fuliza message for it.
enum FulizaAutoKind {
  /// Money came in and M-Pesa kept part of it to repay Fuliza: the
  /// message's balance is lower than the wallet plus the amount.
  repaid,
}

/// Fuliza activity worked out from an M-Pesa [entry]'s balance. Never a
/// row in the ledger: it changes what is owed, not income or spending.
class FulizaAuto {
  const FulizaAuto({
    required this.kind,
    required this.entry,
    required this.amountMinor,
    this.feeMinor = 0,
  });

  final FulizaAutoKind kind;

  /// The M-Pesa entry whose balance shows it.
  final LedgerEntry entry;

  /// What came off the debt.
  final int amountMinor;

  /// Daily charges in [amountMinor]: none, as no message shows them
  /// (audit D2).
  final int feeMinor;

  DateTime get occurredAt => entry.occurredAt;
}

/// The Fuliza debt on one M-Pesa account, kept as its entries are walked
/// in time order (see [WalletWalk]).
///
/// A draw starts on its day owing its amount and access fee, a daily charge
/// adds to it every day after until it is repaid, and repayments come off
/// it. Each draw message prints the total owed after it. That total is a
/// checkpoint: what it holds beyond the previous total plus the draws,
/// access fees and repayments since is daily charges, spread evenly over
/// the days between the two messages (one charge a day, any remainder on
/// the last day). Before the first checkpoint, or after a repayment clears
/// the debt, there is nothing to spread from, so no charge is made up.
///
/// M-Pesa repays Fuliza from incoming money before the wallet gets any, so
/// money in the wallet after the debt means it was repaid, message or not.
///
/// Charges come only from evidence (audit D1, D2, D7, D8): a draw message's
/// access fee, and daily charges between two figures M-Pesa printed (a
/// draw's total, or a repayment that says what is left), never more than
/// a verified price list ([FulizaRules.verifiedOn]) allows for those days.
/// With no verified price list in force, no difference is a daily charge.
/// A Fuliza debt the first message shows from before the records is an
/// opening debt. Any other difference is left unexplained, for the person
/// to sort.
class FulizaBook {
  FulizaBook([FulizaRules? rules]) : _rules = rules ?? fulizaRules;

  final FulizaRules _rules;
  var _owed = 0;

  /// Whether any Fuliza debt was seen yet: before it, a repayment or a
  /// total can only hold debt from before the records.
  var _seen = false;

  /// Charges the evidence shows, by the entry they post on.
  final _chargesOn = <int, int>{};

  /// Fuliza owed from before the records, by the entry that shows it.
  final _beforeOn = <int, int>{};

  /// The daily charges in [_chargesOn], by the entry whose figure shows
  /// them, on the days they accrued.
  final _dailyOn = <int, List<FulizaDailyCharge>>{};
  DateTime? _dueAt;

  /// The day the debt was last known exactly: a total, a correction or a
  /// repayment that cleared it.
  CalendarDate? _known;

  /// The day the debt started, since it was last clear.
  CalendarDate? _since;

  /// The day daily charges accrue from: the later of the day the debt was
  /// last known and the day it started, so none accrue on days nothing
  /// was owed.
  CalendarDate? get _accruingFrom {
    final known = _known;
    final since = _since;
    if (known == null) return since;
    if (since == null) return known;
    return since.isAfter(known) ? since : known;
  }

  final _charges = <FulizaDailyCharge>[];
  final _auto = <FulizaAuto>[];

  /// Charges the evidence shows since the debt was last clear or set by
  /// the person (Phase 1, FZ-3): what of [owedMinor] is not money drawn.
  var _openCharges = 0;

  /// Money that left the wallet with nothing to pay it and no draw message
  /// for it since the debt was last known: a draw whose message never
  /// came. The next figure M-Pesa prints holds it, so it is not daily
  /// charges.
  var _lost = 0;

  int get owedMinor => _owed;

  void _add(int minor, CalendarDate day) {
    if (_owed == 0 && minor > 0) _since = day;
    _owed += minor;
  }

  void _clear(CalendarDate day) {
    _lost = 0;
    _openCharges = 0;
    _owed = 0;
    _dueAt = null;
    _known = day;
    _since = null;
  }

  void _on(Map<int, int> map, int entryId, int minor) {
    if (minor > 0) map.update(entryId, (v) => v + minor, ifAbsent: () => minor);
  }

  /// Daily charges of [minor] on entry [entryId], accrued over the days
  /// after [from] up to [to] while [owedMinor] was owed: each day's share
  /// follows what the price list allows on it, so a free day carries none.
  void _daily(
    int entryId,
    int minor,
    CalendarDate from,
    CalendarDate to,
    int owedMinor,
  ) {
    if (minor <= 0) return;
    final days = from.daysUntil(to);
    final spread = _spread(
      minor,
      from,
      to,
      days <= 0
          ? const []
          : _rules.dailyAllowances(owedMinor, days, day: to, debtSince: _since),
    );
    _charges.addAll(spread);
    _openCharges += minor;
    _on(_chargesOn, entryId, minor);
    final list = _dailyOn[entryId] ??= [];
    for (final c in spread) {
      final i = list.indexWhere((d) => d.date == c.date);
      if (i < 0) {
        list.add(c);
      } else {
        list[i] = FulizaDailyCharge(
          c.date,
          list[i].amountMinor + c.amountMinor,
        );
      }
    }
  }

  /// [e] left the wallet at nothing having taken [minor] more than it
  /// held, with no draw message for it: most likely a draw whose message
  /// was lost. What the next figure holds beyond the debt pays for it
  /// before any of it can be daily charges.
  void unpaidFrom(LedgerEntry e, int minor) {
    if (minor > 0) _lost += minor;
  }

  /// [extra], what a printed figure holds beyond the debt worked out, less
  /// the money lost draws took ([_lost]), which is used up.
  int _lessLost(int extra) {
    if (extra <= 0) return extra;
    final lost = _lost < extra ? _lost : extra;
    _lost -= lost;
    return extra - lost;
  }

  /// The daily charges a verified price list allows on [owedMinor] from
  /// when the debt was last known up to [day]; none when it never was, or
  /// when no verified list is in force on [day].
  int _allowance(int owedMinor, CalendarDate day) {
    final from = _accruingFrom;
    if (from == null || owedMinor <= 0) return 0;
    return _rules.chargeAllowance(
      owedMinor,
      from.daysUntil(day),
      day: day,
      debtSince: _since,
    );
  }

  /// A Fuliza draw message. Its access fee is a charge. What its total
  /// holds beyond the debt worked out is daily charges since the last
  /// known figure, up to what a verified price list allows; with no Fuliza
  /// seen before,
  /// it is debt from before the records. Anything more is unexplained.
  void draw(LedgerEntry e) {
    final before = _owed;
    final first = !_seen;
    final since = _accruingFrom;
    _seen = true;
    _add(e.amountMinor + e.feeMinor, e.date);
    if (e.feeMinor > 0) _openCharges += e.feeMinor;
    _on(_chargesOn, e.id, e.feeMinor);
    final total = e.owedAfterMinor;
    if (total != null) {
      final extra = total - _owed;
      if (extra > 0) {
        if (first) {
          _on(_beforeOn, e.id, extra);
        } else if (since != null) {
          final charged = _lessLost(extra);
          final allowed = _allowance(before, e.date);
          _daily(
            e.id,
            charged < allowed ? charged : allowed,
            since,
            e.date,
            before,
          );
        }
      }
      _owed = total;
      _since ??= e.date;
      _known = e.date;
      _lost = 0;
    }
    _dueAt = e.owedDueAt ?? _dueAt;
  }

  /// Repayment [r], posted on entry [atId] (the money in it was taken
  /// from, or itself), then what its message says is left ([stated]).
  ///
  /// What it pays beyond the debt: with no Fuliza seen before, debt from
  /// before the records; when its message says what is left, daily
  /// charges up to what a verified price list allows (never for one added
  /// by hand); otherwise unexplained.
  void repay(LedgerEntry r, {required int atId}) {
    final excess = r.amountMinor - _owed;
    if (excess > 0 && !_seen) _on(_beforeOn, atId, excess);
    final from = _accruingFrom;
    final charges = _rules.repaymentCharges(
      excessMinor: _seen ? _lessLost(excess) : excess,
      owedMinor: _owed,
      days: from?.daysUntil(r.date),
      seen: _seen,
      stated: r.owedAfterMinor != null,
      manual: r.source == TransactionSource.manual,
      day: r.date,
      debtSince: _since,
    );
    // Charges need days to accrue over, so [from] is known here.
    if (from != null) _daily(atId, charges, from, r.date, _owed);
    _seen = true;
    if (r.amountMinor >= _owed) {
      _clear(r.date);
    } else {
      _owed -= r.amountMinor;
    }
    stated(r);
  }

  /// What repayment [e]'s message says is still owed after it, when it
  /// says (a full repayment leaves nothing): M-Pesa's figure, over what
  /// the book worked out.
  void stated(LedgerEntry e) {
    final owed = e.owedAfterMinor;
    if (owed == null) return;
    if (owed <= 0) {
      _clear(e.date);
    } else {
      _owed = owed;
      _known = e.date;
      _lost = 0;
    }
  }

  /// [e]'s balance shows M-Pesa kept [paidMinor] of incoming money for
  /// Fuliza, at most what was owed: no message says what charges it held,
  /// so any more is left unexplained (audit D2).
  void repaidFrom(LedgerEntry e, int paidMinor) {
    _auto.add(
      FulizaAuto(kind: FulizaAutoKind.repaid, entry: e, amountMinor: paidMinor),
    );
    if (paidMinor >= _owed) {
      _clear(e.date);
    } else {
      _owed -= paidMinor;
    }
  }

  /// [e]'s message says nothing is owed to Fuliza after it: M-Pesa's own
  /// statement, so what the book held was repaid.
  void statedNothingOwed(LedgerEntry e) {
    if (e.owedAfterMinor != 0 || _owed <= 0) return;
    _clear(e.date);
  }

  /// A balance the person set: below zero is what Fuliza is owed. At or
  /// above zero it says how much the wallet holds, never that Fuliza was
  /// repaid (Phase 1, FZ-2): what is owed stays until a repayment message,
  /// or the person says Fuliza is paid ([fulizaPaidNote]). So accepting a
  /// balance M-Pesa stated never changes the Fuliza debt.
  void correction(LedgerEntry e) {
    final stated = e.balanceAfterMinor!;
    if (stated >= 0 && e.note != fulizaPaidNote) return;
    _owed = stated < 0 ? -stated : 0;
    _known = e.date;
    _lost = 0;
    _openCharges = 0;
    _since = _owed > 0 ? e.date : null;
    if (_owed == 0) _dueAt = null;
  }

  FulizaDebt result() => FulizaDebt._(
    _owed,
    _owed == 0 ? null : _dueAt,
    List.unmodifiable(_charges),
    List.unmodifiable(_auto),
    Map.unmodifiable(_chargesOn),
    Map.unmodifiable(_beforeOn),
    {
      for (final MapEntry(:key, :value) in _dailyOn.entries)
        key: List.unmodifiable(value),
    },
    _owed == 0 ? 0 : _openCharges,
    _owed == 0 ? null : _since,
    _owed == 0 ? null : _accruingFrom,
  );
}

/// The Fuliza debt on one M-Pesa account after its entries: see
/// [FulizaBook] for how it is kept.
class FulizaDebt {
  /// Reads one M-Pesa account's [entries] (all from the same account) as
  /// if the account opened with nothing just before the first, by Fuliza's
  /// price lists [rules] ([fulizaRules] when not given).
  factory FulizaDebt.of(Iterable<LedgerEntry> entries, {FulizaRules? rules}) {
    final list = entries.toList();
    if (list.isEmpty) return FulizaBook(rules).result();
    var first = list.first.occurredAt;
    for (final e in list) {
      if (e.occurredAt.isBefore(first)) first = e.occurredAt;
    }
    return WalletWalk.of(
      AccountOpening(
        id: list.first.accountId,
        type: AccountType.mpesa,
        openingBalanceMinor: 0,
        openingDate: first,
        currency: list.first.currency,
      ),
      list,
      rules: rules,
    ).fuliza;
  }
  FulizaDebt._(
    this.owedMinor,
    this.dueAt,
    this.charges,
    this.auto, [
    this._chargesOn = const {},
    this._beforeOn = const {},
    this._dailyOn = const {},
    this.chargesConfirmedMinor = 0,
    this.since,
    this._accruingFrom,
  ]);

  /// The charges M-Pesa's messages show on the debt owed now: access fees
  /// and daily charges since it was last clear (Phase 1, FZ-3). Confirmed:
  /// each is in a figure M-Pesa printed.
  final int chargesConfirmedMinor;

  /// The day the debt owed now started, or null when nothing is owed.
  final CalendarDate? since;

  /// The day daily charges accrue from, as the last figure left them.
  final CalendarDate? _accruingFrom;

  /// What of [owedMinor] was drawn: what is owed less [chargesConfirmedMinor].
  /// Null when the two do not fit (the person set what is owed, or it is
  /// from before the records).
  int? get drawnMinor {
    final drawn = owedMinor - chargesConfirmedMinor;
    return drawn >= 0 && chargesConfirmedMinor > 0 ? drawn : null;
  }

  /// Daily charges a verified price list ([rules], [fulizaRules] when not
  /// given) says have built up on [owedMinor] after the last figure M-Pesa
  /// printed, up to [today] (Phase 1, FZ-3). An estimate: never added to
  /// what is owed, which changes only when a message shows it. Zero with
  /// nothing owed or no verified price list.
  int chargesEstimatedTo(CalendarDate today, {FulizaRules? rules}) {
    final from = _accruingFrom;
    if (owedMinor <= 0 || from == null) return 0;
    final days = from.daysUntil(today);
    if (days < 1) return 0;
    return (rules ?? fulizaRules).chargeAllowance(
      owedMinor,
      days,
      day: today,
      debtSince: since,
    );
  }

  final Map<int, int> _chargesOn;
  final Map<int, int> _beforeOn;
  final Map<int, List<FulizaDailyCharge>> _dailyOn;

  /// The daily charges in [chargesOn] for entry [id], on the days they
  /// accrued, oldest first (audit D6).
  List<FulizaDailyCharge> dailyOn(int id) => _dailyOn[id] ?? const [];

  /// The Fuliza charges the evidence shows on entry [id]: access fees and
  /// daily charges M-Pesa's figures bear out.
  int chargesOn(int id) => _chargesOn[id] ?? 0;

  /// Fuliza owed from before the records that entry [id] shows.
  int beforeRecordsOn(int id) => _beforeOn[id] ?? 0;

  /// Fuliza owed after the last entry.
  final int owedMinor;

  /// This debt with [owedMinor] owed, as the journal holds it.
  FulizaDebt withOwed(int owedMinor) => FulizaDebt._(
    owedMinor,
    owedMinor == 0 ? null : dueAt,
    charges,
    auto,
    _chargesOn,
    _beforeOn,
    _dailyOn,
    // Owed set otherwise than M-Pesa's figures (a correction, a
    // statement): the charges no longer say what of it was drawn.
    owedMinor == this.owedMinor ? chargesConfirmedMinor : 0,
    owedMinor == 0 ? null : since,
    owedMinor == 0 ? null : _accruingFrom,
  );

  /// When [owedMinor] is due, as the last message said.
  final DateTime? dueAt;

  /// Daily charges worked out between messages, oldest first.
  final List<FulizaDailyCharge> charges;

  /// What M-Pesa's balances show Fuliza did without a message, oldest
  /// first.
  final List<FulizaAuto> auto;

  /// Daily charges on days in [month].
  int chargesIn(YearMonth month) => charges
      .where((c) => month.contains(c.date))
      .fold(0, (sum, c) => sum + c.amountMinor);
}

/// A walk of each M-Pesa wallet in [entries] that shows a Fuliza draw or
/// repayment, each as if it opened with nothing just before its first
/// entry (as [FulizaDebt.of] reads one).
List<WalletWalk> fulizaWalks(
  Iterable<LedgerEntry> entries, {
  FulizaRules? rules,
}) {
  final byAccount = <int, List<LedgerEntry>>{};
  final shows = <int>{};
  for (final e in entries) {
    (byAccount[e.accountId] ??= []).add(e);
    if (e.kind == TransactionKind.fulizaDraw ||
        e.kind == TransactionKind.fulizaRepayment) {
      shows.add(e.accountId);
    }
  }
  final walks = <WalletWalk>[];
  for (final id in shows) {
    final own = byAccount[id]!;
    var first = own.first.occurredAt;
    for (final e in own) {
      if (e.occurredAt.isBefore(first)) first = e.occurredAt;
    }
    walks.add(
      WalletWalk.of(
        AccountOpening(
          id: id,
          type: AccountType.mpesa,
          openingBalanceMinor: 0,
          openingDate: first,
          currency: own.first.currency,
        ),
        own,
        rules: rules,
      ),
    );
  }
  return walks;
}

/// What M-Pesa repaid of Fuliza from money coming in with no repayment
/// message ([FulizaAuto]), by the entry whose balance shows it.
Map<int, int> fulizaAutoRepaid(Iterable<LedgerEntry> entries) {
  final repaid = <int, int>{};
  for (final walk in fulizaWalks(entries)) {
    for (final a in walk.fuliza.auto) {
      repaid.update(
        a.entry.id,
        (v) => v + a.amountMinor,
        ifAbsent: () => a.amountMinor,
      );
    }
  }
  return repaid;
}

/// [extra] spread over the days after [from] up to and including [to],
/// each day's share in proportion to what [allowed] says it allows
/// (oldest first), the rounding on the last day that allows any; a day
/// that allows nothing (a free day) is left out. Evenly when [allowed]
/// gives no weights; all on [to] when they are the same day.
List<FulizaDailyCharge> _spread(
  int extra,
  CalendarDate from,
  CalendarDate to,
  List<int> allowed,
) {
  final days = from.daysUntil(to);
  if (days <= 0) return [FulizaDailyCharge(to, extra)];
  final total = allowed.fold(0, (sum, a) => sum + a);
  final byAllowance = total > 0 && allowed.length == days;
  final weights = byAllowance ? allowed : List.filled(days, 1);
  final weightSum = byAllowance ? total : days;
  final last = weights.lastIndexWhere((w) => w > 0);
  final shares = [for (final w in weights) extra * w ~/ weightSum];
  shares[last] += extra - shares.fold(0, (sum, s) => sum + s);
  return [
    for (var d = 1; d <= days; d++)
      if (!byAllowance || weights[d - 1] > 0)
        FulizaDailyCharge(from.addDays(d), shares[d - 1]),
  ];
}
