/// Leakage detection rules R1, R4 and R5
/// (docs/audit/intelligence/12-leakage-rules.md §4). Every finding is
/// potential only: confirming is the person's choice. Pure: no database.
library;

import 'leakage_assessment.dart';

/// One outgoing transaction as the rules read it.
class LeakageEvidence {
  const LeakageEvidence({
    required this.id,
    required this.occurredAt,
    required this.amountMinor,
    required this.currency,
    required this.kind,
    this.feeMinor = 0,
    this.payeeKey,
    this.payeeName,
    this.receiptNo,
  });

  final int id;
  final DateTime occurredAt;
  final int amountMinor;
  final String currency;

  /// The transaction kind's name, such as `till`, `withdrawal` or
  /// `fulizaDraw`.
  final String kind;
  final int feeMinor;

  /// Who was paid: the payee id or the counterparty's number, so two
  /// payments to one shop meet.
  final String? payeeKey;
  final String? payeeName;
  final String? receiptNo;
}

/// One component a finding raises as potential leakage.
class LeakageTarget {
  const LeakageTarget(this.transactionId, this.component, this.amountMinor);

  final int transactionId;
  final LeakageComponent component;
  final int amountMinor;
}

/// What a rule found, with its evidence.
class LeakageFinding {
  const LeakageFinding({
    required this.rule,
    required this.evidence,
    required this.targets,
    required this.currency,
    this.comparedMinor,
  });

  /// `R1`, `R4` or `R5`.
  final String rule;

  /// The transactions that make the case, oldest first.
  final List<LeakageEvidence> evidence;

  /// The components raised as potential; their amounts sum to [amountMinor].
  final List<LeakageTarget> targets;
  final String currency;

  /// R4: what one withdrawal would have cost.
  final int? comparedMinor;

  int get amountMinor => targets.fold(0, (s, t) => s + t.amountMinor);

  /// A fingerprint of the evidence (12 §5.8): a dismissed finding comes back
  /// only when this changes.
  String get evidenceHash =>
      '$rule:${[for (final e in evidence) '${e.id}/${e.amountMinor}/${e.feeMinor}'].join(',')}';
}

/// Spending kinds a duplicate charge can be.
const _payments = {'till', 'paybill', 'sent'};

/// How close two equal payments to one payee must be to look like one
/// charge taken twice (R1): M-Pesa retries arrive within minutes.
const duplicateWindow = Duration(minutes: 10);

/// The findings in [rows] (outgoing transactions, any order) as of [now].
List<LeakageFinding> detectLeakage(
  Iterable<LeakageEvidence> rows, {
  required DateTime now,
}) {
  final sorted = [...rows]
    ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  return [
    ..._duplicates(sorted),
    ..._withdrawals(sorted),
    ..._fuliza(sorted, now),
  ];
}

/// R1: the same amount to the same payee within ten minutes, under two
/// receipts. The later payment is raised.
Iterable<LeakageFinding> _duplicates(List<LeakageEvidence> rows) sync* {
  final last = <(String, String, int), LeakageEvidence>{};
  for (final r in rows) {
    final payee = r.payeeKey;
    if (!_payments.contains(r.kind) || payee == null || r.amountMinor <= 0) {
      continue;
    }
    final key = (payee, r.currency, r.amountMinor);
    final before = last[key];
    last[key] = r;
    if (before == null ||
        r.occurredAt.difference(before.occurredAt) > duplicateWindow) {
      continue;
    }
    final a = before.receiptNo;
    final b = r.receiptNo;
    if (a == null || b == null || a == b) continue;
    yield LeakageFinding(
      rule: 'R1',
      evidence: [before, r],
      targets: [LeakageTarget(r.id, LeakageComponent.whole, r.amountMinor)],
      currency: r.currency,
    );
    // A third equal payment pairs with this one, not again with the first.
  }
}

/// R4: four or more withdrawals in a month whose fees came to more than one
/// withdrawal's fee. One withdrawal would have cost about the fee of the
/// largest one taken (the tariff the fees themselves show). The difference
/// is raised across the month's fees, newest first, never more than a fee.
Iterable<LeakageFinding> _withdrawals(List<LeakageEvidence> rows) sync* {
  final byMonth = <(int, int, String), List<LeakageEvidence>>{};
  for (final r in rows) {
    if (r.kind != 'withdrawal' || r.feeMinor <= 0) continue;
    final t = r.occurredAt.toLocal();
    (byMonth[(t.year, t.month, r.currency)] ??= []).add(r);
  }
  for (final group in byMonth.values) {
    if (group.length < 4) continue;
    final fees = group.fold(0, (s, r) => s + r.feeMinor);
    final largest = group.reduce(
      (a, b) => b.amountMinor > a.amountMinor ? b : a,
    );
    var excess = fees - largest.feeMinor;
    if (excess <= 0) continue;
    final targets = <LeakageTarget>[];
    for (final r in group.reversed) {
      if (excess <= 0) break;
      final take = r.feeMinor < excess ? r.feeMinor : excess;
      targets.add(LeakageTarget(r.id, LeakageComponent.fee, take));
      excess -= take;
    }
    yield LeakageFinding(
      rule: 'R4',
      evidence: group,
      targets: targets,
      currency: group.first.currency,
      comparedMinor: largest.feeMinor,
    );
  }
}

/// R5: Fuliza charges in at least three of the last four months, this one
/// included. The charges of those months are raised; borrowing's cost on
/// its own stays a normal financial cost.
Iterable<LeakageFinding> _fuliza(
  List<LeakageEvidence> rows,
  DateTime now,
) sync* {
  final local = now.toLocal();
  final start = DateTime(local.year, local.month - 3);
  final byCurrency = <String, List<LeakageEvidence>>{};
  for (final r in rows) {
    if (r.kind != 'fulizaDraw' || r.feeMinor <= 0) continue;
    if (r.occurredAt.toLocal().isBefore(start)) continue;
    (byCurrency[r.currency] ??= []).add(r);
  }
  for (final MapEntry(key: currency, value: group) in byCurrency.entries) {
    final months = {
      for (final r in group)
        (r.occurredAt.toLocal().year, r.occurredAt.toLocal().month),
    };
    if (months.length < 3) continue;
    yield LeakageFinding(
      rule: 'R5',
      evidence: group,
      targets: [
        for (final r in group)
          LeakageTarget(r.id, LeakageComponent.fulizaCharge, r.feeMinor),
      ],
      currency: currency,
    );
  }
}
