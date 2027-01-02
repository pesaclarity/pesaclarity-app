/// Interest a lender added to a loan and the repayments that paid it
/// (decision D-40).
///
/// Interest a lender adds to a loan (Debts › Check against lender) is
/// capitalised: what is owed rises and it is a financial cost when it is
/// added, but no money moves. When a repayment's interest part later pays
/// interest, it first clears the interest already added to that loan,
/// oldest first: that part comes off what is owed, is interest paid (money
/// out) and is never a second cost. Only interest beyond what was already
/// added is a new cost.
library;

/// Interest a lender added to debt [debtId] on [at]: one dated interest
/// adjustment, above zero, in the debt's [currency].
class AddedInterest {
  const AddedInterest({
    required this.id,
    required this.debtId,
    required this.at,
    required this.currency,
    required this.amountMinor,
  });

  /// The adjustment's id.
  final int id;
  final int debtId;
  final DateTime at;
  final String currency;
  final int amountMinor;
}

/// The interest part of repayment [transactionId] of debt [debtId], paid
/// on [at] in [currency]: above zero.
class InterestPayment {
  const InterestPayment({
    required this.transactionId,
    required this.debtId,
    required this.at,
    required this.currency,
    required this.interestMinor,
  });

  final int transactionId;
  final int debtId;
  final DateTime at;
  final String currency;
  final int interestMinor;
}

/// What of repayment [transactionId]'s interest part cleared interest
/// adjustment [adjustmentId]: [amountMinor] came off what is owed on
/// [at], the repayment's time.
class AddedInterestCleared {
  const AddedInterestCleared({
    required this.adjustmentId,
    required this.transactionId,
    required this.debtId,
    required this.at,
    required this.currency,
    required this.amountMinor,
  });

  final int adjustmentId;
  final int transactionId;
  final int debtId;
  final DateTime at;
  final String currency;
  final int amountMinor;

  @override
  bool operator ==(Object other) =>
      other is AddedInterestCleared &&
      other.adjustmentId == adjustmentId &&
      other.transactionId == transactionId &&
      other.debtId == debtId &&
      other.at == at &&
      other.currency == currency &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(
    adjustmentId,
    transactionId,
    debtId,
    at,
    currency,
    amountMinor,
  );

  @override
  String toString() =>
      'AddedInterestCleared(adjustment $adjustmentId, transaction '
      '$transactionId, debt $debtId, $amountMinor $currency)';
}

/// Which interest [payments] cleared which interest [added], loan by loan
/// and oldest first (D-40). A payment clears only interest added to its
/// own debt, in its currency, dated no later than the payment (an
/// adjustment at the same instant counts first); what it paid beyond that
/// clears nothing. Deterministic: ties go by adjustment id, then by
/// transaction id, whatever order the records come in.
List<AddedInterestCleared> clearAddedInterest({
  required Iterable<AddedInterest> added,
  required Iterable<InterestPayment> payments,
}) {
  final addedBy = <(int, String), List<AddedInterest>>{};
  for (final a in added) {
    if (a.amountMinor > 0) (addedBy[(a.debtId, a.currency)] ??= []).add(a);
  }
  if (addedBy.isEmpty) return const [];
  final paidBy = <(int, String), List<InterestPayment>>{};
  for (final p in payments) {
    if (p.interestMinor > 0 && addedBy.containsKey((p.debtId, p.currency))) {
      (paidBy[(p.debtId, p.currency)] ??= []).add(p);
    }
  }
  final out = <AddedInterestCleared>[];
  final keys = paidBy.keys.toList()
    ..sort((a, b) {
      final byDebt = a.$1.compareTo(b.$1);
      return byDebt != 0 ? byDebt : a.$2.compareTo(b.$2);
    });
  for (final key in keys) {
    final queue = [...addedBy[key]!]
      ..sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    final left = [for (final a in queue) a.amountMinor];
    final paid = [...paidBy[key]!]
      ..sort((a, b) {
        final byTime = a.at.compareTo(b.at);
        return byTime != 0
            ? byTime
            : a.transactionId.compareTo(b.transactionId);
      });
    var next = 0;
    for (final p in paid) {
      var interest = p.interestMinor;
      for (var i = next; i < queue.length && interest > 0; i++) {
        if (queue[i].at.isAfter(p.at)) break;
        if (left[i] == 0) continue;
        final take = left[i] < interest ? left[i] : interest;
        left[i] -= take;
        interest -= take;
        out.add(
          AddedInterestCleared(
            adjustmentId: queue[i].id,
            transactionId: p.transactionId,
            debtId: p.debtId,
            at: p.at,
            currency: p.currency,
            amountMinor: take,
          ),
        );
      }
      while (next < queue.length && left[next] == 0) {
        next++;
      }
    }
  }
  return out;
}

/// What each repayment's interest part cleared in all ([clearAddedInterest]),
/// by transaction id.
Map<int, int> clearedByTransaction(Iterable<AddedInterestCleared> cleared) {
  final out = <int, int>{};
  for (final c in cleared) {
    out[c.transactionId] = (out[c.transactionId] ?? 0) + c.amountMinor;
  }
  return out;
}

/// Interest added to each debt and not yet cleared by a repayment's
/// interest part at [at] (all of it without [at]), by debt id: the
/// capitalised interest still owed, part of what the debt owes.
Map<int, int> capitalisedInterestOutstanding({
  required Iterable<AddedInterest> added,
  required Iterable<AddedInterestCleared> cleared,
  DateTime? at,
}) {
  final out = <int, int>{};
  for (final a in added) {
    if (a.amountMinor <= 0 || (at != null && !a.at.isBefore(at))) continue;
    out[a.debtId] = (out[a.debtId] ?? 0) + a.amountMinor;
  }
  for (final c in cleared) {
    if (at != null && !c.at.isBefore(at)) continue;
    out[c.debtId] = (out[c.debtId] ?? 0) - c.amountMinor;
  }
  return out;
}
