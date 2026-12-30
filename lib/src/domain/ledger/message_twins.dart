import '../enums.dart';
import 'ledger_entry.dart';

/// How far apart two messages about the same money may be when only one of
/// them prints a reference. A bank's plain alert ("your acc ... has been
/// debited") and its own confirmation of the same transfer arrive minutes
/// apart (one when the transfer starts, one when it completes); fifteen
/// minutes covers a slow transfer while two separate payments of exactly
/// the same amount on one account in that time stay rare.
const twinWindow = Duration(minutes: 15);

/// How far apart two messages printing the same reference may be: a bank's
/// confirmation of an M-Pesa payment and M-Pesa's own message.
const sameReceiptWindow = Duration(days: 1);

/// What [twinMatch] compares about one stored or incoming message.
class TwinFacts {
  const TwinFacts({
    required this.at,
    required this.amountMinor,
    required this.direction,
    required this.currency,
    required this.kind,
    this.receipt,
    this.messageHash,
    this.twinHash,
    this.counterpartyName,
    this.readBy,
  });

  final DateTime at;
  final int amountMinor;
  final TransactionDirection direction;
  final String currency;
  final TransactionKind kind;
  final String? receipt;
  final String? messageHash;

  /// The message already merged into this one, for a stored row.
  final String? twinHash;

  /// The other party's name as the message printed it.
  final String? counterpartyName;

  /// The readers that read the message, such as `0.3.0 kcb@0.2.0`
  /// (see [packOf]).
  final String? readBy;
}

/// The pack that read a message, from its transaction's `readBy` such as
/// `0.3.0 kcb@0.2.0`; null when the bundled readers did not read it.
String? packOf(String? readBy) {
  if (readBy == null) return null;
  final parts = readBy.trim().split(' ');
  if (parts.length < 2) return null;
  final at = parts[1].indexOf('@');
  final pack = at < 0 ? parts[1] : parts[1].substring(0, at);
  return pack.isEmpty ? null : pack;
}

/// A bank whose pack reads a message about money reaching an M-Pesa wallet
/// from an account with it, and puts it on M-Pesa (the pack's `institution:
/// mpesa` rules for money in): KCB's "... received from MARY WAMBUI DOE -
/// 987****654 ... via KCB". Such a message is only a notice; M-Pesa's own
/// message for the same money is the wallet's record.
class WalletNotice {
  const WalletNotice({required this.mpesaNames});

  /// The first word M-Pesa's own message prints for the bank as the sender
  /// ("You have received Ksh2,500.00 from KCB 1 522522"), upper case.
  final Set<String> mpesaNames;
}

/// Every pack that sends such notices, by pack id (decision 0030): one
/// entry per pack with an `institution: mpesa` rule for money in. A test
/// checks this table against the bundled packs, so a pack that gains a
/// notice rule gains an entry here.
const walletNotices = <String, WalletNotice>{
  'kcb': WalletNotice(mpesaNames: {'KCB'}),
};

/// The packs in [walletNotices].
Set<String> get walletNoticeBanks => walletNotices.keys.toSet();

/// The packs whose banks send a plain account alert and a confirmation
/// with a reference for one payment, by pack id: KCB's account debit and
/// its completion. Elsewhere a plain alert of the same amount minutes from
/// a payment with a code is another payment (A6).
const alertTwinPacks = {'kcb'};

/// The packs whose banks send a card payment in another currency and a
/// separate account debit for it, by pack id: KCB's. Elsewhere a payment
/// in the account's currency near a card payment abroad is another payment,
/// whatever its amount (A12).
const cardTwinPacks = {'kcb'};

/// Whether [receipt] is shaped as an M-Pesa receipt: ten letters and digits,
/// such as `TJA0000001`. Banks print longer references.
bool isMpesaReceipt(String? receipt) =>
    RegExp(r'^[A-Z0-9]{10}$').hasMatch(receipt?.trim().toUpperCase() ?? '');

/// Why two messages on one account are taken to be the same money.
enum TwinMatch {
  /// Both print the same reference.
  receipt,

  /// One prints a reference and the other, a plain account alert, does not.
  alert,

  /// Money from a bank account into M-Pesa, told by both: the bank's
  /// notice ("... received from JANE DOE - 123****890 via KCB") and
  /// M-Pesa's own message, which names the bank ("... You have received
  /// Ksh2,500.00 from KCB 1 522522") or the person who sent it. Each prints
  /// its own reference, so they never share one.
  walletCredit,
}

/// Whether [incoming], a new message on the same account as [stored], is
/// about the same money, and why; null when they are two transactions.
///
/// Both must be messages, the same way, the same amount and currency.
/// Then:
///
/// * both print a reference: the same money only when it is the same
///   reference, within [sameReceiptWindow]. Different references are
///   different payments, except for [TwinMatch.walletCredit]: money in
///   that a bank's pack read as a notice on M-Pesa (KCB's "received from
///   ... via KCB") and money M-Pesa's own message says was received from
///   the bank or the same sender ([walletCreditNamesAgree]), within
///   [twinWindow], and [stored] not already merged with another message;
/// * one prints a reference: the same money when both came from one pack
///   in [alertTwinPacks], they are within [twinWindow], the one without is
///   a plain alert (or the same kind), and
///   [stored] has not already taken a twin, so a second alert for the same
///   amount stays a payment of its own;
/// * neither prints one: never merged. Two plain alerts for the same amount
///   minutes apart are two payments.
TwinMatch? twinMatch(TwinFacts stored, TwinFacts incoming) {
  final storedHash = stored.messageHash;
  final incomingHash = incoming.messageHash;
  if (storedHash == null || incomingHash == null) return null;
  if (storedHash == incomingHash) return null;
  if (stored.direction != incoming.direction ||
      stored.amountMinor != incoming.amountMinor ||
      stored.currency != incoming.currency) {
    return null;
  }
  final gap = stored.at.difference(incoming.at).abs();
  final a = _reference(stored.receipt);
  final b = _reference(incoming.receipt);
  if (a != null && b != null) {
    if (a == b) return gap <= sameReceiptWindow ? TwinMatch.receipt : null;
    if (gap > twinWindow) return null;
    if (stored.twinHash != null && stored.twinHash != incomingHash) {
      return null;
    }
    final walletFirst = walletCreditSide(stored, incoming);
    if (walletFirst == null) return null;
    final (wallet, notice) = walletFirst
        ? (stored, incoming)
        : (incoming, stored);
    // M-Pesa names the bank or the same sender: one who is not the
    // notice's sender sent other money.
    return wallet.counterpartyName == null ||
            walletCreditNamesAgree(wallet, notice)
        ? TwinMatch.walletCredit
        : null;
  }
  if (a == null && b == null) return null;
  if (gap > twinWindow) return null;
  if (stored.twinHash != null && stored.twinHash != incomingHash) return null;
  final plain = a == null ? stored : incoming;
  final rich = a == null ? incoming : stored;
  final pack = packOf(plain.readBy);
  if (!alertTwinPacks.contains(pack) || packOf(rich.readBy) != pack) {
    return null;
  }
  if (plain.kind != TransactionKind.bank && plain.kind != rich.kind) {
    return null;
  }
  return TwinMatch.alert;
}

/// For two messages about money into M-Pesa from a bank account (see
/// [TwinMatch.walletCredit]): true when [first] is M-Pesa's own message
/// and [second] the bank's notice, false the other way, null when they are
/// not such a pair.
///
/// M-Pesa's message is money received that the M-Pesa pack read (or, read
/// before readers were recorded, that prints an M-Pesa receipt); the
/// notice is money in that a pack in [walletNoticeBanks] read. M-Pesa's
/// message names the bank ("from KCB 1 522522") or the sender; [twinMatch]
/// checks that name.
bool? walletCreditSide(TwinFacts first, TwinFacts second) {
  if (first.direction != TransactionDirection.inflow ||
      second.direction != TransactionDirection.inflow) {
    return null;
  }
  bool isWallet(TwinFacts f) =>
      f.kind == TransactionKind.received &&
      switch (packOf(f.readBy)) {
        'mpesa' => true,
        null => f.readBy == null && isMpesaReceipt(f.receipt),
        _ => false,
      };
  bool isNotice(TwinFacts f) =>
      walletNoticeBanks.contains(packOf(f.readBy)) &&
      (f.kind == TransactionKind.received || f.kind == TransactionKind.bank);

  if (isWallet(first) && isNotice(second)) return true;
  if (isWallet(second) && isNotice(first)) return false;
  return null;
}

/// Whether M-Pesa's message [wallet] and the bank's notice [notice] about
/// money into M-Pesa name the same sender, or M-Pesa names the bank: the
/// better pair when two M-Pesa messages of the same amount are near one
/// notice.
bool walletCreditNamesAgree(TwinFacts wallet, TwinFacts notice) {
  List<String> words(String? name) => [
    for (final w in (name ?? '').toUpperCase().split(RegExp(r'[^A-Z0-9*]+')))
      if (w.length > 1 && !w.contains('*') && !RegExp(r'^\d+$').hasMatch(w)) w,
  ];
  final printed = words(wallet.counterpartyName);
  if (printed.isEmpty) return false;
  final names = walletNotices[packOf(notice.readBy)]?.mpesaNames ?? const {};
  if (names.contains(printed.first)) return true;
  return printed
      .toSet()
      .intersection(words(notice.counterpartyName).toSet())
      .isNotEmpty;
}

String? _reference(String? receipt) {
  final r = receipt?.trim().toUpperCase();
  return r == null || r.isEmpty ? null : r;
}

/// How far the rate a card payment and its account debit imply may be from
/// the day's rate for the two to be asked about as maybe one payment: 10%,
/// room for a bank's conversion margin and fees. A warning threshold only:
/// it never merges anything ([cardAmountsClose], A12). Own transfers
/// across currencies use it as their own allowance
/// (cross_currency_transfers.dart).
const cardRateToleranceBasisPoints = 1000;

/// Whether a card payment of [foreignInBase] (its amount in another
/// currency, shown in the base currency at the day's rate) and an account
/// debit of [accountInBase] are the same money by amount: exactly equal in
/// minor units, the day's rate to the cent. Only then may the two be taken
/// as one payment without a shared reference (A12): a USD 50 payment
/// (about KES 6,450) is not an unrelated KES 6,000 debit near it.
bool cardAmountsAgree({
  required int foreignInBase,
  required int accountInBase,
}) => foreignInBase > 0 && foreignInBase == accountInBase;

/// Whether the two amounts of [cardAmountsAgree] are within
/// [cardRateToleranceBasisPoints] of each other: close enough to ask the
/// person whether they are one payment, never to merge them.
bool cardAmountsClose({
  required int foreignInBase,
  required int accountInBase,
}) {
  if (foreignInBase <= 0 || accountInBase <= 0) return false;
  final gap = (foreignInBase - accountInBase).abs();
  return gap * 10000 <= accountInBase * cardRateToleranceBasisPoints;
}

/// Whether [a] and [b] may be one card payment kept as two (A12): on one
/// account, both money out, one in another currency than the account's
/// (shown at its day's rate) and one not, with amounts
/// [cardAmountsClose], within [twinWindow] of each other (the same day
/// when either came from a statement, which prints only dates), and no
/// two references that differ. Asked about as a likely duplicate; never
/// merged on this alone.
bool mayBeCardTwins(LedgerEntry a, LedgerEntry b) {
  if (a.id == b.id ||
      a.accountId != b.accountId ||
      a.direction != TransactionDirection.outflow ||
      b.direction != TransactionDirection.outflow ||
      a.currency != b.currency) {
    return false;
  }
  bool foreign(LedgerEntry e) =>
      e.originalCurrency != null && e.originalCurrency != e.currency;
  if (foreign(a) == foreign(b)) return false;
  final ra = _reference(a.receiptNo);
  final rb = _reference(b.receiptNo);
  if (ra != null && rb != null && ra != rb) return false;
  final near =
      a.source == TransactionSource.statement ||
          b.source == TransactionSource.statement
      ? a.date == b.date
      : a.occurredAt.difference(b.occurredAt).abs() <= twinWindow;
  if (!near) return false;
  final (card, debit) = foreign(a) ? (a, b) : (b, a);
  return cardAmountsClose(
    foreignInBase: card.amountMinor,
    accountInBase: debit.amountMinor,
  );
}

/// Whether [card] and [debit] may be one card payment when no rate was kept
/// for their day (Phase 2, L-9): on one account in [accountCurrency], both
/// money out and in no pair, [card] left in another currency with no rate
/// to show it in the account's, nor one the person got, and [debit] in the
/// account's own, within [twinWindow] of each other (the same day when
/// either came from a statement), and no two references that differ. Their
/// amounts cannot be checked against each other: asked about, never merged
/// on this.
bool mayBeUnratedCardTwins(
  LedgerEntry card,
  LedgerEntry debit, {
  required String accountCurrency,
}) {
  if (card.id == debit.id ||
      card.accountId != debit.accountId ||
      card.direction != TransactionDirection.outflow ||
      debit.direction != TransactionDirection.outflow ||
      card.transferPairId != null ||
      debit.transferPairId != null) {
    return false;
  }
  final unrated =
      card.currency != accountCurrency &&
      card.originalCurrency == null &&
      card.gotRateMicros == null;
  final plain =
      debit.currency == accountCurrency && debit.originalCurrency == null;
  if (!unrated || !plain) return false;
  final rc = _reference(card.receiptNo);
  final rd = _reference(debit.receiptNo);
  if (rc != null && rd != null && rc != rd) return false;
  return card.source == TransactionSource.statement ||
          debit.source == TransactionSource.statement
      ? card.date == debit.date
      : card.occurredAt.difference(debit.occurredAt).abs() <= twinWindow;
}

/// The pairs of [entries] that [mayBeUnratedCardTwins] (L-9), each card
/// payment with the nearest debit not already paired, leaving out pairs
/// [answered] says the person kept as two. [accountCurrency] gives each
/// account's currency; an account it does not know is skipped.
List<({LedgerEntry card, LedgerEntry debit})> unratedCardPairs(
  Iterable<LedgerEntry> entries, {
  required Map<int, String> accountCurrency,
  required bool Function(int a, int b) answered,
}) {
  final cards = <LedgerEntry>[];
  final debits = <int, List<LedgerEntry>>{};
  for (final e in entries) {
    final currency = accountCurrency[e.accountId];
    if (currency == null || e.direction != TransactionDirection.outflow) {
      continue;
    }
    if (e.currency != currency) {
      if (e.originalCurrency == null && e.gotRateMicros == null) cards.add(e);
    } else if (e.originalCurrency == null) {
      (debits[e.accountId] ??= []).add(e);
    }
  }
  if (cards.isEmpty) return const [];
  for (final list in debits.values) {
    list.sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  }
  cards.sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  final used = <int>{};
  final pairs = <({LedgerEntry card, LedgerEntry debit})>[];
  for (final card in cards) {
    final list = debits[card.accountId];
    if (list == null) continue;
    // A statement row may be a day away by the clock: look a day each way.
    final from = card.occurredAt.subtract(const Duration(days: 1));
    final to = card.occurredAt.add(const Duration(days: 1));
    var lo = 0;
    var hi = list.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (list[mid].occurredAt.isBefore(from)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    LedgerEntry? best;
    for (var i = lo; i < list.length && !list[i].occurredAt.isAfter(to); i++) {
      final debit = list[i];
      if (used.contains(debit.id) ||
          answered(card.id, debit.id) ||
          !mayBeUnratedCardTwins(
            card,
            debit,
            accountCurrency: accountCurrency[card.accountId]!,
          )) {
        continue;
      }
      if (best == null ||
          debit.occurredAt.difference(card.occurredAt).abs() <
              best.occurredAt.difference(card.occurredAt).abs()) {
        best = debit;
      }
    }
    if (best != null) {
      used.add(best.id);
      pairs.add((card: card, debit: best));
    }
  }
  return pairs;
}
