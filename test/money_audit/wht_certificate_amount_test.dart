// Version 87 (doc 15 §A.7, doc 18 §6.5, owner policy 2): the KES amount
// on the KRA withholding certificate, entered on the invoice (mockup
// 23 B), clears the posting gap, and the journal posts the WHT credit at
// that documented amount with the difference to the carrying value as
// realised FX. Synthetic data: the golden EUR 1,000.00 invoice at 147.34,
// EUR 66.00 withheld, certificate KES 9,695.40.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_journal.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_posting.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/posting_gaps_cards.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';

final _at = DateTime.utc(2026, 11, 1, 9);

/// The golden invoice with EUR 66.00 withheld and no certificate amount;
/// returns the invoice and the withheld-tax row.
Future<({int invoice, int withheld})> seedWithheld(AppDatabase db) async {
  await db.becomeSpace(SpaceKind.business);
  final repo = ConsultingBillingRepository(db);
  final client = await repo.addClient(
    name: 'Northwind Sample',
    defaultCurrency: 'EUR',
    at: _at,
  );
  await repo.addDayRate(
    clientId: client,
    amountMinor: 100000,
    currency: 'EUR',
    effectiveFrom: CalendarDate(2026, 1, 1),
    at: _at,
  );
  await repo.logTime(
    clientId: client,
    date: CalendarDate(2026, 10, 2),
    minutes: 480,
    task: 'Advisory',
    at: _at,
  );
  final id = await repo.draftForPeriod(
    clientId: client,
    from: CalendarDate(2026, 10, 1),
    to: CalendarDate(2026, 10, 31),
    requestId: 'golden',
    at: _at,
    reference: 'KES',
  );
  await repo.confirmRates(
    id,
    fees: RateChoice(
      from: 'EUR',
      to: 'KES',
      rateMicros: 147340000,
      source: RateSource.manual,
      effectiveFrom: CalendarDate(2026, 10, 31),
    ),
    at: _at,
  );
  await repo.issue(id, on: CalendarDate(2026, 10, 31));
  final withheld = await repo.allocate(
    id,
    on: CalendarDate(2026, 11, 20),
    at: _at,
    amountMinor: 6600,
    kind: AllocationKind.withheldTax,
  );
  return (invoice: id, withheld: withheld);
}

void main() {
  const owed = ConsultingBook.owedToYou;

  test(
    'the certificate amount clears the gap and posts as documented',
    () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      final (:invoice, :withheld) = await seedWithheld(db);
      final repo = ConsultingBillingRepository(db);
      final journal = ConsultingJournal(db);
      expect(await journal.gaps(), hasLength(1));
      var books = await repo.booksOf(invoice);
      expect(books.balance(owed, 'EUR'), (100000, 14734000));

      await repo.setCertificateAmount(withheld, 969540);
      expect(await journal.gaps(), isEmpty);
      books = await repo.booksOf(invoice);
      expect(books.gaps, isEmpty);
      for (final p in books.postings) {
        expect(p.functionalTotal, 0, reason: p.source);
      }
      // Doc 18 §6.5: the credit at the certificate, the rest realised FX.
      expect(books.balance(ConsultingBook.withholdingTaxCredit, 'KES'), (
        969540,
        969540,
      ));
      expect(books.balance(ConsultingBook.realisedFxLoss, 'KES').$2, 2904);
      expect(books.balance(owed, 'EUR'), (93400, 14734000 - 972444));
      for (final c in ['EUR', 'KES']) {
        expect(books.balance(ConsultingBook.moneyInTransit, c), (0, 0));
      }
      // The journal takes one more balanced entry, for the withholding.
      expect((await journal.wanted()).length, greaterThan(1));
    },
  );

  test('a recorded amount is never overwritten', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final (invoice: _, :withheld) = await seedWithheld(db);
    final repo = ConsultingBillingRepository(db);
    await repo.setCertificateAmount(withheld, 969540);
    await repo.setCertificateAmount(withheld, 969540);
    expect(() => repo.setCertificateAmount(withheld, 970000), throwsStateError);
    expect(() => repo.setCertificateAmount(withheld, 0), throwsArgumentError);
  });

  testAppWidgets('mockup 23 B: entering the amount on the invoice resolves '
      'the gap, at twice the text size', (tester) async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final (:invoice, :withheld) = (await tester.runAsync(
      () => seedWithheld(db),
    ))!;
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => _at),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ListView(children: [InvoiceGapsCard(invoiceId: invoice)]),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await settleFrames(tester);
      }
    }

    await settle();
    expect(find.text('BOOKS NEED ONE THING'), findsOneWidget);
    expect(find.text('KES on the certificate'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(Key('certificate-amount-$withheld')),
        matching: find.byType(EditableText),
      ),
      '9695.40',
    );
    await tester.tap(find.byKey(Key('certificate-save-$withheld')));
    await settle();
    await settle();
    expect(find.text('BOOKS NEED ONE THING'), findsNothing);
    final row = (await tester.runAsync(
      () => (db.select(
        db.invoicePayments,
      )..where((p) => p.id.equals(withheld))).getSingle(),
    ))!;
    expect(row.certificateBaseMinor, 969540);
    expect(tester.takeException(), isNull);
  });
}
