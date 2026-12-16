// Mockups 24 (Turn on tax, Personal space) and 25 (tax amendment history
// and Amend), approved by the owner 2026-12-15, at twice the text size.
// Synthetic data: Turnover Tax of KES 3,000.00 for September 2026.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';
import 'package:pesaclarity/src/features/tax/presentation/tax_obligations_section.dart';
import 'package:pesaclarity/src/features/tax/presentation/tax_opt_in_card.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 15, 9);

Future<void> _pump(
  WidgetTester tester,
  AppDatabase db,
  Widget child, {
  required SpaceKind kind,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
        activeSpaceProvider.overrideWithValue(
          kind == SpaceKind.personal
              ? Space.personal
              : const Space(
                  id: 'sample',
                  name: 'Sample Consulting',
                  kind: SpaceKind.business,
                ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: ListView(children: [child])),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settleFrames(tester);
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await settleFrames(tester);
  await tester.tap(f);
  await _settle(tester);
}

void main() {
  group('mockup 24', () {
    testAppWidgets('off, confirm, then on with a link to the Tax centre', (
      tester,
    ) async {
      final db = openTestDatabase();
      await _pump(tester, db, const TaxOptInCard(), kind: SpaceKind.personal);
      expect(find.text(TaxOptInText.track), findsOneWidget);
      expect(find.text(TaxOptInText.offDetail), findsOneWidget);
      expect(find.text(TaxOptInText.open), findsNothing);
      // Off, existing records stay reachable (09 §2).
      expect(find.text(TaxOptInText.records), findsOneWidget);

      // "Not now" leaves it off.
      await _tap(tester, find.byKey(const Key('tax-opt-in-switch')));
      expect(find.text(TaxOptInText.confirmTitle), findsOneWidget);
      await _tap(tester, find.byKey(const Key('tax-opt-in-not-now')));
      expect(find.text(TaxOptInText.offDetail), findsOneWidget);

      await _tap(tester, find.byKey(const Key('tax-opt-in-switch')));
      await _tap(tester, find.byKey(const Key('tax-opt-in-confirm')));
      expect(find.text(TaxOptInText.onSince('15 Dec 2026')), findsOneWidget);
      expect(find.text(TaxOptInText.open), findsOneWidget);
      expect(find.text(TaxOptInText.consulting), findsOneWidget);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(TaxOptInCard)),
      );
      expect(c.read(taxSettingsProvider).value!.optedIn, isTrue);
      expect(c.read(taxAppliesProvider), isTrue);

      // Off again: nothing asked, nothing deleted.
      await _tap(tester, find.byKey(const Key('tax-opt-in-switch')));
      expect(c.read(taxSettingsProvider).value!.optedIn, isFalse);
      expect(c.read(taxAppliesProvider), isFalse);
      expect(tester.takeException(), isNull);
    });

    testAppWidgets('the text meets the contrast guideline', (tester) async {
      final db = openTestDatabase();
      final handle = tester.ensureSemantics();
      await _pump(tester, db, const TaxOptInCard(), kind: SpaceKind.personal);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await _tap(tester, find.byKey(const Key('tax-opt-in-switch')));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });

  group('mockup 25', () {
    Future<int> keep(WidgetTester tester, AppDatabase db) async =>
        (await tester.runAsync(
          () => TaxObligationsRepository(db).record(
            kind: ObligationKind.tot,
            period: '2026-09',
            dueOn: CalendarDate(2026, 10, 20),
            amountMinor: 300000,
            packVersion: '3',
            at: _now,
          ),
        ))!;

    testAppWidgets('an unfiled obligation: reason required, then the change '
        'is listed from X to Y', (tester) async {
      final db = openTestDatabase();
      final id = await keep(tester, db);
      await _pump(
        tester,
        db,
        const TaxObligationsSection(),
        kind: SpaceKind.business,
      );
      await _tap(tester, find.byKey(Key('tax-amend-$id')));
      expect(find.text('Amend Turnover Tax 2026-09'), findsOneWidget);
      expect(
        find.text('Not filed yet, so no amended return is needed.'),
        findsOneWidget,
      );
      FilledButton save() =>
          tester.widget<FilledButton>(find.byKey(const Key('tax-amend-save')));
      expect(save().onPressed, isNull);
      final amount = find.descendant(
        of: find.byKey(const Key('tax-amend-amount')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(amount, '3500');
      await tester.enterText(find.byKey(const Key('tax-amend-reason')), ' ');
      await settleFrames(tester);
      expect(
        find.text('Add a reason so the history explains this change.'),
        findsOneWidget,
      );
      expect(save().onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('tax-amend-reason')),
        'A sale left out of September',
      );
      await settleFrames(tester);
      await _tap(tester, find.byKey(const Key('tax-amend-save')));
      expect(find.text('CHANGES · 1'), findsOneWidget);
      expect(find.text('From KES 3,000 to KES 3,500'), findsOneWidget);
      expect(
        find.text('You · 15 Dec 2026 · "A sale left out of September"'),
        findsOneWidget,
      );
      // The kept obligation is untouched; the amendment is its own row.
      final row = (await tester.runAsync(
        () => (db.select(
          db.taxObligations,
        )..where((o) => o.id.equals(id))).getSingle(),
      ))!;
      expect(row.amountMinor, 300000);
      expect(tester.takeException(), isNull);
    });

    testAppWidgets('a filed obligation needs the amended return, which the '
        'history then names', (tester) async {
      final db = openTestDatabase();
      final id = await keep(tester, db);
      await tester.runAsync(
        () => TaxObligationsRepository(db).markFiled(id, _now),
      );
      await _pump(
        tester,
        db,
        const TaxObligationsSection(),
        kind: SpaceKind.business,
      );
      await _tap(tester, find.byKey(Key('tax-amend-$id')));
      await tester.enterText(
        find.byKey(const Key('tax-amend-reason')),
        'Second client invoice was missing',
      );
      await settleFrames(tester);
      final save = find.byKey(const Key('tax-amend-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('tax-amend-return')),
        'AMENDED-2026-09.pdf',
      );
      await settleFrames(tester);
      await _tap(tester, save);
      expect(find.text('Amended return:\nAMENDED-2026-09.pdf'), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });

    testAppWidgets('not shown when tax is off in a Personal space', (
      tester,
    ) async {
      final db = openTestDatabase();
      final id = await keep(tester, db);
      await _pump(
        tester,
        db,
        const TaxObligationsSection(),
        kind: SpaceKind.personal,
      );
      expect(find.byKey(Key('tax-amend-$id')), findsNothing);
    });
  });
}
