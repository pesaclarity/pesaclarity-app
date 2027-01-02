/// A message waiting to be checked (or set aside), as the screens see it:
/// the fields of the stored row, and nothing of how it is stored.
/// Immutable.
class ReviewItemInfo {
  const ReviewItemInfo({
    required this.id,
    required this.institutionId,
    required this.sender,
    required this.receivedAt,
    required this.messageHash,
    required this.reason,
    this.body,
    this.resolvedAt,
    this.ruleId,
    this.accountId,
  });

  final int id;

  /// The parser pack (and institution) that owns the sender.
  final String institutionId;
  final String sender;
  final DateTime receivedAt;
  final String messageHash;

  /// The message text; null once the item is resolved.
  final String? body;

  /// Why the parser produced no transaction.
  final String reason;
  final DateTime? resolvedAt;

  /// The message rule that set it aside (Phase 1, S5); null when none did.
  final int? ruleId;

  /// The account of the line it came on (L-8, D-17); null when the line
  /// was not known, or it came before version 112.
  final int? accountId;

  @override
  bool operator ==(Object other) =>
      other is ReviewItemInfo &&
      other.id == id &&
      other.institutionId == institutionId &&
      other.sender == sender &&
      other.receivedAt == receivedAt &&
      other.messageHash == messageHash &&
      other.body == body &&
      other.reason == reason &&
      other.resolvedAt == resolvedAt &&
      other.ruleId == ruleId &&
      other.accountId == accountId;

  @override
  int get hashCode => Object.hash(
    id,
    institutionId,
    sender,
    receivedAt,
    messageHash,
    body,
    reason,
    resolvedAt,
    ruleId,
    accountId,
  );
}
