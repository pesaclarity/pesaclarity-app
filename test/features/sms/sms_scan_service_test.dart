import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/sms_scan_marks_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/sms/application/sms_scan_service.dart';
import 'package:pesaclarity/src/features/sms/data/sms_source.dart';
import 'package:ujumbe/ujumbe.dart' show SmsMessage;

import '../../helpers/fake_sms_source.dart';
import '../../helpers/sms_samples.dart';
import '../../helpers/test_app.dart';

Institution _institution(String id) =>
    institutionCatalogue.singleWhere((i) => i.id == id);

void main() {
  late AppDatabase db;
  late FakeSmsSource source;
  late DriftSmsScanMarksRepository marks;
  late DateTime now;

  final today = DateTime.utc(2026, 10, 27, 9);

  setUp(() {
    db = openTestDatabase();
    now = today;
    marks = DriftSmsScanMarksRepository(db);
    source = FakeSmsSource(
      inbox: [
        mpesaSent(),
        mpesaTill(),
        mpesaNotice(),
        kcbDebit(),
        personal(),
        mpesaSent(
          receipt: 'TJA0000099',
          receivedAt: today.subtract(const Duration(days: 91)),
        ),
      ],
    );
    addTearDown(source.close);
  });

  SmsScanService service({int batchSize = 200}) => SmsScanService(
    source: source,
    ingestor: SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: DriftTransactionsRepository(db),
      reviewInbox: DriftReviewInboxRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    ),
    marks: marks,
    clock: () => now,
    batchSize: batchSize,
  );

  test(
    'first scan reads from the chosen start, watched senders only',
    () async {
      final progress = <(int, int)>[];
      final summary = await service(batchSize: 2).scan(
        [_institution('mpesa')],
        from: today.subtract(const Duration(days: 90)),
        onProgress: (done, total) => progress.add((done, total)),
      );

      expect(summary, const SmsIngestSummary(added: 2, forReview: 1));
      expect(source.reads.single.senders, {'MPESA'});
      expect(
        source.reads.single.since,
        today.subtract(const Duration(days: 90)),
      );
      expect(progress, [(0, 3), (2, 3), (3, 3)]);
      expect(await marks.scannedUntil('mpesa'), today);
      expect(await marks.scannedUntil('kcb'), isNull);
      // Only what was read: M-Pesa's messages from the start up to the
      // scan's start.
      final release = source.releases.single;
      expect(release.senders, {'MPESA'});
      expect(release.since, today.subtract(const Duration(days: 90)));
      expect(release.before, today);
    },
  );

  test('without a start, the first scan reads every message', () async {
    final summary = await service().scan([_institution('mpesa')]);
    expect(summary.added, 3);
    expect(source.reads.single.since, DateTime.utc(2000));
  });

  test(
    'cleared marks read again from the start, skipping what was read',
    () async {
      await service().scan([_institution('mpesa')]);
      await marks.clearAll();
      expect(await marks.scannedUntil('mpesa'), isNull);
      final again = await service().scan([_institution('mpesa')]);
      expect(again.added, 0);
      expect(source.reads.last.since, DateTime.utc(2000));
    },
  );

  test('later scans read only what is new, and new institutions '
      'from the chosen start', () async {
    await service().scan([_institution('mpesa')]);

    now = today.add(const Duration(hours: 2));
    source.inbox.add(
      mpesaSent(
        receipt: 'TJA0000012',
        receivedAt: today.add(const Duration(hours: 1)),
      ),
    );
    final summary = await service().scan([
      _institution('mpesa'),
      _institution('kcb'),
    ], from: now.subtract(const Duration(days: 90)));

    expect(summary, const SmsIngestSummary(added: 2));
    final [_, mpesa, kcb] = source.reads;
    expect(mpesa.senders, {'MPESA'});
    expect(mpesa.since, today);
    expect(kcb.senders, {'KCB'});
    expect(kcb.since, now.subtract(const Duration(days: 90)));
    // Every message the first time, then the new one and KCB's.
    expect(await db.select(db.transactions).get(), hasLength(5));
  });

  test('runs scans one at a time', () async {
    final scans = service();
    final results = await Future.wait([
      scans.scan([_institution('mpesa')]),
      scans.scan([_institution('mpesa')]),
    ]);
    expect(results.map((s) => s.added), [3, 0]);
    expect(await db.select(db.transactions).get(), hasLength(3));
  });

  test('a failed scan leaves no mark, so the next one retries', () async {
    final failing = SmsScanService(
      source: source,
      ingestor: SmsIngestor(
        accounts: DriftAccountsRepository(db),
        transactions: DriftTransactionsRepository(db),
        reviewInbox: DriftReviewInboxRepository(db),
        parse: (_, _) async => throw StateError('parser crashed'),
      ),
      marks: marks,
      clock: () => now,
    );
    await expectLater(failing.scan([_institution('mpesa')]), throwsStateError);
    expect(await marks.scannedUntil('mpesa'), isNull);
    expect(source.releases, isEmpty);
    expect((await service().scan([_institution('mpesa')])).added, 3);
  });

  test('an empty selection lets go of nothing', () async {
    await service().scan(const []);
    expect(source.releases, isEmpty);
  });

  group('a large inbox', () {
    // Twelve payments a minute apart, from an hour before the first scan.
    List<SmsMessage> payments({int count = 12, bool oneMoment = false}) => [
      for (var i = 0; i < count; i++)
        mpesaSent(
          receipt: 'TJB${(100 + i).toString().padLeft(7, '0')}',
          receivedAt: today.subtract(
            Duration(minutes: oneMoment ? 60 : 60 - i),
          ),
        ),
    ];

    SmsScanService chunked(SmsSource from, {int chunkSize = 5}) =>
        SmsScanService(
          source: from,
          ingestor: SmsIngestor(
            accounts: DriftAccountsRepository(db),
            transactions: DriftTransactionsRepository(db),
            reviewInbox: DriftReviewInboxRepository(db),
            parse: (packs, messages) async => parseAll(packs, messages),
          ),
          marks: marks,
          clock: () => now,
          batchSize: 2,
          chunkSize: chunkSize,
        );

    test('is read a chunk at a time, oldest first, and every message is '
        'added once', () async {
      final inbox = FakeSmsSource(inbox: payments());
      addTearDown(inbox.close);
      final progress = <(int, int)>[];
      final summary = await chunked(inbox).scan([
        _institution('mpesa'),
      ], onProgress: (done, total) => progress.add((done, total)));

      expect(summary.added, 12);
      // Chunks of five start at the last one's last moment: 5, 5 (one read
      // again), 4 (one read again).
      expect(inbox.reads, hasLength(3));
      expect(inbox.reads[1].since, today.subtract(const Duration(minutes: 56)));
      expect(progress.first, (0, 12));
      expect(progress.last.$2, 12);
      expect(await marks.scannedUntil('mpesa'), today);
      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(12));
    });

    test('a scan stopped part way goes on from its last chunk', () async {
      final stops = _StopsAfterReads(1, inbox: payments());
      addTearDown(stops.close);
      await expectLater(
        chunked(stops).scan([_institution('mpesa')]),
        throwsA(isA<StateError>()),
      );
      // The first chunk is kept, and where it ended.
      expect(await db.select(db.transactions).get(), hasLength(5));
      final resumeAt = today.subtract(const Duration(minutes: 56));
      expect(await marks.scannedUntil('mpesa'), resumeAt);

      final inbox = FakeSmsSource(inbox: payments());
      addTearDown(inbox.close);
      final summary = await chunked(inbox).scan([_institution('mpesa')]);
      expect(inbox.reads.first.since, resumeAt);
      expect(summary.added, 7);
      expect(await db.select(db.transactions).get(), hasLength(12));
      expect(await marks.scannedUntil('mpesa'), today);
    });

    test(
      'a chunk all at one moment does not read the same chunk forever',
      () async {
        final inbox = FakeSmsSource(inbox: payments(oneMoment: true));
        addTearDown(inbox.close);
        await chunked(inbox).scan([_institution('mpesa')]);
        // The same five again add nothing, so it goes on past that
        // moment. Five thousand messages from one sender in one millisecond
        // do not happen; this shows the scan always ends.
        expect(inbox.reads, hasLength(3));
        expect(
          inbox.reads[2].since,
          today.subtract(const Duration(minutes: 60, milliseconds: -1)),
        );
      },
    );

    test('a phone side that sends everything at once still keeps its '
        'place every chunk', () async {
      // 0.5.26's reader ignores the limit; a patch runs on it.
      final all = _IgnoresLimit(9, inbox: payments());
      addTearDown(all.close);
      var batches = 0;
      final service = SmsScanService(
        source: all,
        ingestor: SmsIngestor(
          accounts: DriftAccountsRepository(db),
          transactions: DriftTransactionsRepository(db),
          reviewInbox: DriftReviewInboxRepository(db),
          // The phone stops the app while the sixth batch is saved.
          parse: (packs, messages) async {
            if (++batches == 6) throw StateError('stopped');
            return parseAll(packs, messages);
          },
        ),
        marks: marks,
        clock: () => now,
        batchSize: 2,
        chunkSize: 5,
      );
      await expectLater(
        service.scan([_institution('mpesa')]),
        throwsA(isA<StateError>()),
      );
      expect(all.reads, hasLength(1));
      expect(await db.select(db.transactions).get(), hasLength(10));
      // Kept at the batch that passed five messages (the sixth); the next
      // scan reads from there, and what it reads again is not added twice.
      expect(
        await marks.scannedUntil('mpesa'),
        today.subtract(const Duration(minutes: 55)),
      );
    });

    test('screens hear of the scan once, when it ends', () async {
      final gate = LedgerChangeGate();
      addTearDown(gate.dispose);
      final notices = <void>[];
      final sub = gate
          .gate(DriftTransactionsRepository(db).watchChanges())
          .listen(notices.add);
      addTearDown(sub.cancel);
      final inbox = FakeSmsSource(inbox: payments());
      addTearDown(inbox.close);
      final service = SmsScanService(
        source: inbox,
        ingestor: SmsIngestor(
          accounts: DriftAccountsRepository(db),
          transactions: DriftTransactionsRepository(db),
          reviewInbox: DriftReviewInboxRepository(db),
          parse: (packs, messages) async => parseAll(packs, messages),
        ),
        marks: marks,
        clock: () => now,
        batchSize: 2,
        chunkSize: 5,
        quietly: gate.during,
      );
      await service.scan([_institution('mpesa')]);
      await pumpEventQueue();
      expect(notices, hasLength(1));
      // Outside a scan, each change is heard.
      await db.customUpdate(
        'UPDATE transactions SET id = id',
        updates: {db.transactions},
      );
      await pumpEventQueue();
      expect(notices, hasLength(2));
    });
  });
}

/// An inbox whose reads fail after [allowed] of them: the phone stopping
/// the app part way through a scan.
class _StopsAfterReads extends FakeSmsSource {
  _StopsAfterReads(this.allowed, {super.inbox});

  final int allowed;
  var _done = 0;

  @override
  Future<List<SmsMessage>> readInbox({
    required Set<String> senders,
    required DateTime since,
    int? limit,
  }) async {
    if (_done++ >= allowed) throw StateError('stopped');
    return super.readInbox(senders: senders, since: since, limit: limit);
  }
}

/// 0.5.26's phone side: every message at once, whatever the limit, and
/// reads that fail after [allowed] of them.
class _IgnoresLimit extends FakeSmsSource {
  _IgnoresLimit(this.allowed, {super.inbox});

  final int allowed;
  var _done = 0;

  @override
  Future<List<SmsMessage>> readInbox({
    required Set<String> senders,
    required DateTime since,
    int? limit,
  }) async {
    if (_done++ >= allowed) throw StateError('stopped');
    return super.readInbox(senders: senders, since: since);
  }
}
