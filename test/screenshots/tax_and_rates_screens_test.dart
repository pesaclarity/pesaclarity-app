// Mockups 24 (Turn on tax), 25 (tax amendment history), 20 B (projects
// with their own rate, schema 87) and 23 B (the certificate's KES amount,
// schema 87), approved 2026-12-15, with synthetic data, for the
// accessibility check and docs/audit/screenshots. Not marketing
// screenshots.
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
import 'package:pesaclarity/src/features/consulting/presentation/new_engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/posting_gaps_cards.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/presentation/tax_obligations_section.dart';
import 'package:pesaclarity/src/features/tax/presentation/tax_opt_in_card.dart';

import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../helpers/test_app.dart';
import '../money_audit/wht_certificate_amount_test.dart' show seedWithheld;
import 'harness.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settleFrames(tester);
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await settleFrames(tester);
  await tester.tap(f);
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, Key key, String text) async {
  final field = find.descendant(
    of: find.byKey(key),
    matching: find.byType(EditableText),
  );
  await tester.scrollUntilVisible(
    field,
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.enterText(field, text);
  await settleFrames(tester);
}

void main() {
  final now = DateTime.utc(2026, 12, 15, 9);

  Widget page(
    AppDatabase db,
    String title,
    Widget body, {
    SpaceKind kind = SpaceKind.business,
  }) => ProviderScope(
    overrides: <Override>[
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => now),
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
    child: shotApp(
      Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(padding: const EdgeInsets.all(16), children: [body]),
      ),
    ),
  );

  // Mockup 24: a Personal space, tax off, then on.
  screenshot('tax-turn-on', (tester) async {
    final db = openTestDatabase();
    await tester.pumpWidget(
      page(db, 'Settings', const TaxOptInCard(), kind: SpaceKind.personal),
    );
    await _settle(tester);
    await snap(tester);
    await _tap(tester, find.byKey(const Key('tax-opt-in-switch')));
    await snap(tester, variant: 'tax-turn-on-confirm');
    await _tap(tester, find.byKey(const Key('tax-opt-in-confirm')));
    await snap(tester, variant: 'tax-turn-on-on');
  });

  // Mockup 25: Turnover Tax for September 2026, filed, amended twice.
  screenshot('tax-amendment-history', (tester) async {
    final db = openTestDatabase();
    late int id;
    await tester.runAsync(() async {
      final repo = TaxObligationsRepository(db);
      id = await repo.record(
        kind: ObligationKind.tot,
        period: '2026-09',
        dueOn: CalendarDate(2026, 10, 20),
        amountMinor: 451000,
        packVersion: '3',
        at: now,
      );
      await repo.amend(
        id,
        amountMinor: 469000,
        packVersion: '3',
        reason: 'Rent income added before filing',
        by: 'You',
        at: DateTime.utc(2026, 10, 18, 9),
      );
      await repo.markFiled(id, DateTime.utc(2026, 10, 19, 9));
      await repo.amend(
        id,
        amountMinor: 482000,
        packVersion: '3',
        reason: 'Second client invoice was missing',
        by: 'You',
        at: DateTime.utc(2026, 11, 3, 9),
        amendedReturn: 'AMEND2609.pdf',
      );
    });
    await tester.pumpWidget(
      page(db, 'Tax centre', const TaxObligationsSection()),
    );
    await _settle(tester);
    await snap(tester);
    await _tap(tester, find.byKey(Key('tax-amend-$id')));
    await snap(tester, variant: 'tax-amend-sheet');
  });

  // Mockup 20 B: projects on the engagement rate or their own.
  screenshot('consulting-engagement-projects', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(const NewEngagementScreen(clientId: 1)),
      ),
    );
    await settleFrames(tester);
    await _type(tester, const Key('engagement-name'), 'Q4 advisory');
    await _type(tester, const Key('engagement-quote'), '4800');
    await _tap(tester, find.byKey(const Key('engagement-next')));
    await _type(tester, const Key('engagement-rate'), '60');
    await _tap(tester, find.byKey(const Key('engagement-project-add')));
    await _type(tester, const Key('engagement-project-name-0'), 'Advisory');
    await _tap(tester, find.byKey(const Key('engagement-project-add')));
    await _type(tester, const Key('engagement-project-name-1'), 'Reporting');
    await _type(tester, const Key('engagement-project-rate-1'), '70');
    await snap(tester);
  });

  // Mockup 23 B: EUR 66.00 withheld, the certificate's KES amount asked.
  screenshot('invoice-certificate-amount', (tester) async {
    final db = openTestDatabase();
    final (:invoice, withheld: _) = (await tester.runAsync(
      () => seedWithheld(db),
    ))!;
    await tester.pumpWidget(
      page(db, 'INV-2026-001', InvoiceGapsCard(invoiceId: invoice)),
    );
    await _settle(tester);
    await snap(tester);
  });
}
