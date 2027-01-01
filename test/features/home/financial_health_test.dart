// Personal Home hierarchy (mockup 01, owner decisions 1 and 6; 08 §1 M1/M2
// and §2 H1-H4): Safe to spend first, and every automatic check once in
// Financial health below it. Nothing automatic interrupts Home (decision 6
// as revised: only a problem the person flags may).
// Synthetic accounts, receipts and amounts only.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';
import '../balances/balances_harness.dart';

/// An M-Pesa wallet: opening checkpoint on 10 Nov, an unrecorded KES 500
/// before the 12 Nov checkpoint, then [latest] reported on 13 Nov after
/// KES 1,000 came in (3,800 adds up; anything else is off).
Future<void> _seedWallet(AppDatabase db, {required int latest}) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: eat(2026, 11, 1, 0),
          institutionId: const Value('mpesa'),
        ),
      );
  var n = 0;
  TransactionsCompanion tx(
    DateTime at,
    int amount,
    int balance, {
    bool inflow = false,
  }) => TransactionsCompanion.insert(
    accountId: mpesa,
    occurredAt: at,
    amountMinor: amount,
    direction: inflow
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: Value(inflow ? TransactionKind.received : TransactionKind.till),
    counterpartyName: const Value('Example Shop'),
    source: TransactionSource.sms,
    dedupeKey: Value('fh-${n++}'),
    receiptNo: Value('TLA00001${n.toString().padLeft(2, '0')}'),
    balanceAfterMinor: Value(balance),
  );
  await DriftTransactionsRepository(db).addNew([
    tx(eat(2026, 11, 10, 9), kes(5000), kes(5000), inflow: true),
    tx(eat(2026, 11, 11, 9), kes(1200), kes(3800)),
    // (unrecorded KES 500 out here)
    tx(eat(2026, 11, 12, 9), kes(300), kes(3000)),
    tx(eat(2026, 11, 13, 9), kes(800), latest, inflow: true),
  ]);
}

Finder _key(String k) => find.byKey(Key(k));

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  testAppWidgets('M1: an earlier difference is not a warning; Financial '
      'health counts it once, below Safe to spend', (tester) async {
    await tester.runAsync(() => _seedWallet(db, latest: kes(3800)));
    await pumpBalances(tester, db, AppRoutes.home);
    expect(_key('home-critical-banner'), findsNothing);
    expect(_key('home-balance-warning'), findsNothing);
    expect(find.text('Book balance is off'), findsNothing);
    expect(_key('home-financial-health'), findsOneWidget);
    expect(
      find.descendant(
        of: _key('needs-you-balance'),
        matching: find.textContaining('matches its latest message'),
      ),
      findsOneWidget,
    );
    expect(find.text('Historical balance differences (1)'), findsOneWidget);
    expect(
      find.textContaining("does not affect today's balance"),
      findsOneWidget,
    );
    // H1: Safe to spend comes first.
    expect(
      tester.getTopLeft(_key('home-safe')).dy,
      lessThan(tester.getTopLeft(_key('home-financial-health')).dy),
    );
  });

  testAppWidgets('M2: a latest balance off by KES 500 shows once, in '
      'Financial health, with no banner', (tester) async {
    await tester.runAsync(() => _seedWallet(db, latest: kes(3300)));
    await pumpBalances(tester, db, AppRoutes.home);
    expect(_key('home-critical-banner'), findsNothing);
    expect(find.textContaining('latest balance is off'), findsOneWidget);
    expect(
      find.descendant(
        of: _key('needs-you-balance'),
        matching: find.textContaining('KES 500'),
      ),
      findsOneWidget,
    );
    expect(_key('home-balance-warning'), findsNothing);
  });

  testAppWidgets('off by more than KES 1,000 is marked important in '
      'Financial health, never as a banner', (tester) async {
    // 3,800 expected; 2,300 reported is KES 1,500 short.
    await tester.runAsync(() => _seedWallet(db, latest: kes(2300)));
    await pumpBalances(tester, db, AppRoutes.home);
    expect(_key('home-critical-banner'), findsNothing);
    expect(find.textContaining('latest balance is off'), findsOneWidget);
    expect(_key('needs-you-balance'), findsOneWidget);
    expect(
      tester.getTopLeft(_key('home-safe')).dy,
      lessThan(tester.getTopLeft(_key('needs-you-balance')).dy),
    );
  });

  testAppWidgets('messages to check and an unreadable M-Pesa confirmation '
      'are rows in Financial health, not a banner', (tester) async {
    await tester.runAsync(() async {
      await _seedWallet(db, latest: kes(3800));
      for (final (hash, body) in [
        ('fh-advert', 'Dial *334# for offers this week.'),
        (
          'fh-unread',
          'TLA0000199 Confirmed. Ksh?? sent to EXAMPLE on 14/11/26. '
              'New M-PESA balance is Ksh###.',
        ),
      ]) {
        await db
            .into(db.reviewItems)
            .insert(
              ReviewItemsCompanion.insert(
                institutionId: 'mpesa',
                sender: 'MPESA',
                receivedAt: eat(2026, 11, 14, 8),
                messageHash: hash,
                body: Value(body),
                reason: 'no rule matched',
              ),
            );
      }
    });
    await pumpBalances(tester, db, AppRoutes.home);
    expect(_key('home-critical-banner'), findsNothing);
    expect(_key('needs-you-sort'), findsOneWidget);
    expect(_key('needs-you-unread'), findsOneWidget);
    expect(find.text('Unrecognised messages (1)'), findsOneWidget);
  });

  testAppWidgets('the synthetic scenario: no "Needs you" above Safe to '
      'spend and no second notice under the year story', (tester) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.home);
    expect(_key('home-needs-you'), findsNothing);
    expect(_key('home-balance-warning'), findsNothing);
    expect(_key('home-financial-health'), findsOneWidget);
    expect(_key('needs-you-sort'), findsOneWidget);
    // The counted-twice gap ends before the latest M-Pesa balance, so it
    // is a lineage gap, not a current warning (H2, M1).
    expect(find.textContaining('latest balance is off'), findsNothing);
    expect(find.text('Historical balance differences (1)'), findsOneWidget);
  });
}
