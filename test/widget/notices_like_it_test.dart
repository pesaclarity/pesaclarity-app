import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/mappers/review_mappers.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_family.dart'
    show pochiAskReason;
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart'
    show whichLineReason;
import 'package:pesaclarity/src/domain/reader/message_reading.dart';
import 'package:pesaclarity/src/domain/reader/notice_format.dart';
import 'package:pesaclarity/src/domain/reader/rule_reader.dart';
import 'package:pesaclarity/src/features/review/application/review_draft.dart';
import 'package:pesaclarity/src/features/review/application/review_providers.dart';
import 'package:pesaclarity/src/features/review/presentation/not_money_sheet.dart';
import 'package:pesaclarity/src/features/review/presentation/review_message_screen.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../domain/fixtures.dart';
import '../features/balances/balances_harness.dart';
import '../helpers/app_fonts.dart';
import '../helpers/test_app.dart';

// "Not a transaction" opens the Not money sheet (Phase 1, screen 1, S5).
// D-14 changed what it does: before, clearing a notice remembered its
// format at once and set the others like it aside; now "Ignore this
// message" clears it alone, and "Ignore similar messages" makes a rule at
// once, after showing how many it sets aside. Those set aside are kept
// where the person can add one that is money; a message that moves money
// is never ruled out with others like it.

/// A made-up offer, the same each time but for its short reference.
String _offer(int ref) =>
    'Dear Customer, enjoy double data this weekend. Dial *000# to buy a '
    'bundle. T&Cs apply. Ref $ref';

/// A payment in nearly the same words.
String _payment(int ref, String amount) =>
    'Dear Customer, enjoy double data this weekend. You have received '
    'Ksh$amount from AMANI WANJIRU 0700000000. Ref $ref';

/// A made-up balance enquiry.
String _enquiry(String amount, String ref) =>
    'Your M-PESA balance was Ksh$amount on 12/12/26 at 9:14 AM. Ref $ref.';

const _outage =
    'Dear Customer, M-PESA services will be briefly unavailable tonight '
    'from 11 PM for planned maintenance.';

/// Made-up messages that show money in each way a bank or wallet prints
/// it, each with [n] where a later copy differs: none of them is a notice.
final _moneyForms = <String, String Function(int n)>{
  '/=': (n) => 'You have received 5,000/= from JOHN KAMAU on $n/11/26. Ref 12',
  'four digits': (n) =>
      'Your account has been credited with 50000 on $n/11. Ref 12',
  'KES:': (n) => 'Amount KES:500 received from JOHN KAMAU on $n/11. Ref 12',
  'after the number': (n) =>
      'You have received 500 KES from JOHN KAMAU on $n/11. Ref 12',
  'two spaces': (n) => 'KES  500 received from JOHN KAMAU on $n/11. Ref 12',
  'Kshs:': (n) => 'Kshs:1,500 deposited to your account on $n/11. Ref 12',
};

void main() {
  late AppDatabase db;
  late List<int> ids;

  Future<void> seed(List<String> bodies) async {
    ids = [
      for (final (i, body) in bodies.indexed)
        await db
            .into(db.reviewItems)
            .insert(
              ReviewItemsCompanion.insert(
                institutionId: 'mpesa',
                sender: 'MPESA',
                receivedAt: eat(2026, 11, 14, 8, i),
                messageHash: 'notice-$i',
                body: Value(body),
                reason: 'no rule matched',
              ),
            ),
    ];
  }

  Future<void> mpesaAccounts(int n) async {
    for (var i = 1; i <= n; i++) {
      await db.customStatement(
        'INSERT INTO accounts (id, name, type, currency, '
        'opening_balance_minor, opening_date, institution_id) VALUES '
        "($i, 'M-Pesa $i', 'mpesa', 'KES', 0, 1790000000, 'mpesa')",
      );
    }
  }

  List<String> bodies(List<ReviewItem> items) => [
    for (final item in items) item.body!,
  ];

  Future<List<String>> waiting(WidgetTester tester) async => bodies(
    (await tester.runAsync(() => DriftReviewInboxRepository(db).pending()))!,
  );

  Future<List<String>> setAside(WidgetTester tester) async => bodies(
    (await tester.runAsync(() => DriftReviewInboxRepository(db).setAside()))!,
  );

  Future<bool> arrives(
    ReviewInboxRepository inbox,
    String body,
    String hash, {
    String reason = 'no rule matched',
  }) => inbox.addIfNew(
    institutionId: 'mpesa',
    sender: 'MPESA',
    receivedAt: eat(2026, 11, 15, 9),
    messageHash: hash,
    body: body,
    reason: reason,
  );

  /// Opens message [id] and its Not money sheet.
  Future<void> openSheet(
    WidgetTester tester,
    int id, {
    Size size = const Size(400, 900),
    double ratio = 1,
  }) async {
    await pumpBalances(
      tester,
      db,
      AppRoutes.reviewMessage(id),
      size: size,
      ratio: ratio,
    );
    await scrollTo(tester, find.byKey(const Key('review-dismiss')));
    await tester.tap(find.byKey(const Key('review-dismiss')));
    await settle(tester);
  }

  /// "Not a transaction" on message [id]: this one, or all like it.
  Future<void> notMoney(
    WidgetTester tester,
    int id, {
    bool all = false,
    bool keep = false,
    Size size = const Size(400, 900),
    double ratio = 1,
  }) async {
    await openSheet(tester, id, size: size, ratio: ratio);
    if (all) await tester.tap(find.byKey(const Key('not-money-all')));
    if (keep) await tester.tap(find.byKey(const Key('not-money-keep')));
    await tester.pump();
    // At large text the sheet scrolls to its button, as a person would.
    await tester.ensureVisible(find.byKey(const Key('not-money-set-aside')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('not-money-set-aside')));
    await settle(tester);
  }

  setUp(() => db = openTestDatabase());

  test('the note says in few words what was set aside', () {
    // Changed with D-14: a rule says how many it set aside, this one too.
    expect(checkedMessage(0), 'Not a transaction.');
    expect(checkedMessage(1), '1 set aside, rule\u00a0made.');
    expect(checkedMessage(4), '4 set aside, rule\u00a0made.');
  });

  testAppWidgets('"Ignore this message" clears it alone and remembers '
      'nothing', (tester) async {
    // Changed with D-14: the others in its format still wait.
    await tester.runAsync(
      () => seed([for (var i = 0; i < 3; i++) _offer(100 + i)]),
    );

    await notMoney(tester, ids.first);
    expect(find.text(checkedMessage(0)), findsOneWidget);
    expect(await waiting(tester), [_offer(101), _offer(102)]);
    expect(await setAside(tester), isEmpty);
    final inbox = DriftReviewInboxRepository(db);
    expect(
      await tester.runAsync(() => arrives(inbox, _offer(201), 'later')),
      isTrue,
    );
    expect(
      await tester.runAsync(() => db.select(db.messageRules).get()),
      isEmpty,
    );
  });

  testAppWidgets('"Ignore similar messages" shows the count, makes a rule at '
      'once, and sets them aside where they can be seen', (tester) async {
    await tester.runAsync(
      () => seed([
        for (var i = 0; i < 4; i++) _offer(100 + i),
        _payment(109, '500.00'),
        _outage,
      ]),
    );

    await openSheet(tester, ids.first);
    // The message with its fields marked, and the count before confirming.
    expect(find.byKey(const Key('not-money-message')), findsOneWidget);
    expect(find.text(NotMoneyText.like(4)), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-money-all')));
    await tester.pump();
    expect(find.text(NotMoneyText.setAsideN(4)), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-money-set-aside')));
    await settle(tester);

    expect(find.text(checkedMessage(4)), findsOneWidget);
    // The payment in nearly the same words, and another notice, still wait.
    expect(await waiting(tester), [_payment(109, '500.00'), _outage]);
    // The four are kept, newest first, with their text.
    expect(await setAside(tester), [
      _offer(103),
      _offer(102),
      _offer(101),
      _offer(100),
    ]);
    final rule = (await tester.runAsync(
      () => db.select(db.messageRules).getSingle(),
    ))!;
    expect(
      (rule.kind, rule.action, rule.matchCount),
      ('promotion', 'set_aside', 4),
    );

    // A later copy is set aside too, never dropped.
    final inbox = DriftReviewInboxRepository(db);
    expect(
      await tester.runAsync(() => arrives(inbox, _offer(201), 'later-offer')),
      isFalse,
    );
    await settle(tester);
    expect((await setAside(tester)).first, _offer(201));

    // Messages to check shows them under their own heading.
    await pumpBalances(tester, db, AppRoutes.review);
    await scrollTo(tester, find.byKey(const Key('review-set-aside')));
    expect(find.text('Set aside as not money'), findsOneWidget);
    expect(find.textContaining('Ref 201'), findsOneWidget);
  });

  testAppWidgets('Undo puts them all back to check and the rule goes', (
    tester,
  ) async {
    await tester.runAsync(
      () => seed([for (var i = 0; i < 3; i++) _offer(100 + i), _outage]),
    );
    Future<List<ReviewItem>> rows() async => (await tester.runAsync(
      () => (db.select(
        db.reviewItems,
      )..orderBy([(r) => OrderingTerm(expression: r.id)])).get(),
    ))!;
    final before = await rows();

    await notMoney(tester, ids.first, all: true);
    final note = find.widgetWithText(SnackBar, checkedMessage(3));
    expect(note, findsOneWidget);
    expect(await waiting(tester), [_outage]);

    await tester.tap(find.descendant(of: note, matching: find.text('Undo')));
    await settle(tester);

    expect(await rows(), before);
    expect(
      await tester.runAsync(() => db.select(db.messageRules).get()),
      isEmpty,
    );
    final inbox = DriftReviewInboxRepository(db);
    expect(
      await tester.runAsync(() => arrives(inbox, _offer(201), 'later')),
      isTrue,
    );
  });

  testAppWidgets('the note with Undo goes on its own after a few seconds', (
    tester,
  ) async {
    await tester.runAsync(() => seed([_offer(100), _offer(101)]));

    await notMoney(tester, ids.first, all: true);
    final words = checkedMessage(2);
    expect(find.text(words), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(words), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text(words), findsNothing);
    expect(await setAside(tester), [_offer(101), _offer(100)]);
  });

  testAppWidgets('a message about money is cleared on its own: "all like '
      'this" is not offered', (tester) async {
    await tester.runAsync(
      () => seed([_payment(101, '250.00'), _payment(102, '250.00')]),
    );

    await openSheet(tester, ids.first);
    expect(find.text(NotMoneyText.notOffered), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-money-all')));
    await tester.pump();
    expect(find.text(NotMoneyText.setAside), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-money-set-aside')));
    await settle(tester);
    expect(find.text('Not a transaction.'), findsOneWidget);
    expect(await waiting(tester), [_payment(102, '250.00')]);
  });

  testAppWidgets('a message with no fixed word: "all like this" is not '
      'offered, and the sheet says why (HX-55)', (tester) async {
    await tester.runAsync(
      () => seed([
        '12/12/26 9:14 AM 4,500.00 #0042 *234*1#',
        '13/12/26 9:15 AM 120.00 #0043 *234*1#',
      ]),
    );

    await openSheet(tester, ids.first);
    expect(find.text(NotMoneyText.noFixedWords), findsOneWidget);
    expect(find.text(NotMoneyText.notOffered), findsNothing);
    await tester.tap(find.byKey(const Key('not-money-all')));
    await tester.pump();
    expect(find.text(NotMoneyText.setAside), findsOneWidget);
    expect(
      await tester.runAsync(() => db.select(db.messageRules).get()),
      isEmpty,
    );
  });

  testAppWidgets('kept to its line, a rule another sender\'s messages fit '
      'is not offered, and the sheet says why (HX-55)', (tester) async {
    await tester.runAsync(() async {
      await mpesaAccounts(2);
      for (final (i, sender) in ['MPESA', 'SAFARICOM'].indexed) {
        await db
            .into(db.reviewItems)
            .insert(
              ReviewItemsCompanion.insert(
                institutionId: 'mpesa',
                sender: sender,
                receivedAt: eat(2026, 11, 14, 8, i),
                messageHash: 'line-notice-$i',
                body: Value(_offer(100 + i)),
                reason: 'no rule matched',
                accountId: const Value(1),
              ),
            );
      }
    });
    final first = (await tester.runAsync(
      () => DriftReviewInboxRepository(db).pending(),
    ))!.first;

    await openSheet(tester, first.id);
    await tester.tap(find.byKey(const Key('not-money-all')));
    await tester.pump();
    final line = find.byKey(const Key('not-money-line'));
    expect(line, findsOneWidget);
    expect(
      find.descendant(of: line, matching: find.text(NotMoneyText.manySenders)),
      findsOneWidget,
    );
    expect(tester.widget<CheckboxListTile>(line).enabled, isFalse);
    // For the whole institution it is offered: both are its messages.
    expect(find.text(NotMoneyText.setAsideN(2)), findsOneWidget);
  });

  group('money in any form is never ruled out with others', () {
    for (final MapEntry(key: form, value: message) in _moneyForms.entries) {
      test(form, () async {
        final inbox = DriftReviewInboxRepository(db);
        await arrives(inbox, message(1), 'first');
        final first = (await inbox.pending()).single;
        expect(await inbox.countLike(first), 0);
        await expectLater(inbox.ignoreAll(first), throwsStateError);
        expect(await db.select(db.messageRules).get(), isEmpty);
        expect(await arrives(inbox, message(2), 'later'), isTrue);
      });
    }

    test('a salary cleared one month still waits the next', () async {
      String salary(String month) =>
          'Dear Customer, your salary of 50,000/= from EXAMPLE EMPLOYER has '
          'been credited to A/C 0123***45 on 25/$month/2026. Ref 77$month';
      final inbox = DriftReviewInboxRepository(db);
      await arrives(inbox, salary('11'), 'nov');
      final done = await inbox.ignore((await inbox.pending()).single);
      expect(done.more, 0);
      expect(await arrives(inbox, salary('12'), 'dec'), isTrue);
      expect(bodies(await inbox.pending()), [salary('12')]);
    });
  });

  test('a KES 5,000 balance enquiry rule fits enquiries with other '
      'amounts', () async {
    final inbox = DriftReviewInboxRepository(db);
    await seed([
      _enquiry('5,000.00', 'TLC4XYZ12'),
      _enquiry('12,480.50', 'TLD9QWE34'),
      _outage,
    ]);
    final first = (await inbox.pending()).first;
    expect(await inbox.countLike(first), 2);
    final done = await inbox.ignoreAll(first);
    expect(done.more, 1);
    expect(bodies(await inbox.pending()), [_outage]);
    expect(
      await arrives(inbox, _enquiry('75.00', 'TLE1RTY56'), 'later'),
      isFalse,
    );
    final rule = await db.select(db.messageRules).getSingle();
    expect((rule.kind, rule.matchCount), ('balance_enquiry', 3));
  });

  test(
    'a payment waiting for its line or its Pochi is never set aside',
    () async {
      final inbox = DriftReviewInboxRepository(db);
      await arrives(inbox, _offer(1), 'offer');
      await inbox.ignoreAll((await inbox.pending()).single);

      expect(
        await arrives(inbox, _offer(2), 'line', reason: whichLineReason),
        isTrue,
      );
      expect(
        await arrives(inbox, _offer(3), 'pochi', reason: pochiAskReason),
        isTrue,
      );
      expect(
        bodies(await inbox.pending()),
        unorderedEquals([_offer(2), _offer(3)]),
      );
      expect(bodies(await inbox.setAside()), [_offer(1)]);
    },
  );

  test('Turn off: later ones wait, those set aside stay; Undo this rule '
      'brings them back', () async {
    final inbox = DriftReviewInboxRepository(db);
    await seed([for (var i = 0; i < 3; i++) _offer(100 + i)]);
    await inbox.ignoreAll((await inbox.pending()).first);
    final rule = (await inbox.watchRules().first).single;
    expect((rule.matchCount, rule.setAsideNow, rule.enabled), (3, 3, true));

    await inbox.turnOff(rule.id);
    expect(await arrives(inbox, _offer(201), 'later'), isTrue);
    expect(await inbox.setAside(), hasLength(3));
    expect((await inbox.watchRules().first).single.enabled, isFalse);

    await inbox.turnOff(rule.id, on: true);
    expect(await arrives(inbox, _offer(202), 'later-on'), isFalse);

    expect(await inbox.undoRule(rule.id), 4);
    expect(await inbox.setAside(), isEmpty);
    expect(await inbox.pending(), hasLength(5));
    expect(await inbox.watchRules().first, isEmpty);
  });

  test('a format remembered before version 111 still sets aside, as a '
      'rule', () async {
    final inbox = DriftReviewInboxRepository(db);
    await db
        .into(db.messageRules)
        .insert(
          MessageRulesCompanion.insert(
            institutionId: 'mpesa',
            kind: 'other',
            fingerprint: Value(noticeFormat(_offer(1))),
            action: 'set_aside',
            createdAt: scenarioNow,
          ),
        );
    expect(await arrives(inbox, _offer(2), 'later'), isFalse);
    final rule = (await inbox.watchRules().first).single;
    expect((rule.pattern, rule.matchCount), (null, 1));
  });

  group('Keep the balance', () {
    test('a rule keeps each enquiry balance as evidence; undo takes '
        'them away', () async {
      await mpesaAccounts(1);
      final inbox = DriftReviewInboxRepository(db, clock: () => scenarioNow);
      await seed([
        _enquiry('5,000.00', 'TLC4XYZ12'),
        _enquiry('12,480.50', 'TLD9QWE34'),
      ]);
      final first = (await inbox.pending()).first;
      expect(await inbox.canKeepBalance(first), isTrue);
      final done = await inbox.ignoreAll(first, keepBalance: true);
      await arrives(inbox, _enquiry('75.00', 'TLE1RTY56'), 'later');

      final kept = await (db.select(
        db.balanceObservations,
      )..orderBy([(o) => OrderingTerm(expression: o.balanceMinor)])).get();
      expect(
        [
          for (final o in kept)
            (o.accountId, o.kind, o.balanceMinor, o.transactionId),
        ],
        [
          (1, 'enquiry', 7500, null),
          (1, 'enquiry', 500000, null),
          (1, 'enquiry', 1248050, null),
        ],
      );
      expect(kept.map((o) => o.messageHash), contains('notice-0'));
      // No money moved.
      expect(await db.select(db.transactions).get(), isEmpty);

      await done.undo();
      expect(await db.select(db.balanceObservations).get(), isEmpty);
    });

    test('one message cleared with its balance kept; undo takes it '
        'away', () async {
      await mpesaAccounts(1);
      final inbox = DriftReviewInboxRepository(db, clock: () => scenarioNow);
      await seed([_enquiry('5,000.00', 'TLC4XYZ12')]);
      final done = await inbox.ignore(
        (await inbox.pending()).single,
        keepBalance: true,
      );
      expect(
        (await db.select(db.balanceObservations).getSingle()).balanceMinor,
        500000,
      );
      expect(await inbox.pending(), isEmpty);
      await done.undo();
      expect(await db.select(db.balanceObservations).get(), isEmpty);
      expect(bodies(await inbox.pending()), [
        _enquiry('5,000.00', 'TLC4XYZ12'),
      ]);
    });

    test('not offered with two M-Pesa lines, or for a notice', () async {
      await mpesaAccounts(2);
      final inbox = DriftReviewInboxRepository(db);
      await seed([_enquiry('5,000.00', 'TLC4XYZ12'), _offer(1)]);
      final [enquiry, offer] = await inbox.pending();
      expect(await inbox.canKeepBalance(enquiry), isFalse);
      expect(await inbox.canKeepBalance(offer), isFalse);
      await inbox.ignoreAll(enquiry, keepBalance: true);
      expect(await db.select(db.balanceObservations).get(), isEmpty);
    });
  });

  test('adding one set aside as money undoes its rule, so the rest come '
      'back', () async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => scenarioNow),
      ],
    );
    addTearDown(container.dispose);
    final inbox = container.read(reviewInboxRepositoryProvider);
    final review = container.read(reviewControllerProvider);
    await seed([for (var i = 0; i < 3; i++) _offer(100 + i), _outage]);
    final first = (await inbox.pending()).first;
    expect((await review.ignoreAll(first.toInfo())).more, 2);
    expect(bodies(await inbox.pending()), [_outage]);

    final copy = (await inbox.setAside()).first;
    final reading = const RuleMessageReader().read(copy.body!);
    final draft = ReviewDraft.fromReading(reading)
        .copyWith(kind: MessageKind.moneyIn, amountMinor: 50000);
    final done = await review.confirm(
      copy.toInfo(),
      draft,
      reading: reading,
      sameWay: false,
    );

    expect(done, (read: 0, back: 2));
    expect(await inbox.setAside(), isEmpty);
    expect(bodies(await inbox.pending()), [_offer(100), _offer(101), _outage]);
    // The rule is gone: a later copy waits to be checked.
    expect(await arrives(inbox, _offer(300), 'later'), isTrue);
    expect((await db.select(db.transactions).get()).single.amountMinor, 50000);
  });

  group('on a 360-wide phone', () {
    // The app's own fonts, so words take the room they take on a phone.
    setUpAll(loadAppFonts);

    for (final scale in [1.0, 2.0]) {
      testAppWidgets('the note leaves no word alone on a line, at '
          '${scale}x text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.runAsync(
          () => seed([for (var i = 0; i < 4; i++) _offer(100 + i)]),
        );
        await notMoney(
          tester,
          ids.first,
          all: true,
          size: const Size(1080, 2400),
          ratio: 3,
        );

        final words = checkedMessage(4);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(words),
        );
        double top(String part) {
          final start = words.indexOf(part);
          return paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: start,
                  extentOffset: start + part.length,
                ),
              )
              .first
              .top;
        }

        expect(paragraph.didExceedMaxLines, isFalse);
        expect(top('made.'), top('rule'));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testAppWidgets('"Ignore similar messages" can be kept to the line the '
      'message came on (L-8, D-17)', (tester) async {
    await tester.runAsync(() async {
      await mpesaAccounts(2);
      await seed([for (var i = 0; i < 3; i++) _offer(100 + i)]);
      // The first two came on line 1; the third waited from before.
      await (db.update(db.reviewItems)
            ..where((r) => r.id.isIn(ids.take(2).toList())))
          .write(const ReviewItemsCompanion(accountId: Value(1)));
    });

    await openSheet(tester, ids.first);
    expect(find.byKey(const Key('not-money-line')), findsNothing);
    await tester.tap(find.byKey(const Key('not-money-all')));
    await tester.pump();
    expect(find.text(NotMoneyText.onlyOn('M-Pesa 1')), findsOneWidget);
    expect(find.text(NotMoneyText.setAsideN(3)), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-money-line')));
    await tester.pump();
    expect(find.text(NotMoneyText.setAsideN(2)), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-money-set-aside')));
    await settle(tester);

    expect(await waiting(tester), [_offer(102)]);
    final rule = await tester.runAsync(
      () => db.select(db.messageRules).getSingle(),
    );
    expect(rule!.accountId, 1);
  });
}
