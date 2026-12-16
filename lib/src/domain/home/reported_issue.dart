import '../ledger/ledger_entry.dart';
import '../time/calendar.dart';

/// What a reported issue is about (mockup 08 C).
enum IssueSubject {
  safeToSpend('Safe to spend'),
  moneyIn('Money in'),
  moneyOut('Money out'),
  balance('Account balance'),
  category('Category');

  const IssueSubject(this.label);

  final String label;
}

/// Where an issue stands. Resolved means the person acknowledged it; the
/// engine's own check is reported apart ([IssueCheck.verified]).
enum IssueStatus { open, resolved }

/// A problem with the totals that the person reported (owner decision 6,
/// revised; doc 10 §2). Stays on the phone, in the space's own database.
class ReportedIssue {
  const ReportedIssue({
    required this.id,
    required this.subject,
    required this.from,
    required this.to,
    required this.shownMinor,
    required this.currency,
    required this.fingerprint,
    required this.createdAt,
    this.accountId,
    this.accountName,
    this.expectedMinor,
    this.note,
    this.status = IssueStatus.open,
    this.hiddenFromHome = false,
    this.resolvedAt,
  });

  final String id;
  final IssueSubject subject;

  /// The account it is about; null for a space-wide total.
  final int? accountId;
  final String? accountName;

  /// The period it is about, both days included.
  final CalendarDate from;
  final CalendarDate to;

  /// What the app showed when it was reported, and what the person
  /// expected (optional).
  final int shownMinor;
  final int? expectedMinor;
  final String currency;
  final String? note;

  /// [ledgerFingerprint] of the records in scope when it was reported.
  final String fingerprint;
  final DateTime createdAt;
  final IssueStatus status;

  /// Hidden from Home's banner only; still open in Financial health.
  final bool hiddenFromHome;
  final DateTime? resolvedAt;

  bool get open => status == IssueStatus.open;

  ReportedIssue copyWith({
    IssueStatus? status,
    bool? hiddenFromHome,
    DateTime? Function()? resolvedAt,
  }) => ReportedIssue(
    id: id,
    subject: subject,
    accountId: accountId,
    accountName: accountName,
    from: from,
    to: to,
    shownMinor: shownMinor,
    expectedMinor: expectedMinor,
    currency: currency,
    note: note,
    fingerprint: fingerprint,
    createdAt: createdAt,
    status: status ?? this.status,
    hiddenFromHome: hiddenFromHome ?? this.hiddenFromHome,
    resolvedAt: resolvedAt == null ? this.resolvedAt : resolvedAt(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'subject': subject.name,
    'accountId': accountId,
    'accountName': accountName,
    'from': from.toString(),
    'to': to.toString(),
    'shownMinor': shownMinor,
    'expectedMinor': expectedMinor,
    'currency': currency,
    'note': note,
    'fingerprint': fingerprint,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'status': status.name,
    'hiddenFromHome': hiddenFromHome,
    'resolvedAt': resolvedAt?.toUtc().toIso8601String(),
  };

  /// Null when [json] cannot be read, so one bad entry never loses the
  /// others.
  static ReportedIssue? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      return ReportedIssue(
        id: json['id']! as String,
        subject: IssueSubject.values.byName(json['subject']! as String),
        accountId: json['accountId'] as int?,
        accountName: json['accountName'] as String?,
        from: _day(json['from']! as String),
        to: _day(json['to']! as String),
        shownMinor: json['shownMinor']! as int,
        expectedMinor: json['expectedMinor'] as int?,
        currency: json['currency']! as String,
        note: json['note'] as String?,
        fingerprint: json['fingerprint']! as String,
        createdAt: DateTime.parse(json['createdAt']! as String),
        status: IssueStatus.values.byName(json['status']! as String),
        hiddenFromHome: json['hiddenFromHome'] as bool? ?? false,
        resolvedAt: switch (json['resolvedAt']) {
          final String s => DateTime.parse(s),
          _ => null,
        },
      );
    } on Object {
      return null;
    }
  }
}

CalendarDate _day(String iso) {
  final [y, m, d] = iso.split('-').map(int.parse).toList();
  return CalendarDate(y, m, d);
}

/// A stable fingerprint of [entries]: ids, amounts, directions, fees and
/// reported balances, in id order (FNV-1a, 64-bit as two 32-bit halves so
/// it is the same on every platform). Any added, removed or edited record
/// changes it.
String ledgerFingerprint(Iterable<LedgerEntry> entries) {
  final sorted = entries.toList()..sort((a, b) => a.id.compareTo(b.id));
  var h1 = 0x811c9dc5;
  var h2 = 0x01000193;
  void add(int v) {
    for (final b in v.toString().codeUnits) {
      h1 = ((h1 ^ b) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ b) * 0x811c9dc5 + 7) & 0xffffffff;
    }
    h1 = ((h1 ^ 0x7c) * 0x01000193) & 0xffffffff;
  }

  for (final e in sorted) {
    add(e.id);
    add(e.amountMinor);
    add(e.direction.index);
    add(e.feeMinor);
    add(e.balanceAfterMinor ?? -1);
    add(e.accountId);
  }
  return '${h1.toRadixString(16).padLeft(8, '0')}'
      '${h2.toRadixString(16).padLeft(8, '0')}';
}

/// The entries an issue is about: on its account (any for a space-wide
/// total) and within its period.
Iterable<LedgerEntry> issueScope(
  Iterable<LedgerEntry> entries, {
  required int? accountId,
  required CalendarDate from,
  required CalendarDate to,
}) => entries.where(
  (e) =>
      (accountId == null || e.accountId == accountId) &&
      !e.date.isBefore(from) &&
      !e.date.isAfter(to),
);

/// What the app found when it re-checked an issue.
class IssueCheck {
  const IssueCheck({required this.changed, required this.verified});

  /// Records in scope changed since the issue was reported.
  final bool changed;

  /// The engine reconciles the account now: its latest reported balance
  /// adds up. Never set for a space-wide total.
  final bool verified;
}
