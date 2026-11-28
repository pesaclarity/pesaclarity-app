import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/reader/notice_format.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Messages from selected senders that no parser rule understood.
abstract interface class ReviewInboxRepository {
  /// Items still waiting for review, oldest first.
  Stream<List<ReviewItem>> watchPending();

  /// Items still waiting for review now, oldest first.
  Future<List<ReviewItem>> pending();

  /// Stores a message for review unless one with the same [messageHash] was
  /// stored before, even if since resolved, or it is a notice in a format
  /// the person said is not money (see [setAsideNotice]). Returns whether
  /// it was added.
  Future<bool> addIfNew({
    required String institutionId,
    required String sender,
    required DateTime receivedAt,
    required String messageHash,
    required String body,
    required String reason,
  });

  /// Marks item [id] as dealt with and deletes its message text.
  Future<void> resolve(int id);

  /// Clears [item], which the person said is not money. When it is a
  /// notice ([noticeFormat]), the others waiting from the same institution
  /// in the same format are cleared with it, and later ones in that format
  /// are not stored. Returns how many others were cleared.
  Future<int> setAsideNotice(ReviewItem item);
}

class DriftReviewInboxRepository implements ReviewInboxRepository {
  DriftReviewInboxRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  @override
  Stream<List<ReviewItem>> watchPending() => _pending().watch();

  @override
  Future<List<ReviewItem>> pending() => _pending().get();

  SimpleSelectStatement<$ReviewItemsTable, ReviewItem> _pending() =>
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
  }) async {
    final format = noticeFormat(body);
    if (format != null &&
        ((await _notices())[institutionId]?.contains(format) ?? false)) {
      return false;
    }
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
          ),
          onConflict: DoNothing(target: [_db.reviewItems.messageHash]),
        );
    return row != null;
  }

  @override
  Future<void> resolve(int id) =>
      (_db.update(_db.reviewItems)..where((r) => r.id.equals(id))).write(
        ReviewItemsCompanion(
          body: const Value(null),
          resolvedAt: Value(_clock()),
        ),
      );

  @override
  Future<int> setAsideNotice(ReviewItem item) => _db.transaction(() async {
    await resolve(item.id);
    final format = noticeFormat(item.body ?? '');
    if (format == null) return 0;
    final notices = await _notices();
    final formats = {...?notices[item.institutionId], format};
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: _noticesKey,
            value: jsonEncode({
              ...notices.map((k, v) => MapEntry(k, v.toList())),
              item.institutionId: formats.toList(),
            }),
          ),
        );
    final same = [
      for (final other in await pending())
        if (other.institutionId == item.institutionId &&
            noticeFormat(other.body ?? '') == format)
          other.id,
    ];
    for (final id in same) {
      await resolve(id);
    }
    return same.length;
  });

  /// The notice formats set aside, by institution.
  Future<Map<String, Set<String>>> _notices() async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(_noticesKey))).getSingleOrNull();
    if (row == null) return {};
    try {
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(row.value) as Map<String, Object?>).entries)
          if (value is List) key: {...value.whereType<String>()},
      };
    } on Object {
      return {};
    }
  }
}

/// Where the notice formats set aside are kept: fingerprints, never text.
const _noticesKey = 'review_notice_formats';

final reviewInboxRepositoryProvider = Provider<ReviewInboxRepository>(
  (ref) => DriftReviewInboxRepository(ref.watch(appDatabaseProvider)),
);
