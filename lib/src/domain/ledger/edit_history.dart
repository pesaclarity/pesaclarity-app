import '../enums.dart';

/// What an edit can change on a transaction, as its history shows it
/// (Phase 2, L-10).
enum EditField { amount, date, account, direction, name, category, type, rate }

/// The fields "Restore earlier value" can put back: those Edit and a
/// correction change. A rate is taken back with Undo.
const restorableFields = {
  EditField.amount,
  EditField.date,
  EditField.account,
  EditField.direction,
  EditField.name,
  EditField.category,
  EditField.type,
};

/// A transaction's values an edit can change, as kept in its edit history
/// or as it is now (L-10).
class EditSnapshot {
  const EditSnapshot({
    required this.accountId,
    required this.occurredAt,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    this.name,
    this.categoryId,
    this.kind,
    this.rateMicros,
    this.rateCurrency,
  });

  final int accountId;
  final DateTime occurredAt;
  final int amountMinor;
  final String currency;
  final TransactionDirection direction;
  final String? name;
  final int? categoryId;
  final TransactionKind? kind;

  /// The rate the person got, kept on a payment in another currency.
  final int? rateMicros;
  final String? rateCurrency;

  /// The fields [after] holds other values in, in the order shown.
  List<EditField> changesTo(EditSnapshot after) => [
    if (amountMinor != after.amountMinor || currency != after.currency)
      EditField.amount,
    if (!occurredAt.isAtSameMomentAs(after.occurredAt)) EditField.date,
    if (accountId != after.accountId) EditField.account,
    if (direction != after.direction) EditField.direction,
    if ((name ?? '') != (after.name ?? '')) EditField.name,
    if (categoryId != after.categoryId) EditField.category,
    if (kind != after.kind) EditField.type,
    if (rateMicros != after.rateMicros || rateCurrency != after.rateCurrency)
      EditField.rate,
  ];
}

/// One kept version of a transaction, as [editSteps] reads it: the values
/// before an edit, or, with [undoes], what an edit made, kept when it was
/// undone.
typedef KeptVersion = ({
  int id,
  DateTime at,
  String by,
  String source,
  EditSnapshot before,
  bool undone,
  int? undoes,
});

/// One edit in a transaction's history (L-10): who made it, when and from
/// where, its values before and after, and whether it was undone. [after]
/// is null for an edit undone before what it made was kept.
class EditStep {
  const EditStep({
    required this.versionId,
    required this.at,
    required this.by,
    required this.source,
    required this.before,
    required this.after,
    required this.undone,
  });

  final int versionId;
  final DateTime at;
  final String by;
  final String source;
  final EditSnapshot before;
  final EditSnapshot? after;
  final bool undone;

  List<EditField> get fields =>
      after == null ? const [] : before.changesTo(after!);

  /// Whether "Restore earlier value" can put [before] back: an edit not
  /// undone that changed only what Edit changes.
  bool get canRestore =>
      !undone && fields.isNotEmpty && fields.every(restorableFields.contains);
}

/// The edits in [versions], oldest first by id, with what each made: for
/// one undone, the values kept when it was undone ([KeptVersion.undoes]);
/// for one standing, the values before the next version, or [now] after
/// the last. Newest first.
List<EditStep> editSteps(List<KeptVersion> versions, EditSnapshot now) {
  final sorted = [...versions]..sort((a, b) => a.id.compareTo(b.id));
  final made = <int, EditSnapshot>{for (final v in sorted) ?v.undoes: v.before};
  final steps = <EditStep>[];
  for (final (i, v) in sorted.indexed) {
    if (v.undoes != null) continue;
    final next = i + 1 < sorted.length ? sorted[i + 1].before : now;
    steps.add(
      EditStep(
        versionId: v.id,
        at: v.at,
        by: v.by,
        source: v.source,
        before: v.before,
        after: v.undone ? made[v.id] : next,
        undone: v.undone,
      ),
    );
  }
  return steps.reversed.toList();
}
