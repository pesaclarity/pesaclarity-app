import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_filing_actions.dart';
import 'package:pesaclarity/src/features/tax/presentation/tax_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

// Mockup 09 D (Mark filed) and E (Create instalments), on made-up fees of
// KES 1,260,000 in 2026: an income tax estimate of KES 286,600.
void main() {
  late AppDatabase db;
  late ProviderContainer c;
  final now = eat(2026, 11, 30, 14);

  setUp(() async {
    db = openTestDatabase();
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        activeSpaceProvider.overrideWithValue(
          const Space(
            id: 'amina',
            name: 'Amina Consulting',
            kind: SpaceKind.business,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
  });

  Future<void> seed() async {
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 1, 1, 0),
          ),
        );
    await c.read(appSettingsRepositoryProvider).writeJson('business.setup', {
      'sells': 'services',
    });
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 3, 2, 9),
            amountMinor: 126000000,
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.received),
            source: TransactionSource.sms,
            counterpartyName: const Value('Bidii Traders Ltd'),
            categoryOverrideId: Value(await ensureCategory(db, salesSeed)),
          ),
        );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await settleFrames(tester);
    }
  }

  Future<void> pump(WidgetTester tester, {double scale = 1}) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: AppTheme.light, home: const TaxScreen()),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.scrollUntilVisible(
      find.byKey(key),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await settle(tester);
  }

  testAppWidgets('create instalments: four equal shares kept once, never '
      'rewritten, at twice the text size (mockup 09 E)', (tester) async {
    await tester.runAsync(seed);
    await pump(tester, scale: 2);
    await tap(tester, const Key('tax-create-instalments'));
    expect(find.text('Create 2027 instalments'), findsOneWidget);
    await tap(tester, const Key('tax-instalments-save'));
    final rows = (await tester.runAsync(
      () => db.select(db.taxObligations).get(),
    ))!;
    expect(rows.map((r) => r.period), [
      '2027-04',
      '2027-06',
      '2027-09',
      '2027-12',
    ]);
    expect(rows.map((r) => r.kind).toSet(), {'instalment'});
    expect(rows.fold(0, (s, r) => s + r.amountMinor), 28660000);
    expect(rows.first.amountMinor, 7165000);
    // Offered once: nothing to create now.
    expect(find.byKey(const Key('tax-instalment-offer')), findsNothing);

    // A later, different estimate never rewrites what is kept.
    await tester.runAsync(
      () => c
          .read(taxFilingActionsProvider)
          .createInstalments(
            InstalmentOffer(
              year: 2027,
              estimateMinor: 99999900,
              packVersion: 'other',
              instalments: [
                for (final r in rows)
                  (
                    period: r.period,
                    dueOn: CalendarDate.local(r.dueOn),
                    amountMinor: 1,
                  ),
              ],
            ),
          ),
    );
    final again = (await tester.runAsync(
      () => db.select(db.taxObligations).get(),
    ))!;
    expect(again.map((r) => r.amountMinor), rows.map((r) => r.amountMinor));
    expect(again.map((r) => r.packVersion).toSet(), {rows.first.packVersion});
  });

  testAppWidgets('mark filed sets the date only, keeps the acknowledgement, '
      'and undo is kept in the history (mockup 09 D)', (tester) async {
    await tester.runAsync(() async {
      await seed();
      final repo = TaxObligationsRepository(db);
      for (final (m, minor) in [(4, 7165000), (6, 7165000)]) {
        await repo.record(
          kind: ObligationKind.instalment,
          period: '2027-0$m',
          dueOn: CalendarDate(2027, m, 20),
          amountMinor: minor,
          packVersion: 'test',
          at: now,
        );
      }
    });
    await pump(tester);
    final first = (await tester.runAsync(
      () => db.select(db.taxObligations).get(),
    ))!.first;
    await tap(tester, Key('tax-mark-filed-${first.id}'));
    expect(find.text('Mark Instalment tax 2027-04 filed'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('tax-filed-ack')), 'KRA0001');
    await tap(tester, const Key('tax-filed-save'));
    final filed = (await tester.runAsync(
      () => (db.select(
        db.taxObligations,
      )..where((o) => o.id.equals(first.id))).getSingle(),
    ))!;
    expect(filed.filedAt, isNotNull);
    expect(filed.amountMinor, first.amountMinor);
    expect(find.text('Filed'), findsOneWidget);
    final kept = await tester.runAsync(
      () => c
          .read(appSettingsRepositoryProvider)
          .readJson('tax.filed.${first.id}'),
    );
    expect(kept!['acknowledgement'], 'KRA0001');

    await tap(tester, Key('tax-undo-filed-${first.id}'));
    final undone = (await tester.runAsync(
      () => (db.select(
        db.taxObligations,
      )..where((o) => o.id.equals(first.id))).getSingle(),
    ))!;
    expect(undone.filedAt, isNull);
    expect(undone.amountMinor, first.amountMinor);
    final history = await tester.runAsync(
      () => c
          .read(appSettingsRepositoryProvider)
          .readJson('tax.filed.${first.id}'),
    );
    expect(history!['undone'], hasLength(1));
    expect(find.byKey(Key('tax-mark-filed-${first.id}')), findsOneWidget);
  });
}
