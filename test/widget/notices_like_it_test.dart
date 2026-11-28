import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../domain/fixtures.dart';
import '../features/balances/balances_harness.dart';
import '../helpers/test_app.dart';

// "It's not money" on a notice clears the others waiting in the same
// format, and keeps later ones out of Messages to check; a message about
// money is never taken for one.

/// A made-up offer, the same each time but for its reference.
String _offer(int ref) =>
    'Dear Customer, enjoy double data this weekend. Dial *000# to buy a '
    'bundle. T&Cs apply. Ref $ref';

/// A payment in nearly the same words.
String _payment(int ref, String amount) =>
    'Dear Customer, enjoy double data this weekend. You have received '
    'Ksh$amount from AMANI WANJIRU 0700000000. Ref $ref';

const _outage =
    'Dear Customer, M-PESA services will be briefly unavailable tonight '
    'from 11 PM for planned maintenance.';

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

  Future<List<String>> waiting(WidgetTester tester) async => [
    for (final item in (await tester.runAsync(
      () => DriftReviewInboxRepository(db).pending(),
    ))!)
      item.body!,
  ];

  Future<void> notMoney(WidgetTester tester, int id) async {
    await pumpBalances(tester, db, AppRoutes.reviewMessage(id));
    await scrollTo(tester, find.byKey(const Key('review-dismiss')));
    await tester.tap(find.byKey(const Key('review-dismiss')));
    await settle(tester);
  }

  setUp(() => db = openTestDatabase());

  testAppWidgets('a notice clears the others in its format and keeps later '
      'ones out', (tester) async {
    await tester.runAsync(
      () => seed([
        for (var i = 0; i < 4; i++) _offer(1000 + i),
        _payment(1009, '500.00'),
        _outage,
      ]),
    );

    await notMoney(tester, ids.first);
    expect(
      find.text('Checked. Also cleared 3 more messages like it.'),
      findsOneWidget,
    );
    // The payment in nearly the same words, and another notice, still wait.
    expect(await waiting(tester), [_payment(1009, '500.00'), _outage]);

    // A later copy of the offer stays out; a payment does not.
    final inbox = DriftReviewInboxRepository(db);
    Future<bool> arrives(String body, String hash) async =>
        (await tester.runAsync(
          () => inbox.addIfNew(
            institutionId: 'mpesa',
            sender: 'MPESA',
            receivedAt: eat(2026, 11, 15, 9),
            messageHash: hash,
            body: body,
            reason: 'no rule matched',
          ),
        ))!;
    expect(await arrives(_offer(2001), 'later-offer'), isFalse);
    expect(await arrives(_payment(2002, '700.00'), 'later-payment'), isTrue);
  });

  testAppWidgets('a message about money is cleared on its own', (tester) async {
    await tester.runAsync(
      () => seed([_payment(1001, '250.00'), _payment(1002, '250.00')]),
    );

    await notMoney(tester, ids.first);
    expect(find.text('Checked.'), findsOneWidget);
    expect(await waiting(tester), [_payment(1002, '250.00')]);
  });
}
