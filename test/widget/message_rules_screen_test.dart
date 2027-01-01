// Phase 1, screen 2 (S5; mockup approved as D-14): Profile › Review settings ›
// Message rules lists each rule with what it does and how many messages it
// matched; a rule can be turned off, or undone, which puts its messages
// back in Message review. Synthetic messages.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/features/review/presentation/message_rules_screen.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../domain/fixtures.dart';
import '../features/balances/balances_harness.dart';
import '../helpers/test_app.dart';

String _enquiry(String amount, String ref) =>
    'Your M-PESA balance was Ksh$amount on 12/12/26 at 9:14 AM. Ref $ref.';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  testAppWidgets('a rule is listed, turned off, then undone', (tester) async {
    final inbox = DriftReviewInboxRepository(db);
    await tester.runAsync(() async {
      for (final (i, body) in [
        _enquiry('5,000.00', 'TLC4XYZ12'),
        _enquiry('12,480.50', 'TLD9QWE34'),
      ].indexed) {
        await db
            .into(db.reviewItems)
            .insert(
              ReviewItemsCompanion.insert(
                institutionId: 'mpesa',
                sender: 'MPESA',
                receivedAt: eat(2026, 12, 12, 9, i),
                messageHash: 'enquiry-$i',
                body: Value(body),
                reason: 'no rule matched',
              ),
            );
      }
      await inbox.ignoreAll((await inbox.pending()).first);
    });

    await pumpBalances(tester, db, AppRoutes.sorting);
    await settle(tester);
    await scrollTo(tester, find.byKey(const Key('sorting-rules')));
    expect(
      find.descendant(
        of: find.byKey(const Key('sorting-rules')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('sorting-rules')));
    await settle(tester);

    expect(find.text(RuleText.title), findsOneWidget);
    expect(find.textContaining('balance enquiry'), findsOneWidget);
    expect(find.text('Set aside · 2 messages'), findsOneWidget);
    expect(find.text(RuleText.onPhone), findsOneWidget);

    await tester.tap(find.textContaining('balance enquiry'));
    await settle(tester);
    expect(find.byKey(const Key('rule-pattern')), findsOneWidget);
    expect(
      find.textContaining('balance was Kshamount on date at time'),
      findsOneWidget,
    );
    expect(find.text(RuleText.undoNote(2)), findsOneWidget);

    await tester.tap(find.byKey(const Key('rule-turn-off')));
    await settle(tester);
    expect(find.text(RuleText.offNote(2)), findsOneWidget);
    expect(find.text(RuleText.turnOn), findsOneWidget);
    expect(
      await tester.runAsync(
        () => inbox.addIfNew(
          institutionId: 'mpesa',
          sender: 'MPESA',
          receivedAt: eat(2026, 12, 13, 9),
          messageHash: 'enquiry-later',
          body: _enquiry('75.00', 'TLE1RTY56'),
          reason: 'no rule matched',
        ),
      ),
      isTrue,
    );

    await tester.tap(find.byKey(const Key('rule-undo')));
    await settle(tester);
    expect(find.text(RuleText.undone(2)), findsOneWidget);
    expect(await tester.runAsync(inbox.pending), hasLength(3));
    expect(await tester.runAsync(inbox.setAside), isEmpty);
    expect(
      await tester.runAsync(() => db.select(db.messageRules).get()),
      isEmpty,
    );
  });
}
