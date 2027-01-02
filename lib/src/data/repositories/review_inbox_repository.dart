import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../domain/accounts/mpesa_family.dart' show pochiAskReason;
import '../../domain/accounts/mpesa_lines.dart' show whichLineReason;
import '../../domain/reader/message_pattern.dart';
import '../../domain/reader/notice_format.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'balance_records_repository.dart' show balanceMeasure;

/// Messages from selected senders that no parser rule understood, and the
/// message rules that set some of them aside (Phase 1, S5).
abstract interface class ReviewInboxRepository {
  /// Items waiting to be checked, oldest first: not those set aside (see
  /// [watchSetAside]).
  Stream<List<ReviewItem>> watchPending();

  /// Items waiting to be checked now, oldest first.
  Future<List<ReviewItem>> pending();

  /// Messages kept but set aside by a message rule, newest first. Their
  /// text stays until they are checked, so one that is money can be added.
  Stream<List<ReviewItem>> watchSetAside();

  /// Messages set aside now, newest first.
  Future<List<ReviewItem>> setAside();

  /// Stores a message for review unless one with the same [messageHash] was
  /// stored before, even if since resolved. A message no reader read that
  /// fits a message rule that is on is stored set aside by it. Returns
  /// whether it was added to wait to be checked.
  Future<bool> addIfNew({
    required String institutionId,
    required String sender,
    required DateTime receivedAt,
    required String messageHash,
    required String body,
    required String reason,
    String? lineReference,
  });

  /// Keeps a balance a pack's observation read (D-21), such as a balance
  /// enquiry's, as evidence on the account it is about: kind `enquiry`, by
  /// its message [messageHash], with no transaction. The account is the
  /// line [lineReference] names, else [institutionId]'s one account.
  /// [balanceMinor] has two decimal digits, as the parser reads it.
  Future<ObservedBalance> keepObservedBalance({
    required String institutionId,
    required String messageHash,
    required DateTime at,
    required int balanceMinor,
    required String currency,
    String? lineReference,
  });

  /// Marks item [id] as dealt with and deletes its message text.
  Future<void> resolve(int id);

  /// How many messages waiting to be checked "Ignore similar messages" on
  /// [item] would set aside, [item] among them. None for a message a rule
  /// cannot be made from ([ruleRefusal]).
  Future<int> countLike(ReviewItem item, {bool onLine = false});

  /// Why "Ignore similar messages" on [item] would make no rule, or null when
  /// it would (HX-55): never from a message that moves money, nor from one
  /// with no fixed word; kept to a line ([onLine]), never when the line is
  /// not known or messages from more than one sender or institution fit it.
  Future<RuleRefusal?> ruleRefusal(ReviewItem item, {bool onLine = false});

  /// The name of the line [item] came on, when its institution has more
  /// than one account and the line is known (L-8, D-17): "Ignore similar
  /// messages" can then be kept to that line. Null otherwise.
  Future<String?> lineName(ReviewItem item);

  /// Whether "Keep the balance" is offered for [item]: a balance enquiry
  /// that shows a balance, from an institution with exactly one account.
  Future<bool> canKeepBalance(ReviewItem item);

  /// "Ignore this message": clears [item]; with [keepBalance], keeps its
  /// balance as evidence first. Says how to undo exactly that.
  Future<NotMoney> ignore(ReviewItem item, {bool keepBalance = false});

  /// "Ignore similar messages": makes a rule from [item] for its institution,
  /// and sets aside every message waiting to be checked that fits it,
  /// [item] among them, and later ones. With [keepBalance] the rule keeps
  /// each one's balance as evidence. Says how many others it set aside,
  /// and how to undo the rule. Refused, with [RuleRefused], whenever
  /// [ruleRefusal] gives a reason.
  ///
  /// With [onLine], the rule is for the line [item] came on only
  /// ([lineName]), and fits only messages known to be from it.
  Future<NotMoney> ignoreAll(
    ReviewItem item, {
    bool keepBalance = false,
    bool onLine = false,
  });

  /// Every message rule, newest first.
  Stream<List<MessageRule>> watchRules();

  /// Turns rule [id] off: later messages like it wait to be checked; those
  /// already set aside stay set aside. Or on again, with [on].
  Future<void> turnOff(int id, {bool on = false});

  /// "Undo this rule": every message it set aside that is still waiting
  /// goes back to be checked, the balances it kept go, and so does the
  /// rule. Returns how many came back.
  Future<int> undoRule(int id);

  /// Undoes the rule that set [item] aside, if one did, as [item] is
  /// money: the others it set aside wait to be checked again. Returns how
  /// many others came back.
  Future<int> bringBack(ReviewItem item);
}

/// Whether a rule can be made from [message]: never from one that says
/// money moved ([movesMoney]).
bool ruleOffered(String? message) =>
    message != null && message.trim().isNotEmpty && !movesMoney(message);

class DriftReviewInboxRepository implements ReviewInboxRepository {
  DriftReviewInboxRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Patterns read back, by rule id and stored text.
  final _patterns = <(int, String), MessagePattern>{};

  @override
  Stream<List<ReviewItem>> watchPending() => _waiting()
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            if (!_isSetAside(r)) r,
        ],
      )
      .distinct(_same);

  @override
  Future<List<ReviewItem>> pending() async => [
    for (final r in await _waiting().get())
      if (!_isSetAside(r)) r,
  ];

  @override
  Stream<List<ReviewItem>> watchSetAside() => _waiting()
      .watch()
      .map(
        (rows) => [
          for (final r in rows.reversed)
            if (_isSetAside(r)) r,
        ],
      )
      .distinct(_same);

  @override
  Future<List<ReviewItem>> setAside() async => [
    for (final r in (await _waiting().get()).reversed)
      if (_isSetAside(r)) r,
  ];

  /// Every item not dealt with yet, oldest first.
  SimpleSelectStatement<$ReviewItemsTable, ReviewItem> _waiting() =>
      _db.select(_db.reviewItems)
        ..where((r) => r.resolvedAt.isNull())
        ..orderBy([(r) => OrderingTerm.asc(r.receivedAt)]);

  @override
  Future<bool> addIfNew({
    required String institutionId,
    required String sender,
    required DateTime receivedAt,
    required String messageHash,
    required String body,
    required String reason,
    String? lineReference,
  }) => _db.transaction(() async {
    final account = lineReference == null
        ? null
        : await (_db.select(_db.accounts)
                ..where(
                  (a) =>
                      a.institutionId.equals(institutionId) &
                      a.reference.equals(lineReference),
                )
                ..limit(1))
              .getSingleOrNull();
    final row = await _db
        .into(_db.reviewItems)
        .insertReturningOrNull(
          ReviewItemsCompanion.insert(
            institutionId: institutionId,
            sender: sender,
            receivedAt: receivedAt,
            messageHash: messageHash,
            body: Value(body),
            reason: reason,
            accountId: Value(account?.id),
          ),
          onConflict: DoNothing(target: [_db.reviewItems.messageHash]),
        );
    if (row == null) return false;
    if (!_unread(row.reason)) return true;
    for (final rule in await _rulesFor(row.institutionId)) {
      if (rule.enabled && _fits(rule, row)) {
        await _setAsideBy(rule, [row]);
        return false;
      }
    }
    return true;
  });

  @override
  Future<ObservedBalance> keepObservedBalance({
    required String institutionId,
    required String messageHash,
    required DateTime at,
    required int balanceMinor,
    required String currency,
    String? lineReference,
  }) => _db.transaction(() async {
    final before =
        await (_db.select(_db.balanceObservations)..where(
              (o) =>
                  o.kind.equals(_enquiryKind) &
                  o.measure.equals(balanceMeasure) &
                  o.messageHash.equals(messageHash),
            ))
            .get();
    if (before.isNotEmpty) return ObservedBalance.keptBefore;
    final accounts = await _ownAccounts(institutionId);
    final line = lineReference == null
        ? null
        : accounts.where((a) => a.reference == lineReference).firstOrNull;
    final account = line ?? (accounts.length == 1 ? accounts.single : null);
    // A balance in another currency is not this account's: it waits to be
    // checked rather than being taken as one.
    if (account == null || account.currency != currency) {
      return ObservedBalance.noAccount;
    }
    await _db
        .into(_db.balanceObservations)
        .insert(
          BalanceObservationsCompanion.insert(
            accountId: Value(account.id),
            at: at,
            balanceMinor: rescaleMinor(
              balanceMinor,
              fromDigits: 2,
              toDigits: minorUnitDigits(account.currency),
            ),
            currency: account.currency,
            kind: _enquiryKind,
            recordedAt: _clock(),
            messageHash: Value(messageHash),
          ),
        );
    return ObservedBalance.kept;
  });

  @override
  Future<void> resolve(int id) =>
      (_db.update(_db.reviewItems)..where((r) => r.id.equals(id))).write(
        ReviewItemsCompanion(
          body: const Value(null),
          resolvedAt: Value(_clock()),
        ),
      );

  @override
  Future<int> countLike(ReviewItem item, {bool onLine = false}) async {
    if (await ruleRefusal(item, onLine: onLine) != null) return 0;
    return (await _like(
      item,
      MessagePattern.of(item.body!),
      accountId: onLine ? item.accountId : null,
    )).length;
  }

  @override
  Future<RuleRefusal?> ruleRefusal(
    ReviewItem item, {
    bool onLine = false,
  }) async {
    final body = item.body;
    if (!_unread(item.reason) || !ruleOffered(body)) {
      return RuleRefusal.movesMoney;
    }
    final pattern = MessagePattern.of(body!);
    if (!pattern.hasFixedWords) return RuleRefusal.noFixedWords;
    if (!onLine) return null;
    if (item.accountId == null) return RuleRefusal.lineNotKnown;
    (String, String) who(ReviewItem i) =>
        (i.institutionId, i.sender.trim().toUpperCase());
    final senders = {
      who(item),
      // Only the institution's messages: a rule never reaches another's.
      for (final other in await pending())
        if (other.institutionId == item.institutionId &&
            _unread(other.reason) &&
            other.body != null &&
            pattern.fits(other.body!))
          who(other),
    };
    return senders.length > 1 ? RuleRefusal.manySenders : null;
  }

  @override
  Future<String?> lineName(ReviewItem item) async {
    final id = item.accountId;
    if (id == null) return null;
    final accounts = await _ownAccounts(item.institutionId);
    if (accounts.length < 2) return null;
    return accounts.where((a) => a.id == id).firstOrNull?.name;
  }

  /// Those waiting to be checked from [item]'s institution that fit
  /// [pattern], [item] among them; with [accountId], only those known to
  /// be from that account's line.
  Future<List<ReviewItem>> _like(
    ReviewItem item,
    MessagePattern pattern, {
    int? accountId,
  }) async {
    final waiting = await pending();
    return [
      for (final other in waiting)
        if (other.institutionId == item.institutionId &&
            (accountId == null || other.accountId == accountId) &&
            _unread(other.reason) &&
            other.body != null &&
            pattern.fits(other.body!))
          other,
    ];
  }

  @override
  Future<bool> canKeepBalance(ReviewItem item) async {
    final body = item.body;
    return body != null &&
        RuleKind.guess(body) == RuleKind.balanceEnquiry &&
        enquiryBalanceMinor(body) != null &&
        await _balanceAccount(item) != null;
  }

  @override
  Future<NotMoney> ignore(ReviewItem item, {bool keepBalance = false}) =>
      _db.transaction(() async {
        final kept = keepBalance ? await _keepBalance(item) : null;
        await resolve(item.id);
        return NotMoney(
          more: 0,
          undo: () => _db.transaction(() async {
            await _putBack(item);
            if (kept != null) {
              await (_db.delete(
                _db.balanceObservations,
              )..where((o) => o.id.equals(kept))).go();
            }
          }),
        );
      });

  @override
  Future<NotMoney> ignoreAll(
    ReviewItem item, {
    bool keepBalance = false,
    bool onLine = false,
  }) => _db.transaction(() async {
    final refusal = await ruleRefusal(item, onLine: onLine);
    if (refusal != null) throw RuleRefused(refusal);
    final body = item.body!;
    final line = onLine ? item.accountId : null;
    final pattern = MessagePattern.of(body);
    final like = await _like(item, pattern, accountId: line);
    final rule = await _db
        .into(_db.messageRules)
        .insertReturning(
          MessageRulesCompanion.insert(
            institutionId: item.institutionId,
            kind: RuleKind.guess(body).key,
            pattern: Value(pattern.toJson()),
            action: keepBalance ? _keepBalanceAction : _setAsideAction,
            createdAt: _clock(),
            accountId: Value(line),
          ),
        );
    await _setAsideBy(rule, [
      if (!like.any((i) => i.id == item.id)) item,
      ...like,
    ]);
    return NotMoney(
      more: like.where((i) => i.id != item.id).length,
      undo: () async {
        await undoRule(rule.id);
      },
    );
  });

  @override
  Stream<List<MessageRule>> watchRules() => _db
      .customSelect(
        'SELECT r.*, (SELECT COUNT(*) FROM review_items i WHERE i.rule_id = '
        'r.id AND i.resolved_at IS NULL) AS set_aside_now, (SELECT a.name '
        'FROM accounts a WHERE a.id = r.account_id) AS line_name FROM '
        'message_rules r ORDER BY r.created_at DESC, r.id DESC',
        readsFrom: {_db.messageRules, _db.reviewItems, _db.accounts},
      )
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            if (_db.messageRules.map(row.data) case final r)
              MessageRule(
                id: r.id,
                institutionId: r.institutionId,
                kind: RuleKind.of(r.kind),
                pattern: _patternOf(r),
                keepsBalance: r.action == _keepBalanceAction,
                enabled: r.enabled,
                matchCount: r.matchCount,
                createdAt: r.createdAt,
                setAsideNow: row.read<int>('set_aside_now'),
                line: row.readNullable<String>('line_name'),
              ),
        ],
      );

  @override
  Future<void> turnOff(int id, {bool on = false}) =>
      (_db.update(_db.messageRules)..where((r) => r.id.equals(id))).write(
        MessageRulesCompanion(
          enabled: Value(on),
          disabledAt: Value(on ? null : _clock()),
        ),
      );

  @override
  Future<int> undoRule(int id) => _db.transaction(() async {
    final waiting = await (_db.select(
      _db.reviewItems,
    )..where((r) => r.ruleId.equals(id) & r.resolvedAt.isNull())).get();
    final rule = await (_db.select(
      _db.messageRules,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (rule?.action == _keepBalanceAction && waiting.isNotEmpty) {
      await (_db.delete(_db.balanceObservations)..where(
            (o) =>
                o.kind.equals(_enquiryKind) &
                o.messageHash.isIn([for (final i in waiting) i.messageHash]),
          ))
          .go();
    }
    await (_db.update(_db.reviewItems)..where((r) => r.ruleId.equals(id)))
        .write(const ReviewItemsCompanion(ruleId: Value(null)));
    await (_db.delete(_db.messageRules)..where((r) => r.id.equals(id))).go();
    return waiting.length;
  });

  @override
  Future<int> bringBack(ReviewItem item) async {
    final row = await (_db.select(
      _db.reviewItems,
    )..where((r) => r.id.equals(item.id))).getSingleOrNull();
    final ruleId = row?.ruleId;
    if (ruleId == null) return 0;
    final back = await undoRule(ruleId);
    return row!.resolvedAt == null ? back - 1 : back;
  }

  /// [items] set aside by [rule], counted on it; with its balances kept
  /// when the rule keeps them.
  Future<void> _setAsideBy(MessageRuleRow rule, List<ReviewItem> items) async {
    if (items.isEmpty) return;
    await (_db.update(_db.reviewItems)
          ..where((r) => r.id.isIn([for (final i in items) i.id])))
        .write(ReviewItemsCompanion(ruleId: Value(rule.id)));
    await _db.customUpdate(
      'UPDATE message_rules SET match_count = match_count + ? WHERE id = ?',
      variables: [Variable.withInt(items.length), Variable.withInt(rule.id)],
      updates: {_db.messageRules},
    );
    if (rule.action == _keepBalanceAction) {
      for (final item in items) {
        await _keepBalance(item);
      }
    }
  }

  /// Keeps the balance [item] shows as evidence on its institution's one
  /// account (S6): kind `enquiry`, by its message, with no transaction.
  /// Returns the observation's id; null when there is no balance, no
  /// single account, or it was kept before.
  Future<int?> _keepBalance(ReviewItem item) async {
    final body = item.body;
    if (body == null || RuleKind.guess(body) != RuleKind.balanceEnquiry) {
      return null;
    }
    final balance = enquiryBalanceMinor(body);
    final account = await _balanceAccount(item);
    if (balance == null || account == null) return null;
    final before =
        await (_db.select(_db.balanceObservations)..where(
              (o) =>
                  o.kind.equals(_enquiryKind) &
                  o.measure.equals(balanceMeasure) &
                  o.messageHash.equals(item.messageHash),
            ))
            .get();
    if (before.isNotEmpty) return null;
    return _db
        .into(_db.balanceObservations)
        .insert(
          BalanceObservationsCompanion.insert(
            accountId: Value(account.id),
            at: item.receivedAt,
            balanceMinor: rescaleMinor(
              balance,
              fromDigits: 2,
              toDigits: minorUnitDigits(account.currency),
            ),
            currency: account.currency,
            kind: _enquiryKind,
            recordedAt: _clock(),
            messageHash: Value(item.messageHash),
          ),
        );
  }

  /// The account an enquiry in [item] is about: the line it came on, when
  /// known (L-8), else the institution's one account, not a family account;
  /// null when there is none or more than one, as with two M-Pesa lines
  /// and an enquiry from before version 112, which does not say which.
  Future<Account?> _balanceAccount(ReviewItem item) async {
    final accounts = await _ownAccounts(item.institutionId);
    if (item.accountId case final id?) {
      final line = accounts.where((a) => a.id == id).firstOrNull;
      if (line != null) return line;
    }
    return accounts.length == 1 ? accounts.single : null;
  }

  /// [institutionId]'s accounts, not family accounts (Fuliza, M-Shwari).
  Future<List<Account>> _ownAccounts(String institutionId) =>
      (_db.select(_db.accounts)..where(
            (a) => a.institutionId.equals(institutionId) & a.familyOf.isNull(),
          ))
          .get();

  Future<List<MessageRuleRow>> _rulesFor(String institutionId) =>
      (_db.select(_db.messageRules)
            ..where((r) => r.institutionId.equals(institutionId))
            ..orderBy([(r) => OrderingTerm.desc(r.id)]))
          .get();

  /// Whether [item] fits [rule]: its pattern, or the fingerprint of a
  /// format remembered before version 111 ([noticeFormat]). A rule for one
  /// sender fits only its messages; one for a line (L-8, D-17) only those
  /// known to be from it, so none that waited from before version 112.
  bool _fits(MessageRuleRow rule, ReviewItem item) {
    final body = item.body;
    if (body == null) return false;
    if (rule.accountId != null && rule.accountId != item.accountId) {
      return false;
    }
    if (rule.sender != null && rule.sender != item.sender) return false;
    if (rule.fingerprint case final fingerprint?) {
      return noticeFormat(body) == fingerprint;
    }
    return _patternOf(rule)?.fits(body) ?? false;
  }

  MessagePattern? _patternOf(MessageRuleRow rule) {
    final json = rule.pattern;
    if (json == null) return null;
    return _patterns[(rule.id, json)] ??= MessagePattern.fromJson(json);
  }

  /// [item] waiting again, with its message text, as before [resolve].
  Future<void> _putBack(ReviewItem item) =>
      (_db.update(_db.reviewItems)..where((r) => r.id.equals(item.id))).write(
        ReviewItemsCompanion(
          body: Value(item.body),
          resolvedAt: const Value(null),
        ),
      );
}

/// What [ReviewInboxRepository.keepObservedBalance] did.
enum ObservedBalance {
  /// Kept on its account.
  kept,

  /// Kept from the same message before; nothing changed.
  keptBefore,

  /// No single account it fits, or one in another currency: not kept.
  noAccount,
}

const _setAsideAction = 'set_aside';
const _keepBalanceAction = 'keep_balance';
const _enquiryKind = 'enquiry';

/// A message no rule read. One the readers did read, waiting only for its
/// M-Pesa line or its Pochi la Biashara, is a payment, never set aside.
bool _unread(String reason) =>
    reason != whichLineReason && reason != pochiAskReason;

/// Whether [item] is set aside: no reader read it, and a rule set it
/// aside.
bool _isSetAside(ReviewItem item) =>
    item.ruleId != null && _unread(item.reason);

bool _same(List<ReviewItem> a, List<ReviewItem> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final reviewInboxRepositoryProvider = Provider<ReviewInboxRepository>(
  (ref) => DriftReviewInboxRepository(ref.watch(appDatabaseProvider)),
);

/// The unanswered "Add Pochi la Biashara?" items in [db] that kept their
/// text, oldest first.
Future<List<ReviewItem>> pochiAskItems(AppDatabase db) =>
    (db.select(db.reviewItems)
          ..where(
            (r) =>
                r.reason.equals(pochiAskReason) &
                r.resolvedAt.isNull() &
                r.body.isNotNull(),
          )
          ..orderBy([(r) => OrderingTerm.asc(r.receivedAt)]))
        .get();

/// Every change to the review items, the message rules or the settings in
/// [db].
Stream<void> reviewAndSettingsUpdates(AppDatabase db) => db.tableUpdates(
  TableUpdateQuery.onAllTables([
    db.reviewItems,
    db.messageRules,
    db.appSettings,
  ]),
);
