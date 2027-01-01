// L-8, D-17 (Phase 2): a waiting message keeps the line it came on, and
// "Ignore similar messages" can be kept to that line. A rule for one line
// fits only messages known to be from it; one for the whole institution
// fits every line. A message that waited from before version 112 has no
// line and fits only a rule for the whole institution. Synthetic data.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart'
    show lineReference;

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

String _offer(int ref) =>
    'Dear Customer, enjoy double data this weekend. Dial *000# to buy a '
    'bundle. T&Cs apply. Ref $ref';

String _enquiry(String amount, String ref) =>
    'Your M-PESA balance was Ksh$amount on 12/12/26 at 9:14 AM. Ref $ref.';

void main() {
  late AppDatabase db;
  late DriftReviewInboxRepository inbox;
  var n = 0;

  Future<void> lines(int count) async {
    for (var i = 1; i <= count; i++) {
      await db.customStatement(
        'INSERT INTO accounts (id, name, type, currency, '
        'opening_balance_minor, opening_date, institution_id, reference) '
        "VALUES ($i, 'Line $i', 'mpesa', 'KES', 0, 1790000000, 'mpesa', "
        "'${lineReference('$i')}')",
      );
    }
  }

  /// A message arriving on line [line] (none: not known); whether it waits.
  Future<bool> arrives(String body, {String? line}) => inbox.addIfNew(
    institutionId: 'mpesa',
    sender: 'MPESA',
    receivedAt: eat(2026, 11, 15, 9, n),
    messageHash: 'line-${n++}',
    body: body,
    reason: 'no rule matched',
    lineReference: line == null ? null : lineReference(line),
  );

  Future<ReviewItem> last() async => (await inbox.pending()).last;

  setUp(() {
    db = openTestDatabase();
    inbox = DriftReviewInboxRepository(db);
    n = 0;
  });

  tearDown(() => db.close());

  test('a waiting message keeps the account of the line it came on', () async {
    await lines(2);
    await arrives(_offer(1), line: '2');
    await arrives(_offer(2));
    final items = await inbox.pending();
    expect(items.map((i) => i.accountId), [2, null]);
    expect(await inbox.lineName(items.first), 'Line 2');
    expect(await inbox.lineName(items.last), isNull);
  });

  test('with one account there is no line to keep a rule to', () async {
    await lines(1);
    await arrives(_offer(1), line: '1');
    expect(await inbox.lineName(await last()), isNull);
  });

  test('a rule kept to one line sets aside only that line, now and '
      'later', () async {
    await lines(2);
    await arrives(_offer(1), line: '1');
    await arrives(_offer(2), line: '2');
    await arrives(_offer(3));
    final first = (await inbox.pending()).first;
    expect(await inbox.countLike(first), 3);
    expect(await inbox.countLike(first, onLine: true), 1);

    final done = await inbox.ignoreAll(first, onLine: true);
    expect(done.more, 0);
    final rule = await db.select(db.messageRules).getSingle();
    expect(rule.accountId, 1);
    expect((await inbox.pending()).map((i) => i.accountId), [2, null]);

    expect(await arrives(_offer(4), line: '1'), isFalse);
    expect(await arrives(_offer(5), line: '2'), isTrue);
    expect(await arrives(_offer(6)), isTrue);

    final rules = await inbox.watchRules().first;
    expect(rules.single.line, 'Line 1');
  });

  test('a rule for the whole institution fits every line and messages '
      'with none', () async {
    await lines(2);
    await arrives(_offer(1), line: '1');
    await arrives(_offer(2), line: '2');
    await arrives(_offer(3));
    final done = await inbox.ignoreAll((await inbox.pending()).first);
    expect(done.more, 2);
    expect(await inbox.pending(), isEmpty);
    expect(await arrives(_offer(4), line: '2'), isFalse);
    expect((await inbox.watchRules().first).single.line, isNull);
  });

  test('a rule cannot be kept to a line the message does not know', () async {
    await lines(2);
    await arrives(_offer(1));
    expect(await inbox.countLike(await last(), onLine: true), 0);
    expect(
      () => inbox.ignoreAll(
        ReviewItem(
          id: 1,
          institutionId: 'mpesa',
          sender: 'MPESA',
          receivedAt: eat(2026, 11, 15, 9),
          messageHash: 'line-0',
          body: _offer(1),
          reason: 'no rule matched',
        ),
        onLine: true,
      ),
      throwsStateError,
    );
  });

  test('a balance enquiry on a known line keeps its balance on that line, '
      'even with two lines', () async {
    await lines(2);
    await arrives(_enquiry('1,250.00', 'A1'), line: '2');
    await arrives(_enquiry('900.00', 'A2'));
    final items = await inbox.pending();
    expect(await inbox.canKeepBalance(items.first), isTrue);
    // From before version 112, two lines: which one is not known.
    expect(await inbox.canKeepBalance(items.last), isFalse);

    await inbox.ignore(items.first, keepBalance: true);
    final kept = await db.select(db.balanceObservations).getSingle();
    expect((kept.accountId, kept.balanceMinor), (2, 125000));
  });

  test('an old waiting message with no line keeps its value null', () async {
    await lines(2);
    await db
        .into(db.reviewItems)
        .insert(
          ReviewItemsCompanion.insert(
            institutionId: 'mpesa',
            sender: 'MPESA',
            receivedAt: eat(2026, 11, 14, 8),
            messageHash: 'old',
            body: Value(_offer(9)),
            reason: 'no rule matched',
          ),
        );
    expect((await last()).accountId, isNull);
  });
}
