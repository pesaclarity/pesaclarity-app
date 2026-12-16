import 'dart:math';

import 'package:ujumbe/ujumbe.dart' show SmsMessage;

import '../../../data/repositories/sms_scan_marks_repository.dart';
import '../../accounts/domain/institution.dart';
import '../data/sms_source.dart';
import 'sms_ingestor.dart';

/// Called as a scan works through the inbox: [done] of [total] messages.
typedef SmsScanProgress = void Function(int done, int total);

/// Reads the inbox of the selected institutions' senders into the ledger.
///
/// The first scan of an institution reads from the `from` given to [scan]
/// (every message when it is null); later scans read only what arrived
/// since the previous one started. Scans run one at a time.
class SmsScanService {
  SmsScanService({
    required this._source,
    required this._ingestor,
    required this._marks,
    DateTime Function()? clock,
    this.batchSize = 200,
    this.chunkSize = 5000,
    this._releaseUntil,
    this._quietly,
  }) : _clock = clock ?? DateTime.now;

  /// Runs a scan with ledger change notices held until it ends (see
  /// `LedgerChangeGate`), so screens recompute once per scan.
  final Future<T> Function<T>(Future<T> Function() run)? _quietly;

  /// How far a source that keeps its own copy may let go of an
  /// institution's messages once a scan that started at `startedAt` has
  /// read them; null keeps them all. Without it, up to that start.
  final Future<DateTime?> Function(Institution institution, DateTime startedAt)?
  _releaseUntil;

  final SmsSource _source;
  final SmsIngestor _ingestor;
  final SmsScanMarksRepository _marks;
  final DateTime Function() _clock;
  final int batchSize;

  /// How many messages are read from the inbox at a time.
  final int chunkSize;

  Future<void> _previous = Future.value();

  /// Before any phone kept messages: "every message".
  static final _beginning = DateTime.utc(2000);

  /// Scans the inbox for each of the [selected] institutions.
  ///
  /// With [again], every message from [from] is read again, whatever was
  /// read before, and transactions the readers now read better are updated
  /// (see [SmsIngestor.ingest]).
  Future<SmsIngestSummary> scan(
    List<Institution> selected, {
    DateTime? from,
    SmsScanProgress? onProgress,
    bool again = false,
  }) {
    Future<SmsIngestSummary> go() =>
        _scan(selected, from, onProgress, again: again);
    final quietly = _quietly;
    final run = _previous.then((_) => quietly == null ? go() : quietly(go));
    _previous = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<SmsIngestSummary> _scan(
    List<Institution> selected,
    DateTime? from,
    SmsScanProgress? onProgress, {
    required bool again,
  }) async {
    final startedAt = _clock().toUtc();
    final starts = <(Institution, DateTime)>[];
    for (final institution in selected) {
      starts.add((
        institution,
        (again ? null : await _marks.scannedUntil(institution.id)) ??
            from ??
            _beginning,
      ));
    }
    // How many there are to read, when the phone can count them without
    // reading them; otherwise the total grows as chunks are read.
    int? counted = 0;
    for (final (institution, since) in starts) {
      final n = await _source.countInbox(
        senders: institution.senderIds.toSet(),
        since: since,
      );
      counted = n == null || counted == null ? null : counted + n;
    }
    var done = 0;
    var seen = 0;
    int total() => counted == null ? seen : max(counted, seen);
    onProgress?.call(done, total());
    var summary = const SmsIngestSummary();
    for (final (institution, since) in starts) {
      final senders = institution.senderIds.toSet();
      // Read and saved a chunk at a time, oldest first, each chunk's place
      // kept as it is saved: a large inbox never sits in memory whole, and
      // a scan the phone stops goes on from its last chunk next time
      // rather than from the start. A chunk starts at the last one's last
      // moment, so nothing at that moment is missed; what is read twice is
      // the same message and is not added again.
      var at = since;
      // The messages at the last chunk's last moment, read again at the
      // start of the next chunk and left out of it.
      var atLast = const <String>{};
      String key(SmsMessage m) =>
          '${m.sender}\u0000${m.receivedAt.millisecondsSinceEpoch}\u0000${m.body}';
      while (true) {
        final chunk = await _source.readInbox(
          senders: senders,
          since: at,
          limit: chunkSize,
        );
        final fresh = [
          for (final m in chunk)
            if (!atLast.contains(key(m))) m,
        ];
        seen += fresh.length;
        // A phone side that does not know the limit sends everything at
        // once; its place is still kept every chunk's worth of messages.
        var sinceMark = 0;
        for (var i = 0; i < fresh.length; i += batchSize) {
          final batch = fresh.sublist(i, min(i + batchSize, fresh.length));
          summary += await _ingestor.ingest(batch, [institution], again: again);
          done += batch.length;
          onProgress?.call(done, total());
          sinceMark += batch.length;
          if (!again && fresh.length > chunkSize && sinceMark >= chunkSize) {
            sinceMark = 0;
            await _marks.markScanned(
              institution.id,
              batch.last.receivedAt.toUtc(),
            );
          }
        }
        if (chunk.length < chunkSize) break;
        final last = chunk.last.receivedAt.toUtc();
        if (fresh.isEmpty) {
          // A whole chunk at one moment: the phone keeps milliseconds, so
          // go on past it rather than read the same chunk again.
          at = at.add(const Duration(milliseconds: 1));
          atLast = const {};
        } else {
          at = last;
          atLast = {
            for (final m in chunk)
              if (m.receivedAt.toUtc() == last) key(m),
          };
        }
        if (!again) await _marks.markScanned(institution.id, at);
      }
      await _marks.markScanned(institution.id, startedAt);
      // Only what this scan read: this institution's messages from where it
      // started up to the scan's start. Messages of accounts this space
      // does not read wait for the space that does.
      final until = _releaseUntil == null
          ? startedAt
          : await _releaseUntil(institution, startedAt);
      if (until != null && (_releaseUntil == null || until.isAfter(since))) {
        await _source.release(senders: senders, since: since, before: until);
      }
    }
    return summary;
  }
}
