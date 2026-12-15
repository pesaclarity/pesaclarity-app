import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/reconciliation_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoices_test.dart' show sampleInvoices;

// Mockup 08, doc 18 §7: reported, awaiting, unmatched and matched states;
// match and undo add rows, nothing is deleted. Synthetic data.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ReconciliationScreen(),
        ),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
  }

  /// EUR 1,000.00 in on 25 Nov to a EUR account.
  Future<int> moneyIn(WidgetTester tester) async {
    late int t;
    await tester.runAsync(() async {
      final bank = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Sample EUR account',
              type: AccountType.bank,
              currency: const Value('EUR'),
              openingDate: DateTime.utc(2026, 10),
            ),
          );
      t = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: bank,
              occurredAt: DateTime.utc(2026, 11, 25, 8),
              amountMinor: 100000,
              currency: const Value('EUR'),
              direction: TransactionDirection.inflow,
              source: TransactionSource.manual,
            ),
          );
    });
    return t;
  }

  testAppWidgets('match a confirmed payment, then undo it', (tester) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    final t = await moneyIn(tester);
    final repo = ConsultingBillingRepository(db);
    await tester.runAsync(() async {
      await repo.noteClientReportedPaid(oct, on: CalendarDate(2026, 11, 20));
      await repo.recordPayment(
        oct,
        on: CalendarDate(2026, 11, 25),
        at: now,
        paidMinor: 100000,
      );
    });
    await pump(tester);
    expect(find.byKey(Key('recon-reported-$oct')), findsOneWidget);
    expect(find.byKey(Key('recon-unmatched-$t')), findsOneWidget);
    final p = (await tester.runAsync(() => repo.paymentsOf(oct)))!.single;
    await tester.tap(find.byKey(Key('recon-match-${p.id}')));
    await settleFrames(tester);
    await settleFrames(tester);
    await tester.tap(find.byKey(Key('recon-pick-$t')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('Nothing waiting.'), findsOneWidget);
    expect(find.text('All money in is matched.'), findsOneWidget);
    final rows = (await tester.runAsync(() => repo.paymentsOf(oct)))!;
    // Matched by a reversal and a new linked row: three rows, none gone.
    expect(rows, hasLength(3));
    final linked = rows.last;
    expect(linked.transactionId, t);

    await tester.tap(find.byKey(Key('recon-undo-${linked.id}')));
    await settleFrames(tester);
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('recon-undo-reason')),
      'Wrong invoice',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('recon-undo-save')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('No matched payments yet.'), findsOneWidget);
    expect(find.byKey(Key('recon-unmatched-$t')), findsOneWidget);
    expect((await tester.runAsync(() => repo.paymentsOf(oct)))!, hasLength(4));
  });

  testAppWidgets('money in kept as client credit, then refunded', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    final t = await moneyIn(tester);
    await pump(tester);
    await tester.tap(find.byKey(Key('recon-credit-$t')));
    await settleFrames(tester);
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('recon-credit-client-1')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.textContaining('EUR 1,000.00 · Owed'), findsOneWidget);
    expect(find.textContaining('Owed back to the client'), findsOneWidget);
    await tester.tap(find.byKey(const Key('recon-credits-1')));
    await settleFrames(tester);
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('recon-refund')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('No client has credit.'), findsOneWidget);
  });
}
