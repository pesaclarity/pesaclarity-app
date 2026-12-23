import '../enums.dart';
import '../ledger/ledger_entry.dart';
import '../payees/payee_identifier.dart';

/// How far a payment message's time may be from the record it pays for. A
/// customer may pay just before the owner keys in the sale, or a little
/// after.
const saleMatchWindow = Duration(hours: 3);

/// What a waiting payment is for.
enum WaitingKind {
  /// Part of a sale: money in.
  sale,

  /// Stock or a cost bought: money out.
  bought,

  /// A customer paying what they owe: money in.
  gotPaid,

  /// Paying a supplier: money out.
  paid,

  /// The owner paying themselves into Personal: money out.
  paidYourself,

  /// Personal's side of Pay yourself: money in.
  payFromBusiness,

  /// Change sent back by M-Pesa or bank to a customer who paid too much:
  /// money out, taken off the sale.
  change,

  /// The owner putting their own money into the business (decision 0027,
  /// Put money in): money in.
  putIn,

  /// Personal's side of Put money in: money out.
  putIntoBusiness;

  bool get isInflow =>
      this == sale ||
      this == gotPaid ||
      this == payFromBusiness ||
      this == putIn;
}

/// An M-Pesa or bank payment recorded on the phone, waiting for its
/// message.
class WaitingPayment {
  const WaitingPayment({
    required this.id,
    required this.kind,
    required this.method,
    required this.amountMinor,
    required this.currency,
    required this.at,
    required this.categoryId,
    this.note,
    this.party,
    this.phone,
    this.reference,
  });

  /// The sale payment's id for a sale, else the record's id.
  final int id;
  final WaitingKind kind;
  final SalePaymentMethod method;
  final int amountMinor;
  final String currency;
  final DateTime at;

  /// The category the message is filed under once matched.
  final int categoryId;
  final String? note;

  /// The customer or supplier, as named.
  final String? party;

  /// [party]'s phone, as kept with their contact, when known.
  final String? phone;

  /// A receipt code or reference the person gave for the payment; a
  /// code typed in [note] counts too.
  final String? reference;

  /// The same record, with [party]'s [phone] (and a [party] when it had
  /// none).
  WaitingPayment withParty({String? party, String? phone}) => WaitingPayment(
    id: id,
    kind: kind,
    method: method,
    amountMinor: amountMinor,
    currency: currency,
    at: at,
    categoryId: categoryId,
    note: note,
    party: this.party ?? party,
    phone: this.phone ?? phone,
    reference: reference,
  );

  @override
  bool operator ==(Object other) =>
      other is WaitingPayment && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// The account types a payment by [method] moves through; empty for cash
/// and credit, which never wait for a message.
Set<AccountType> accountTypesFor(SalePaymentMethod method) => switch (method) {
  SalePaymentMethod.mpesa => {AccountType.mpesa},
  SalePaymentMethod.bank => {AccountType.bank},
  SalePaymentMethod.cash || SalePaymentMethod.credit => const {},
};

/// Pairs each of [waiting], oldest first, with the payment message in
/// [entries] that is proved to pay for it (owner decision, 23 Dec 2026,
/// DB-19). A message can pay for a record when it has the same direction,
/// exact amount and currency, is on an account of the right type, within
/// [saleMatchWindow] of the record, and is not filed under another
/// category ([paymentCandidates]). Of those it matches only on proof:
///
/// * its receipt code is the record's reference, or typed in its note; or
/// * the payer or payee on the message is the record's customer or
///   supplier: by phone when both have one, else by name.
///
/// and only when exactly one message has that proof. Amount and time alone
/// never match: such a message is a suggestion ([paymentCandidates]) for
/// the person to confirm with one tap. A record with no customer or
/// supplier and no reference is only ever suggested.
///
/// An entry already linked ([linked]) or moved between the owner's own
/// accounts is never used, and each entry pays for one record only.
Map<WaitingPayment, int> matchWaitingPayments(
  Iterable<WaitingPayment> waiting,
  Iterable<LedgerEntry> entries, {
  required Map<int, AccountType> accountTypes,
  required Set<int> linked,
}) {
  final used = <int>{};
  final out = <WaitingPayment, int>{};
  final ordered = waiting.toList()
    ..sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  for (final w in ordered) {
    final free = paymentCandidates(
      w,
      entries,
      accountTypes: accountTypes,
      linked: {...linked, ...used},
    );
    final byReference = [
      for (final e in free)
        if (paysReference(w, e)) e,
    ];
    final byParty = [
      for (final e in free)
        if (sameParty(w, e)) e,
    ];
    final proved = byReference.isNotEmpty ? byReference : byParty;
    if (proved.length != 1) continue;
    used.add(proved.single.id);
    out[w] = proved.single.id;
  }
  return out;
}

/// Messages that could pay for [w] on amount and time: the same direction,
/// exact amount and currency, on an account of the right type, within
/// [saleMatchWindow], not linked ([linked]), not a move between the
/// owner's own accounts, and not filed under another category, by the
/// person, a payee or the categoriser's guess. Closest in time first.
/// Without proof these are suggestions only (DB-19).
List<LedgerEntry> paymentCandidates(
  WaitingPayment w,
  Iterable<LedgerEntry> entries, {
  required Map<int, AccountType> accountTypes,
  required Set<int> linked,
}) {
  final types = accountTypesFor(w.method);
  return [
    for (final e in entries)
      if (e.transferPairId == null &&
          !linked.contains(e.id) &&
          e.isInflow == w.kind.isInflow &&
          e.amountMinor == w.amountMinor &&
          e.currency == w.currency &&
          types.contains(accountTypes[e.accountId]) &&
          (e.categoryId == null || e.categoryId == w.categoryId) &&
          e.occurredAt.difference(w.at).abs() <= saleMatchWindow)
        e,
  ]..sort(
    (a, b) => a.occurredAt
        .difference(w.at)
        .abs()
        .compareTo(b.occurredAt.difference(w.at).abs()),
  );
}

/// Whether [e]'s receipt code is [w]'s reference, or a word of its note.
bool paysReference(WaitingPayment w, LedgerEntry e) {
  final code = e.receiptNo?.trim().toUpperCase() ?? '';
  if (code.length < 6) return false;
  final words = '${w.reference ?? ''} ${w.note ?? ''}'.toUpperCase().split(
    RegExp('[^A-Z0-9]+'),
  );
  return words.contains(code);
}

/// Whether the payer or payee on [e] is [w]'s customer or supplier: by
/// phone when both have one, else by name, every word of the name on the
/// record found in the name on the message.
bool sameParty(WaitingPayment w, LedgerEntry e) {
  final party = w.party?.trim() ?? '';
  final recordPhone =
      PayeeIdentifier.phone(w.phone ?? '') ?? PayeeIdentifier.phone(party);
  final messagePhone =
      e.counterpartyKind == PayeeIdentifierKind.phone &&
          e.counterpartyValue != null
      ? PayeeIdentifier.phone(e.counterpartyValue!)
      : null;
  if (recordPhone != null && messagePhone != null) {
    return recordPhone.matches(messagePhone);
  }
  if (PayeeIdentifier.phone(party) != null) return false;
  final name = nameWords(party);
  if (name.isEmpty) return false;
  for (final on in [e.counterpartyName, e.payeeName]) {
    final words = nameWords(on ?? '');
    if (words.isNotEmpty && name.every(words.contains)) return true;
  }
  return false;
}

/// [name] in lower case, by word, letters and digits only.
List<String> nameWords(String name) => [
  for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
    if (w.isNotEmpty) w,
];

/// What happened to the rest when payments came to less than the sale.
enum ShortBy {
  /// The customer owes it.
  theyOweIt,

  /// The rest was paid in cash.
  restInCash,

  /// Another payment is still to come.
  anotherPayment,

  /// The owner gave a discount, so the sale is smaller.
  discount,

  /// The client kept back withholding tax and pays it to KRA: the sale
  /// stays whole and the rest counts as tax paid.
  taxWithheld,
}

/// What happened to the extra when payments came to more than the sale.
enum OverBy {
  changeInCash,
  changeByMpesa,

  /// The sale counts what was paid.
  keepWithSale,
}
