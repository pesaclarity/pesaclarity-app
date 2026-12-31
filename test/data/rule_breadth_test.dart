// HX-55 (doc 27 §1.4): "Ignore all like this" makes no rule broader than
// the notices it is about. A message with no fixed word left once its
// amounts, dates, times and codes are fields would fit nearly any message,
// and a rule kept to one line that messages from another sender or
// institution fit is not about that line's notices. Either is refused,
// with a reason the Not money sheet shows. Rules still never reach
// transactions already recorded. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart'
    show lineReference;
import 'package:pesaclarity/src/domain/reader/message_pattern.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

String _offer(int ref) =>
    'Dear Customer, enjoy double data this weekend. Dial *000# to buy a '
    'bundle. T&Cs apply. Ref $ref';

/// Nothing but a date, a time, an amount, a number and a short code.
String _bare(String amount) => '12/12/26 9:14 AM $amount #0042 *234*1#';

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

  Future<bool> arrives(
    String body, {
    String? line,
    String institutionId = 'mpesa',
    String sender = 'MPESA',
  }) => inbox.addIfNew(
    institutionId: institutionId,
    sender: sender,
    receivedAt: eat(2026, 11, 15, 9, n),
    messageHash: 'breadth-${n++}',
    body: body,
    reason: 'no rule matched',
    lineReference: line == null ? null : lineReference(line),
  );

  setUp(() {
    db = openTestDatabase();
    inbox = DriftReviewInboxRepository(db);
    n = 0;
  });

  tearDown(() => db.close());

  test('a pattern with no fixed word left is not a rule', () {
    expect(MessagePattern.of(_bare('4,500.00')).hasFixedWords, isFalse);
    expect(MessagePattern.of(_offer(1)).hasFixedWords, isTrue);
    // A code's letters are words that stay: "Ref" and "AB" here.
    expect(MessagePattern.of('Ref AB12 on 12/12/26').hasFixedWords, isTrue);
  });

  test('"Ignore all like this" on a message with no fixed word is refused, '
      'and nothing is set aside', () async {
    await arrives(_bare('4,500.00'));
    await arrives(_bare('120.00'));
    await arrives(_offer(1));
    final first = (await inbox.pending()).first;
    expect(await inbox.ruleRefusal(first), RuleRefusal.noFixedWords);
    expect(await inbox.countLike(first), 0);
    await expectLater(
      inbox.ignoreAll(first),
      throwsA(
        isA<RuleRefused>().having(
          (r) => r.reason,
          'reason',
          RuleRefusal.noFixedWords,
        ),
      ),
    );
    expect(await db.select(db.messageRules).get(), isEmpty);
    expect(await inbox.pending(), hasLength(3));
    expect(await arrives(_bare('99.00')), isTrue, reason: 'still waits');
  });

  test('a rule kept to a line is refused when messages from another '
      'sender fit it; for the whole institution it is still made', () async {
    await lines(2);
    await arrives(_offer(1), line: '1');
    await arrives(_offer(2), line: '2');
    // The same words from another sender and institution.
    await arrives(_offer(3), institutionId: 'airtel', sender: 'AIRTEL');
    final first = (await inbox.pending()).first;
    expect(
      await inbox.ruleRefusal(first, onLine: true),
      RuleRefusal.manySenders,
    );
    expect(await inbox.countLike(first, onLine: true), 0);
    await expectLater(
      inbox.ignoreAll(first, onLine: true),
      throwsA(isA<RuleRefused>()),
    );
    expect(await db.select(db.messageRules).get(), isEmpty);

    // For the whole institution, only its own messages fit, as before.
    expect(await inbox.ruleRefusal(first), isNull);
    expect(await inbox.countLike(first), 2);
    final done = await inbox.ignoreAll(first);
    expect(done.more, 1);
    expect((await inbox.pending()).single.institutionId, 'airtel');
  });

  test('a rule kept to a line is refused when another sender of the same '
      'institution sends messages it fits', () async {
    await lines(2);
    await arrives(_offer(1), line: '1');
    await arrives(_offer(2), line: '1', sender: 'SAFARICOM');
    final first = (await inbox.pending()).first;
    expect(
      await inbox.ruleRefusal(first, onLine: true),
      RuleRefusal.manySenders,
    );
  });

  test('one sender on one line: the rule is made as before', () async {
    await lines(2);
    await arrives(_offer(1), line: '1');
    await arrives(_offer(2), line: '1');
    final first = (await inbox.pending()).first;
    expect(await inbox.ruleRefusal(first, onLine: true), isNull);
    expect(await inbox.countLike(first, onLine: true), 2);
    final done = await inbox.ignoreAll(first, onLine: true);
    expect(done.more, 1);
    expect((await db.select(db.messageRules).getSingle()).accountId, 1);
  });

  test('a message that moves money says so', () async {
    await arrives(
      'You have received 5,000/= from JOHN KAMAU on 1/11/26. Ref 12',
    );
    final first = (await inbox.pending()).single;
    expect(await inbox.ruleRefusal(first), RuleRefusal.movesMoney);
  });
}
