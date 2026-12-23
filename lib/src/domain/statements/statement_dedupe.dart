import '../enums.dart';
import '../ledger/message_twins.dart';

/// The fields used to tell whether two records are the same transaction.
class DedupeFields {
  const DedupeFields({
    required this.amountMinor,
    required this.direction,
    required this.occurredAt,
    this.receipt,
    this.counterparty,
    this.dedupeKey,
    this.dayOnly = false,
    this.kind,
    this.inLineCurrencyMinor,
  });

  final int amountMinor;
  final TransactionDirection direction;
  final DateTime occurredAt;

  /// For a ledger transaction in another currency than the statement's
  /// lines, such as a card payment abroad its message gave in dollars:
  /// about what it took from the account in the lines' currency, at the
  /// rate the person got or the rates of its day. Null otherwise.
  final int? inLineCurrencyMinor;

  /// The institution's reference, such as an M-Pesa receipt number.
  final String? receipt;

  /// The other party's name as printed.
  final String? counterparty;

  /// ujumbe's receipt, amount and minute key.
  final String? dedupeKey;

  /// Whether [occurredAt] is only a date, as on a statement that prints no
  /// times (KCB's): the transaction happened some time that day.
  final bool dayOnly;

  /// What kind of transaction it is, when known.
  final TransactionKind? kind;
}

/// A transaction already in the ledger.
class LedgerCandidate {
  const LedgerCandidate(this.id, this.fields);

  final int id;
  final DedupeFields fields;
}

/// How close in time two records without a shared receipt must be to count
/// as the same transaction. SMS times are to the minute and can come from
/// when the phone received the message.
const defaultDedupeWindow = Duration(minutes: 10);

/// For each of [lines] from a statement, the id of the [existing] ledger
/// transaction it duplicates, or null when it is new.
///
/// A line matches, in order of preference: the same dedupe key, the same
/// way and of the same kind (a payment Fuliza paid for in full and the
/// Fuliza line for it print one code, amount and minute); the same
/// receipt, amount and direction; when the receipts do not contradict
/// each other, the same amount, direction and counterparty within [window];
/// or, for a line with only a date ([DedupeFields.dayOnly]), the same
/// amount and direction on that day, at [dayOffset] from UTC, with no
/// receipt of the same shape that differs. A bank's SMS often names
/// neither the statement's reference nor its counterparty ("Pesalink
/// Outgoing"), or prints a reference of another kind. Each existing
/// transaction matches at most one line.
///
/// A transaction in another currency than the lines
/// ([DedupeFields.inLineCurrencyMinor]), such as a card payment abroad,
/// never matches by its amount: last, it matches a line the same way
/// within [window] (the same day for a line with only a date), with no
/// receipt that rules it out as above, that prints the same receipt
/// (whatever the bank's margin) or whose amount is exactly its amount at
/// the day's rate ([cardAmountsAgree]); a line only close to it is added
/// and asked about as a likely duplicate (A12). A transaction two such lines of different amounts fit,
/// or a line two such transactions of different amounts fit, matches
/// none: it could be either, such as the bank's debit for a card payment
/// and a purchase in the account's currency that day.
List<int?> matchStatementLines(
  List<DedupeFields> lines,
  List<LedgerCandidate> existing, {
  Duration window = defaultDedupeWindow,
  Duration dayOffset = Duration.zero,
}) {
  final used = <int>{};
  final result = List<int?>.filled(lines.length, null);

  // Each line takes its closest free transaction. A line left with none
  // then takes one from a line this pass matched, if that line can move to
  // another free one: the most lines matched, never one left out that a
  // one-to-one pairing would match (A3).
  void pass(bool Function(DedupeFields line, DedupeFields known) matches) {
    final open = [
      for (var i = 0; i < lines.length; i++)
        if (result[i] == null) i,
    ];
    // Each open line's fitting transactions, closest first, then in the
    // order given.
    final fits = <int, List<LedgerCandidate>>{};
    for (final i in open) {
      final found = [
        for (final (k, candidate) in existing.indexed)
          if (!used.contains(candidate.id) &&
              matches(lines[i], candidate.fields))
            (k, candidate),
      ];
      found.sort((a, b) {
        final byTime = _distance(
          lines[i],
          a.$2.fields,
        ).compareTo(_distance(lines[i], b.$2.fields));
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
      fits[i] = [for (final (_, candidate) in found) candidate];
    }
    // Which line of this pass holds each transaction.
    final holder = <int, int>{};
    for (final i in open) {
      final best = fits[i]!.where((c) => !holder.containsKey(c.id)).firstOrNull;
      if (best != null) {
        holder[best.id] = i;
        result[i] = best.id;
      }
    }
    bool augment(int i, Set<int> seen) {
      for (final candidate in fits[i]!) {
        if (!seen.add(candidate.id)) continue;
        final other = holder[candidate.id];
        if (other == null || augment(other, seen)) {
          holder[candidate.id] = i;
          result[i] = candidate.id;
          return true;
        }
      }
      return false;
    }

    for (final i in open) {
      if (result[i] == null) augment(i, {});
    }
    used.addAll(holder.keys);
  }

  bool sameAmount(DedupeFields a, DedupeFields b) =>
      b.inLineCurrencyMinor == null && a.amountMinor == b.amountMinor;

  pass(
    (a, b) =>
        a.dedupeKey != null &&
        a.dedupeKey == b.dedupeKey &&
        a.direction == b.direction &&
        _kindsAgree(a.kind, b.kind),
  );
  pass(
    (a, b) =>
        _sameReceipt(a, b) && sameAmount(a, b) && a.direction == b.direction,
  );
  pass(
    (a, b) =>
        !_receiptsDiffer(a, b) &&
        sameAmount(a, b) &&
        a.direction == b.direction &&
        _distance(a, b) <= window &&
        _sameParty(a.counterparty, b.counterparty),
  );
  pass(
    (a, b) =>
        a.dayOnly &&
        !_sameShapeReceiptsDiffer(a, b) &&
        sameAmount(a, b) &&
        a.direction == b.direction &&
        _dayOf(a.occurredAt, dayOffset) == _dayOf(b.occurredAt, dayOffset),
  );
  // Payments in another currency, the closest amounts paired first.
  final abroad = <(int, LedgerCandidate, int)>[];
  for (var i = 0; i < lines.length; i++) {
    if (result[i] != null) continue;
    final a = lines[i];
    for (final candidate in existing) {
      final b = candidate.fields;
      final inLines = b.inLineCurrencyMinor;
      if (inLines == null ||
          used.contains(candidate.id) ||
          a.direction != b.direction ||
          !(a.dayOnly
              ? !_sameShapeReceiptsDiffer(a, b) &&
                    _dayOf(a.occurredAt, dayOffset) ==
                        _dayOf(b.occurredAt, dayOffset)
              : !_receiptsDiffer(a, b) && _distance(a, b) <= window)) {
        continue;
      }
      // The same reference on both is the same payment whatever the
      // bank's margin, and the surest pair (A12).
      if (_sameReceipt(a, b)) {
        abroad.add((i, candidate, -1));
        continue;
      }
      if (!cardAmountsAgree(
        foreignInBase: inLines,
        accountInBase: a.amountMinor,
      )) {
        continue;
      }
      abroad.add((i, candidate, (a.amountMinor - inLines).abs()));
    }
  }
  final amountsFor = <int, Set<int>>{};
  final amountsOn = <int, Set<int>>{};
  for (final (i, candidate, off) in abroad) {
    if (off < 0) continue;
    (amountsFor[candidate.id] ??= {}).add(lines[i].amountMinor);
    (amountsOn[i] ??= {}).add(candidate.fields.inLineCurrencyMinor!);
  }
  abroad
    ..removeWhere(
      (x) =>
          x.$3 >= 0 &&
          ((amountsFor[x.$2.id]?.length ?? 0) > 1 ||
              (amountsOn[x.$1]?.length ?? 0) > 1),
    )
    ..sort(
      (x, y) => x.$3 != y.$3
          ? x.$3.compareTo(y.$3)
          : x.$1 != y.$1
          ? x.$1.compareTo(y.$1)
          : x.$2.id.compareTo(y.$2.id),
    );
  for (final (i, candidate, _) in abroad) {
    if (result[i] != null || used.contains(candidate.id)) continue;
    used.add(candidate.id);
    result[i] = candidate.id;
  }
  return result;
}

/// Whether kinds [a] and [b] can be one transaction's: either unknown or a
/// plain bank alert, or the same.
bool _kindsAgree(TransactionKind? a, TransactionKind? b) =>
    a == null ||
    b == null ||
    a == b ||
    a == TransactionKind.bank ||
    b == TransactionKind.bank;

DateTime _dayOf(DateTime time, Duration offset) {
  final t = time.toUtc().add(offset);
  return DateTime.utc(t.year, t.month, t.day);
}

/// Two receipts of one kind (the same length, such as two FT references)
/// that differ: two transactions. Receipts of different kinds, such as a
/// statement's FT reference and an SMS's long transfer code, can be the
/// same money.
bool _sameShapeReceiptsDiffer(DedupeFields a, DedupeFields b) {
  final ra = _normalReceipt(a.receipt), rb = _normalReceipt(b.receipt);
  return ra != null && rb != null && ra.length == rb.length && ra != rb;
}

Duration _distance(DedupeFields a, DedupeFields b) =>
    a.occurredAt.difference(b.occurredAt).abs();

String? _normalReceipt(String? receipt) {
  final r = receipt?.trim().toUpperCase();
  return r == null || r.isEmpty ? null : r;
}

bool _sameReceipt(DedupeFields a, DedupeFields b) {
  final r = _normalReceipt(a.receipt);
  return r != null && r == _normalReceipt(b.receipt);
}

bool _receiptsDiffer(DedupeFields a, DedupeFields b) {
  final ra = _normalReceipt(a.receipt), rb = _normalReceipt(b.receipt);
  return ra != null && rb != null && ra != rb;
}

bool _sameParty(String? a, String? b) {
  String? normal(String? s) {
    final n = s?.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    return n == null || n.isEmpty ? null : n;
  }

  final na = normal(a), nb = normal(b);
  return na != null && na == nb;
}
