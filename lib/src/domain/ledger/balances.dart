import '../../core/money/money.dart';
import '../enums.dart';
import 'fuliza_debt.dart';
import 'fuliza_terms.dart';
import 'ledger_entry.dart';

/// Accounts that hold savings rather than day-to-day money.
const savingsAccountTypes = {
  AccountType.sacco,
  AccountType.moneyMarket,
  AccountType.fixedDeposit,
};

/// What the ledger needs to know to work out an account's balance.
class AccountOpening {
  AccountOpening({
    required this.id,
    required this.type,
    required this.openingBalanceMinor,
    required this.openingDate,
    String? currency,
    this.countsOnHand,
    this.openingSource,
  }) : currency = currency ?? BaseCurrency.code;

  final int id;
  final AccountType type;

  /// What it held at [openingDate]; 0 when nobody knows (see
  /// [openingKnown]).
  final int openingBalanceMinor;

  /// Where [openingBalanceMinor] came from, when that was kept.
  final BalanceSource? openingSource;

  /// Whether anyone knows what it opened with: false for a bank whose
  /// messages carry no balance and whose opening nobody set.
  bool get openingKnown => openingSource != BalanceSource.unknown;

  /// Whether the person or the bank gave [openingBalanceMinor]: the first
  /// reported balance is then checked against it, never put in its place
  /// (B2). A statement's opening is left out for now: the reader works it
  /// out from the order of the lines, which lines printed in the same
  /// minute (a Fuliza draw and its payment) can get wrong.
  bool get openingFixed => switch (openingSource) {
    BalanceSource.userSet || BalanceSource.bankReported => true,
    BalanceSource.statementImported || BalanceSource.unknown || null => false,
  };

  /// The instant [openingBalanceMinor] was true; earlier entries are ignored.
  final DateTime openingDate;
  final String currency;

  /// Whether it counts in On hand and Safe to spend, as the person set it
  /// on the account; null follows its type.
  final bool? countsOnHand;

  /// Whether it is kept apart from day-to-day money: a savings account
  /// (SACCO, money market), unless the person counts it in On hand, or any
  /// account they took out of On hand.
  bool get isSavings => !(countsOnHand ?? !savingsAccountTypes.contains(type));

  /// Whether the account can owe Fuliza: M-Pesa.
  bool get canOweFuliza => type == AccountType.mpesa;
}

/// [account]'s own entries from its opening date, oldest first.
List<LedgerEntry> _ownEntries(
  AccountOpening account,
  Iterable<LedgerEntry> entries,
) => [
  for (final entry in entries)
    if (entry.accountId == account.id &&
        entry.currency == account.currency &&
        !entry.occurredAt.isBefore(account.openingDate))
      entry,
]..sort(_chronological);

/// One unit of [currency] in minor units: how small a balance gap is for
/// the balance check to call it rounding. A warning threshold only: no
/// claimed balance becomes a checkpoint by it, and it never changes a
/// posting or a figure.
int claimToleranceMinor(String currency) {
  var minor = 1;
  for (var i = 0; i < minorUnitDigits(currency); i++) {
    minor *= 10;
  }
  return minor;
}

/// The wallet balance a trusted checkpoint states. A correction on an
/// account that can owe Fuliza holds what the person said the account is
/// worth: below zero, the wallet is empty and the rest is Fuliza owed.
int checkpointWallet(AccountOpening account, LedgerEntry checkpoint) {
  final stated = checkpoint.balanceAfterMinor!;
  if (checkpoint.isCorrection && account.canOweFuliza && stated < 0) return 0;
  return stated;
}

/// Whether the person confirmed [e]'s balance with a correction at the same
/// instant, just after it, among its account's entries [own]: "It's just a
/// correction" for a gap between two balances printed in the same minute,
/// which leave no time between them for the correction. The gap at [e] is
/// then their own figure: the balance check finds none, and the journal
/// posts it to Balance corrections.
bool confirmedByCorrection(
  LedgerEntry e,
  Iterable<LedgerEntry> own,
  AccountOpening account,
) => confirmingCorrection(e, own, account) != null;

/// The correction that confirmed [e]'s balance (see
/// [confirmedByCorrection]), or null: the first such, in order.
LedgerEntry? confirmingCorrection(
  LedgerEntry e,
  Iterable<LedgerEntry> own,
  AccountOpening account,
) {
  if (e.isCorrection || e.balanceAfterMinor == null) return null;
  LedgerEntry? first;
  for (final c in own) {
    if (c.isCorrection &&
        c.balanceAfterMinor != null &&
        c.occurredAt.isAtSameMomentAs(e.occurredAt) &&
        c.order > e.order &&
        checkpointWallet(account, c) == checkpointWallet(account, e) &&
        (first == null || c.order < first.order)) {
      first = c;
    }
  }
  return first;
}

/// One account's entries as balances read them: what each changes the
/// wallet by, the wallet balance at each checkpoint and, for M-Pesa, the
/// Fuliza debt.
class WalletWalk {
  WalletWalk._(
    this.account,
    this.entries,
    this._funded,
    this._fundedBy,
    this._adjust,
    this.checkpoints,
    this._repaidBy,
    this._suggested,
  );

  /// Walks [account]'s entries in [all].
  ///
  /// A balance a parser rule or statement reported, or one the person set,
  /// is a checkpoint. A balance the reader found or the person typed while
  /// checking a message is only a claim: it becomes a checkpoint when it is
  /// exactly the last checkpoint (or the opening balance) plus the entries
  /// since, and is otherwise left out, so any difference stays a gap.
  ///
  /// On M-Pesa the walk also keeps the Fuliza debt ([fuliza]), and reads
  /// what M-Pesa's balances show Fuliza did:
  ///
  /// * Money in while Fuliza is owed, whose balance is lower than the
  ///   wallet plus the amount: M-Pesa kept the difference to repay Fuliza
  ///   (up to what is owed). Its repayment message, when read too, is the
  ///   same event when both print one code, or when the money in's balance
  ///   is short by exactly the repayment.
  /// * A payment that leaves the wallet at 0 though it took more than the
  ///   wallet held, with no Fuliza draw message, is not taken for a draw:
  ///   nothing says it was Fuliza, so its gap stays to be sorted (D8).
  /// * A message saying nothing is owed to Fuliza clears what is owed.
  ///   A reported balance above 0 alone never does (owner decision, 23
  ///   Dec 2026, D-wallet): what is owed stays, and the balance check
  ///   shows whatever the wallet gained from nowhere as a gap.
  ///
  /// [rules] are Fuliza's price lists ([fulizaRules] when not given).
  factory WalletWalk.of(
    AccountOpening account,
    Iterable<LedgerEntry> all, {
    FulizaRules? rules,
  }) {
    var own = _ownEntries(account, all);
    final fuliza = account.canOweFuliza;
    final funded = <int>{};
    final fundedBy = <int, int>{};
    final byId = {for (final e in own) e.id: e};
    for (final MapEntry(key: drawId, value: paymentId) in _pairDraws(
      own,
    ).entries) {
      funded.add(drawId);
      fundedBy.update(
        paymentId,
        (sum) => sum + byId[drawId]!.signedMinor,
        ifAbsent: () => byId[drawId]!.signedMinor,
      );
    }

    // A repayment message and the money in M-Pesa took it from are one
    // event (audit D3, D4, D5). One receipt code on both decides. Without
    // it, they pair only when the money in's balance proves it: it prints
    // the repayment's balance and is short of the balance before it, plus
    // its own amount, by exactly the repayment. Being near in time with
    // the same balance alone only suggests the pair
    // ([suggestedRepaymentFor]).
    final repaidBy = <int, LedgerEntry>{};
    final repaying = <int, LedgerEntry>{};
    final suggested = <int, LedgerEntry>{};
    // A repayment that came off money in printing the balance before it
    // (balance before + money in, less the repayment, is the repayment's
    // balance): counted just after that money in, whichever message came
    // first (Phase 3, R-3). By the repayment's id.
    final follows = <int, LedgerEntry>{};
    bool printsBefore(LedgerEntry i, LedgerEntry r) =>
        i.balanceAfterMinor != null &&
        r.balanceAfterMinor != null &&
        i.balanceAfterMinor == r.balanceAfterMinor! + r.amountMinor;
    // Read first, the repayment moves only past messages that print no
    // balance: one printed between the two would contradict the order.
    bool readFirst(LedgerEntry i, LedgerEntry r) {
      final from = own.indexOf(r);
      final to = own.indexOf(i);
      if (from > to) return false;
      for (var k = from + 1; k < to; k++) {
        if (own[k].balanceAfterMinor != null) return false;
      }
      return true;
    }

    if (fuliza) {
      final repayments = [
        for (final r in own)
          if (r.kind == TransactionKind.fulizaRepayment) r,
      ];
      Duration apartOf(LedgerEntry i, LedgerEntry r) =>
          i.occurredAt.difference(r.occurredAt).abs();
      for (final r in repayments) {
        final code = _codeOf(r);
        if (code == null) continue;
        for (final i in own) {
          if (_mayRepayFuliza(i) &&
              !repaidBy.containsKey(i.id) &&
              _codeOf(i) == code &&
              apartOf(i, r) <= fulizaWindows.repaidWithin) {
            if (printsBefore(i, r)) {
              // Counted on its own, just after the money in.
              if (readFirst(i, r)) follows[r.id] = i;
            } else {
              repaidBy[i.id] = r;
              repaying[r.id] = i;
            }
            break;
          }
        }
      }
      for (final r in repayments) {
        if (repaying.containsKey(r.id) || follows.containsKey(r.id)) continue;
        final balance = r.balanceAfterMinor ?? r.claimedBalanceMinor;
        if (balance == null) continue;
        LedgerEntry? best;
        LedgerEntry? hint;
        for (final i in own) {
          if (!_mayRepayFuliza(i) ||
              i.balanceAfterMinor != balance ||
              repaidBy.containsKey(i.id)) {
            continue;
          }
          final apart = apartOf(i, r);
          if (apart > fulizaWindows.repaidWithin) continue;
          final proven =
              _shortfall(account, own, i, r, funded, fundedBy, repaying) ==
              r.amountMinor;
          if (proven) {
            if (best == null || apart < apartOf(best, r)) best = i;
          } else if (hint == null || apart < apartOf(hint, r)) {
            hint = i;
          }
        }
        if (best != null) {
          repaidBy[best.id] = r;
          repaying[r.id] = best;
          continue;
        }
        // The money in printed the balance before the repayment: proven
        // when that balance is exactly the one before it plus its amount.
        LedgerEntry? before;
        for (final i in own) {
          if (!_mayRepayFuliza(i) ||
              repaidBy.containsKey(i.id) ||
              follows.values.contains(i) ||
              !printsBefore(i, r) ||
              !readFirst(i, r)) {
            continue;
          }
          final apart = apartOf(i, r);
          if (apart > fulizaWindows.repaidWithin) continue;
          if (_shortfall(account, own, i, r, funded, fundedBy, repaying) != 0) {
            continue;
          }
          if (before == null || apart < apartOf(before, r)) before = i;
        }
        if (before != null) {
          follows[r.id] = before;
        } else if (hint != null) {
          suggested[r.id] = hint;
        }
      }
      if (follows.isNotEmpty) {
        final after = <int, List<LedgerEntry>>{};
        for (final r in own) {
          if (follows[r.id] case final i?) (after[i.id] ??= []).add(r);
        }
        own = [
          for (final e in own)
            if (!follows.containsKey(e.id)) ...[e, ...?after[e.id]],
        ];
      }
    }

    final adjust = <int, int>{};
    final walk = WalletWalk._(
      account,
      own,
      funded,
      fundedBy,
      adjust,
      {},
      repaidBy,
      suggested,
    );
    final book = FulizaBook(rules);
    final done = <int>{};
    LedgerEntry? lastRepayment;
    // What each repayment paid beyond the Fuliza the walk knew was owed:
    // only that much can be a draw whose message came after it.
    final beyond = <int, int>{};
    var running = account.openingBalanceMinor;
    for (final e in own) {
      var reported = e.balanceAfterMinor;
      if (fuliza) {
        if (e.kind == TransactionKind.fulizaDraw) {
          // A draw whose message came just after a repayment that paid
          // more than was known to be owed, enough for its total, was
          // cleared by that repayment. A total the repayment does not
          // explain, by even one minor unit, is a new draw: M-Pesa's own
          // statement of what is owed. What the repayment paid beyond the
          // total stays unexplained, in Not yet sorted.
          final r = lastRepayment;
          final total = e.owedAfterMinor;
          final alreadyRepaid =
              r != null &&
              total != null &&
              !funded.contains(e.id) &&
              e.occurredAt.difference(r.occurredAt) <=
                  fulizaWindows.repaidWithin &&
              total <= (beyond[r.id] ?? 0);
          if (!alreadyRepaid) book.draw(e);
        } else if (e.kind == TransactionKind.fulizaRepayment) {
          lastRepayment = e;
          final inflow = repaying[e.id];
          if (inflow == null) {
            beyond[e.id] = e.amountMinor - book.owedMinor;
            book.repay(e, atId: e.id);
          } else {
            // Counted with the money it came from.
            adjust[e.id] = e.amountMinor;
            // Before that money, its balance is not yet true.
            if (!done.contains(inflow.id)) reported = null;
          }
        }
      }
      var delta = walk._base(e) + walk.fundedBy(e) + (adjust[e.id] ?? 0);
      if (fuliza && !e.isCorrection && e.balanceAfterMinor != null) {
        final balance = e.balanceAfterMinor!;
        final expected = running + delta;
        if (_mayRepayFuliza(e)) {
          final r = repaidBy[e.id];
          if (r != null) {
            beyond[r.id] = r.amountMinor - book.owedMinor;
            book.repay(r, atId: e.id);
            lastRepayment = r;
            adjust[e.id] = -r.amountMinor;
            delta -= r.amountMinor;
          } else if (book.owedMinor > 0 && expected - balance > 0) {
            final owed = book.owedMinor;
            final short = expected - balance;
            final paid = short < owed ? short : owed;
            book.repaidFrom(e, paid);
            adjust[e.id] = -paid;
            delta -= paid;
          }
        }
        done.add(e.id);
      }
      running += delta;
      if (reported != null) {
        final wallet = checkpointWallet(account, e);
        // A payment that left the wallet at nothing having taken more than
        // it held, with no draw message to pay for it (audit P4, P5).
        if (fuliza &&
            !e.isCorrection &&
            e.isOutflow &&
            e.kind != TransactionKind.fulizaRepayment &&
            wallet == 0 &&
            running < 0) {
          book.unpaidFrom(e, -running);
        }
        running = wallet;
        walk.checkpoints[e.id] = running;
        // Money in the wallet alone never clears Fuliza (owner decision,
        // 23 Dec 2026, D-wallet): what is owed comes off only on a
        // repayment message, a message saying nothing is owed, or a
        // balance showing M-Pesa kept exactly that from money in
        // ([FulizaBook.repaidFrom]).
        if (fuliza && e.isCorrection) book.correction(e);
      } else if (e.claimedBalanceMinor case final claimed?
          when e.balanceAfterMinor == null && claimed == running) {
        running = claimed;
        walk.checkpoints[e.id] = claimed;
      }
      if (fuliza &&
          !e.isCorrection &&
          e.kind != TransactionKind.fulizaDraw &&
          e.kind != TransactionKind.fulizaRepayment &&
          e.owedAfterMinor == 0) {
        book.statedNothingOwed(e);
      }
      walk._owedAfter[e.id] = book.owedMinor;
    }
    walk.fuliza = book.result();
    return walk;
  }

  final AccountOpening account;

  /// The account's own entries from its opening date, oldest first, except
  /// that a Fuliza repayment taken from money in that printed the balance
  /// before it comes just after that money in, though its message came
  /// first (Phase 3, R-3).
  final List<LedgerEntry> entries;
  final Set<int> _funded;
  final Map<int, int> _fundedBy;

  /// What Fuliza changed an entry's effect on the wallet by.
  final Map<int, int> _adjust;

  /// Fuliza drawn to fund the payment that reported balance [e]: in that
  /// balance already, though its message came just after.
  int fundedBy(LedgerEntry e) => _fundedBy[e.id] ?? 0;

  /// The wallet balance after each checkpoint, by entry id.
  final Map<int, int> checkpoints;

  /// Fuliza repayment messages counted with the money in they came from,
  /// by the money in's id.
  final Map<int, LedgerEntry> _repaidBy;

  final _owedAfter = <int, int>{};

  /// Whether Fuliza draw [e] funded the payment just before it, so it adds
  /// nothing to the wallet itself (see [fundedBy]).
  bool isFunded(LedgerEntry e) => _funded.contains(e.id);

  /// The Fuliza repayment message counted with money in [e], if any.
  LedgerEntry? repaidWith(LedgerEntry e) => _repaidBy[e.id];

  /// Repayment messages that may be the same event as a money in, by the
  /// repayment's id: near in time with the same balance, but neither a
  /// shared code nor the balances prove it, so each counts on its own.
  final Map<int, LedgerEntry> _suggested;

  /// The money in Fuliza repayment [r] may have been taken from, when only
  /// time and balance suggest it (see [WalletWalk.of]); null otherwise.
  LedgerEntry? suggestedRepaymentFor(LedgerEntry r) => _suggested[r.id];

  /// Fuliza owed once [e] is counted: zero for accounts that cannot owe
  /// Fuliza, and for entries the walk did not count.
  int owedAfter(LedgerEntry e) => _owedAfter[e.id] ?? 0;

  /// Fuliza owed just before [e] is counted: what the entry before it left
  /// owed, or nothing for the first.
  int owedBefore(LedgerEntry e) {
    final i = entries.indexWhere((x) => x.id == e.id);
    return i > 0 ? owedAfter(entries[i - 1]) : 0;
  }

  /// The Fuliza debt after the entries; nothing for other accounts.
  late final FulizaDebt fuliza;

  int _base(LedgerEntry e) {
    if (e.kind == TransactionKind.fulizaDraw) {
      return _funded.contains(e.id) ? 0 : e.signedMinor;
    }
    return e.signedMinor - e.feeMinor;
  }

  /// What [e] changes the wallet by. A Fuliza draw adds its amount, but its
  /// access fee is owed to Fuliza; a draw just after a reported balance
  /// funded the payment that reported it, so it adds nothing. Money in that
  /// M-Pesa kept for Fuliza adds only what reached the wallet, and a payment
  /// Fuliza covered takes only what the wallet held.
  int change(LedgerEntry e) => _base(e) + (_adjust[e.id] ?? 0);

  bool isCheckpoint(LedgerEntry e) => checkpoints.containsKey(e.id);
}

/// Money in that M-Pesa would use to repay Fuliza first.
bool _mayRepayFuliza(LedgerEntry e) =>
    e.isInflow &&
    !e.isCorrection &&
    e.kind != TransactionKind.fulizaDraw &&
    e.kind != TransactionKind.fulizaRepayment;

/// Whether a repayment message of its own comes just after [e], as on a
/// statement, where the money in shows the balance before the repayment.
String? _codeOf(LedgerEntry e) {
  final code = e.receiptNo?.trim().toUpperCase();
  return (code?.isEmpty ?? true) ? null : code;
}

/// What money in [i]'s reported balance is short of the balance before it
/// plus what [i] brought: what M-Pesa kept of it. Null when nothing proves
/// the balance before it: no earlier reported balance and an opening
/// nobody gave, or a repayment message in between that is neither counted
/// with its money in ([repaying]) nor prints a balance. [r] is the
/// repayment being matched, left out wherever it falls.
int? _shortfall(
  AccountOpening account,
  List<LedgerEntry> own,
  LedgerEntry i,
  LedgerEntry r,
  Set<int> funded,
  Map<int, int> fundedBy,
  Map<int, LedgerEntry> repaying,
) {
  int delta(LedgerEntry e) {
    if (e.kind == TransactionKind.fulizaDraw) {
      return funded.contains(e.id) ? 0 : e.signedMinor;
    }
    return e.signedMinor - e.feeMinor + (fundedBy[e.id] ?? 0);
  }

  final at = own.indexOf(i);
  int? before;
  var since = 0;
  for (var k = at - 1; k >= 0; k--) {
    final p = own[k];
    if (p.id == r.id) continue;
    if (p.kind == TransactionKind.fulizaRepayment) {
      // Counted with its money in, it moves nothing.
      if (repaying.containsKey(p.id)) continue;
      if (p.balanceAfterMinor == null) return null;
    }
    if (p.balanceAfterMinor != null) {
      before = checkpointWallet(account, p);
      break;
    }
    since += delta(p);
  }
  if (before == null) {
    if (!account.openingFixed) return null;
    before = account.openingBalanceMinor;
  }
  return before + since + delta(i) - i.balanceAfterMinor!;
}

/// Each Fuliza draw paired with the payment it funded, draw id to payment
/// id. The two print one code, so a code decides first. Without one, the
/// payment is one that left the wallet at 0 (or that Fuliza paid in full),
/// took at least the draw, and came within [FulizaWindows.fundedWithin] of
/// it on either side, as a notice can be stamped before its payment; the
/// nearest wins. Money in never pairs: a draw no payment explains adds to
/// the wallet on its own.
Map<int, int> _pairDraws(List<LedgerEntry> own) {
  bool pays(LedgerEntry p) =>
      p.isOutflow &&
      !p.isCorrection &&
      p.kind != TransactionKind.fulizaDraw &&
      p.kind != TransactionKind.fulizaRepayment;
  String? codeOf(LedgerEntry e) =>
      (e.receiptNo?.isEmpty ?? true) ? null : e.receiptNo;
  final draws = [
    for (final e in own)
      if (e.kind == TransactionKind.fulizaDraw) e,
  ];
  final pairs = <int, int>{};
  final taken = <int>{};
  for (final d in draws) {
    final code = codeOf(d);
    if (code == null) continue;
    for (final p in own) {
      if (pays(p) && !taken.contains(p.id) && codeOf(p) == code) {
        pairs[d.id] = p.id;
        taken.add(p.id);
        break;
      }
    }
  }
  for (final d in draws) {
    if (pairs.containsKey(d.id)) continue;
    LedgerEntry? best;
    Duration? bestApart;
    for (final p in own) {
      if (!pays(p) || taken.contains(p.id)) continue;
      final codes = (codeOf(d), codeOf(p));
      if (codes case (final a?, final b?) when a != b) continue;
      final apart = p.occurredAt.difference(d.occurredAt).abs();
      if (apart > fulizaWindows.fundedWithin) continue;
      final emptied = (p.balanceAfterMinor ?? p.claimedBalanceMinor) == 0;
      if (!emptied && d.amountMinor != p.amountMinor) continue;
      if (p.amountMinor + p.feeMinor < d.amountMinor) continue;
      if (bestApart == null || apart < bestApart) {
        best = p;
        bestApart = apart;
      }
    }
    if (best != null) {
      pairs[d.id] = best.id;
      taken.add(best.id);
    }
  }
  return pairs;
}

int _chronological(LedgerEntry a, LedgerEntry b) {
  final byTime = a.occurredAt.compareTo(b.occurredAt);
  return byTime != 0 ? byTime : a.order.compareTo(b.order);
}
