// Mockups 09 D and E (Mark filed, Create instalments), 20 (New
// engagement), 21 (link a draft to a retainer month) and 22 (proof on mark
// paid), approved 2026-12-15, with synthetic data, for the accessibility
// check and docs/audit/screenshots. Not marketing screenshots.
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/retainer_schedules_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/new_engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/posting_gaps_cards.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/presentation/tax_screen.dart';

import '../domain/fixtures.dart';
import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../features/consulting/posting_gaps_test.dart' show seedGaps;
import '../helpers/test_app.dart';
import 'harness.dart';
import 'personal_review_screens_test.dart' show seedRent;

class _Picker implements DocumentPicker {
  static final _file = PickedDocument(
    name: 'rent-dec-receipt.pdf',
    mimeType: 'application/pdf',
    bytes: Uint8List(188416),
  );

  @override
  Future<PickedDocument?> pickImage() async => _file;

  @override
  Future<PickedDocument?> takePhoto() async => _file;

  @override
  Future<List<PickedDocument>> pickDocuments() async => [_file];
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await settleFrames(tester);
  await tester.tap(f);
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await settleFrames(tester);
}

void main() {
  // Mockup 09: fees of KES 1,260,000 in 2026, one instalment kept.
  final taxNow = eat(2026, 11, 30, 14);
  Future<Widget> tax(WidgetTester tester, {bool keepOne = false}) async {
    final db = openTestDatabase();
    final overrides = <Override>[
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => taxNow),
      activeSpaceProvider.overrideWithValue(
        const Space(
          id: 'amina',
          name: 'Amina Consulting',
          kind: SpaceKind.business,
        ),
      ),
    ];
    await tester.runAsync(() async {
      final mpesa = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: eat(2026, 1, 1, 0),
            ),
          );
      await DriftAppSettingsRepository(db)
          .writeJson('business.setup', {'sells': 'services'});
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
      if (keepOne) {
        await TaxObligationsRepository(db).record(
          kind: ObligationKind.instalment,
          period: '2026-12',
          dueOn: CalendarDate(2026, 12, 20),
          amountMinor: 4950000,
          packVersion: '2026.12',
          at: taxNow,
        );
      }
    });
    return ProviderScope(
      overrides: overrides,
      child: shotApp(const TaxScreen()),
    );
  }

  screenshot('tax-mark-filed', (tester) async {
    await tester.pumpWidget(await tax(tester, keepOne: true));
    await settleFrames(tester);
    // The only obligation kept, so id 1.
    await _tap(tester, find.byKey(const Key('tax-mark-filed-1')));
    await snap(tester);
  });
  screenshot('tax-create-instalments', (tester) async {
    await tester.pumpWidget(await tax(tester));
    await settleFrames(tester);
    await _tap(tester, find.byKey(const Key('tax-create-instalments')));
    await snap(tester);
  });

  // Mockups 20 and 21: Northwind Sample, EUR.
  final now = DateTime.utc(2026, 11, 27, 9);
  Widget consulting(AppDatabase db, Widget screen) => ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => now),
    ],
    child: shotApp(screen),
  );

  screenshot('consulting-new-engagement', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.pumpWidget(
      consulting(db, const NewEngagementScreen(clientId: 1)),
    );
    await settleFrames(tester);
    await snap(tester);
  });
  screenshot('consulting-retainer-link', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    late int e;
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      await repo.logTime(
        clientId: 1,
        date: CalendarDate(2026, 11, 2),
        minutes: 20 * 480,
        task: 'Advisory',
        at: now,
      );
      await repo.draftForPeriod(
        clientId: 1,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov',
        at: now,
        reference: 'EUR',
      );
      e = await db
          .into(db.engagements)
          .insert(
            EngagementsCompanion.insert(
              client: 'Northwind Sample',
              name: 'Q4 advisory',
              currency: 'EUR',
              quoteMinor: 480000,
              createdAt: now,
              clientId: const Value(1),
            ),
          );
      await RetainerSchedulesRepository(db).plan(
        e,
        from: YearMonth(2026, 11),
        months: 3,
        amountMinor: 120000,
        currency: 'EUR',
      );
    });
    await tester.pumpWidget(consulting(db, EngagementScreen(engagementId: e)));
    await settleFrames(tester);
    await _tap(tester, find.byKey(const Key('retainer-link-2026-11')));
    await snap(tester);
  });

  // Mockup 22: rent of KES 32,000 due 1 December, a receipt attached.
  screenshot('plan-mark-paid-proof', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedRent(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => eat(2026, 12, 5, 9)),
          documentPickerProvider.overrideWithValue(_Picker()),
        ],
        child: shotApp(const PlanScreen()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    final mark = find.text('Mark paid');
    await tester.scrollUntilVisible(mark, 200);
    await settleFrames(tester);
    await tester.tap(mark);
    await settleFrames(tester);
    await _tap(tester, find.byKey(const Key('proof-choose')));
    await snap(tester);
  });

  // Mockup 23: a supplier payment in USD with no rate to KES.
  screenshot('books-posting-gaps', (tester) async {
    final db = (await tester.runAsync(() => seedGaps(withRate: false)))!;
    await tester.pumpWidget(
      consulting(
        db,
        Scaffold(
          appBar: AppBar(title: const Text('Full records')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: const [BooksGapsSection()],
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
