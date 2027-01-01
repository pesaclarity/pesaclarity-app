import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoices_screen.dart';
import 'package:pesaclarity/src/features/lending/data/reminder_sharer.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// A synthetic EUR client with two invoices billed in EUR: September
/// (EUR 1,440.00, 24 days, due 15 Oct) and October (EUR 1,320.00, 22
/// days, due 15 Nov), issued on the last day of each month, both unpaid.
Future<(int, int)> sampleInvoices(
  WidgetTester tester,
  AppDatabase db,
  DateTime at,
) async {
  late (int, int) out;
  await tester.runAsync(() async {
    final repo = ConsultingBillingRepository(db);
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    Future<int> month(int m, int days) async {
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, m, 2),
        minutes: days * 480,
        task: 'Advisory',
        at: at,
      );
      final last = CalendarDate(2026, m + 1, 1).addDays(-1);
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, m, 1),
        to: last,
        requestId: 'm$m',
        at: at,
        reference: 'EUR',
      );
      await repo.issue(id, on: last);
      return id;
    }

    out = (await month(9, 24), await month(10, 22));
  });
  return out;
}

class _Sharer implements ReminderSharer {
  final shared = <String>[];

  @override
  Future<void> share(String message) async => shared.add(message);
}

void main() {
  late AppDatabase db;
  late _Sharer sharer;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() {
    db = openTestDatabase();
    sharer = _Sharer();
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(900, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ConsultingInvoicesScreen()),
        GoRoute(
          path: '/stock/consulting/invoice/:id',
          builder: (_, s) =>
              InvoiceRatesScreen(invoiceId: int.parse(s.pathParameters['id']!)),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          reminderSharerProvider.overrideWithValue(sharer),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settleFrames(tester);
  }

  testAppWidgets('by status; overdue worked out from the due date', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    await pump(tester);
    expect(
      find.textContaining('Overdue · 12 days late'),
      findsOneWidget,
    ); // Oct
    expect(
      find.textContaining('Overdue · 43 days late'),
      findsOneWidget,
    ); // Sep
    Future<void> status(String name) async {
      await tester.tap(find.byKey(const Key('invoices-status')));
      await settleFrames(tester);
      await tester.tap(find.byKey(Key('invoices-filter-$name')));
      await settleFrames(tester);
    }

    await status('paid');
    expect(find.text('No invoices here.'), findsOneWidget);
    await status('overdue');
    expect(find.text('EUR 1,440.00'), findsOneWidget);
    expect(find.text('EUR 1,320.00'), findsOneWidget);
  });

  testAppWidgets('search, client and period filters with totals per '
      'currency', (tester) async {
    await sampleInvoices(tester, db, now);
    await pump(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('invoices-total-EUR')),
        matching: find.textContaining('Total EUR 2,760.00'),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('invoices-search')), 'zzz');
    await settleFrames(tester);
    expect(find.text('No invoices here.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('invoices-search')), '');
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('invoices-filters')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('invoice-filter-period-thisMonth')));
    await tester.tap(find.byKey(const Key('invoice-filter-apply')));
    await settleFrames(tester);
    // September and October services are not this month (November).
    expect(find.text('No invoices here.'), findsOneWidget);
  });

  testAppWidgets('a late invoice shares a reminder of what is owed', (
    tester,
  ) async {
    final (sep, _) = await sampleInvoices(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$sep')));
    await settleFrames(tester);
    final remind = find.byKey(const Key('invoice-remind'));
    await tester.ensureVisible(remind);
    await tester.pump();
    expect(find.text('EUR 1,440.00 still owed'), findsOneWidget);
    await tester.tap(remind);
    await settleFrames(tester);
    expect(sharer.shared, hasLength(1));
    expect(
      sharer.shared.single,
      allOf(
        startsWith('Hello Northwind Sample, a reminder that invoice '),
        contains('EUR 1,440.00 still owed, which was due 15 Oct'),
      ),
    );
  });

  for (final (width, scale) in [(360.0, 1.0), (412.0, 1.3), (900.0, 1.0)]) {
    testAppWidgets('Record payment and Invoice package each fit on one line, '
        '${width.round()} wide at ${scale}x text (27a)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final (_, oct) = await sampleInvoices(tester, db, now);
      await pump(tester, size: Size(width, 2400));
      await tester.tap(find.byKey(Key('invoice-$oct')));
      await settleFrames(tester);
      for (final label in ['Record payment', 'Invoice package']) {
        final text = tester.renderObject<RenderParagraph>(find.text(label));
        expect(text.didExceedMaxLines, isFalse, reason: label);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testAppWidgets('a part payment with withholding leaves the rest', (
    tester,
  ) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$oct')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('invoice-pay')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('pay-partial')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('pay-amount')), '1000');
    await tester.enterText(find.byKey(const Key('pay-wht')), '66');
    await tester.pump();
    expect(find.text('Save · EUR 254.00 left'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('pay-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pay-save')));
    await settleFrames(tester);
    expect(find.textContaining('Overdue · 12 days late'), findsOneWidget);
    final a = await tester.runAsync(
      () => ConsultingBillingRepository(db).account(oct),
    );
    expect(a!.cashReceivedMinor, 100000);
    expect(a.withheldTaxMinor, 6600);
    expect(a.outstandingMinor, 25400);
  });

  testAppWidgets('exactly 5% short is offered as WHT with a certificate', (
    tester,
  ) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$oct')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('invoice-pay')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('pay-partial')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('pay-amount')), '1254');
    await tester.pump();
    expect(
      find.text('Difference EUR 66.00 = exactly 5% of the invoice'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('pay-wht-5')));
    await tester.pump();
    expect(find.byKey(const Key('pay-wht-5')), findsNothing);
    await tester.enterText(
      find.byKey(const Key('pay-certificate')),
      'WHT-SAMPLE-001',
    );
    await tester.pump();
    expect(find.text('Save'), findsOneWidget); // Nothing left.
    await tester.ensureVisible(find.byKey(const Key('pay-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pay-save')));
    await settleFrames(tester);
    final rows = await tester.runAsync(
      () => ConsultingBillingRepository(db).withholdings(),
    );
    expect(rows!.single.amountMinor, 6600);
    expect(rows.single.certificate, 'WHT-SAMPLE-001');
    expect(rows.single.currency, 'EUR');
  });

  testAppWidgets('more than is owed cannot be saved', (tester) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$oct')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('invoice-pay')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('pay-partial')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('pay-amount')), '1400');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('pay-save'))).onPressed,
      isNull,
    );
  });

  testAppWidgets('forfeit writes off the rest with a reason', (tester) async {
    final (sep, _) = await sampleInvoices(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$sep')));
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(const Key('invoice-forfeit')));
    await tester.tap(find.byKey(const Key('invoice-forfeit')));
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('forfeit-reason')),
      'Client closed, no reply',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('forfeit-save')));
    await settleFrames(tester);
    expect(find.text('Forfeited'), findsOneWidget);
    expect(find.byKey(const Key('invoice-pay')), findsNothing);
  });

  /// A synthetic EUR account with EUR 1,320.00 in on 20 November.
  Future<int> receipt(WidgetTester tester) async {
    late int id;
    await tester.runAsync(() async {
      final account = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'EUR account',
              type: AccountType.bank,
              currency: const Value('EUR'),
              openingDate: DateTime.utc(2026),
            ),
          );
      id = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: DateTime.utc(2026, 11, 20, 9),
              amountMinor: 132000,
              currency: const Value('EUR'),
              direction: TransactionDirection.inflow,
              source: TransactionSource.manual,
              counterpartyName: const Value('Northwind Sample'),
            ),
          );
    });
    return id;
  }

  Future<void> openPay(WidgetTester tester, int invoice) async {
    await tester.tap(find.byKey(Key('invoice-$invoice')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('invoice-pay')));
    await settleFrames(tester);
  }

  testAppWidgets('a payment links to its transaction and takes its day', (
    tester,
  ) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    final tx = await receipt(tester);
    await pump(tester);
    await openPay(tester, oct);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(Key('pay-tx-$tx')));
    await tester.tap(find.byKey(Key('pay-tx-$tx')));
    await tester.pump();
    // Cash, withholding and charge apart, and what they settle.
    expect(find.text('Cash received'), findsWidgets);
    expect(find.text('Settles'), findsOneWidget);
    expect(find.textContaining('20 Nov'), findsWidgets);
    await tester.ensureVisible(find.byKey(const Key('pay-save')));
    await tester.tap(find.byKey(const Key('pay-save')));
    await settleFrames(tester);
    final rows = await tester.runAsync(
      () => ConsultingBillingRepository(db).paymentsOf(oct),
    );
    expect(rows!.single.transactionId, tx);
    expect(dayKey(CalendarDate.local(rows.single.paidOn)), 20261120);
    expect(find.text('Matched'), findsOneWidget);
  });

  testAppWidgets('saving the same receipt twice records it once', (
    tester,
  ) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    final tx = await receipt(tester);
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      for (var i = 0; i < 2; i++) {
        await repo.recordPayment(
          oct,
          on: CalendarDate(2026, 11, 20),
          at: now,
          paidMinor: 132000,
          transactionId: tx,
        );
      }
      expect(await repo.paymentsOf(oct), hasLength(1));
      expect(
        await repo.receiptCandidates(oct, around: CalendarDate(2026, 11, 20)),
        isEmpty,
      );
    });
  });

  testAppWidgets('a payment is reversed on a chosen day with a reason', (
    tester,
  ) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await tester.runAsync(
      () => ConsultingBillingRepository(db).recordPayment(
        oct,
        on: CalendarDate(2026, 11, 20),
        at: now,
        paidMinor: 125400,
        withheldMinor: 6600,
      ),
    );
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$oct')));
    await settleFrames(tester);
    expect(find.text('Awaiting match'), findsOneWidget);
    expect(find.text('EUR 1,254.00'), findsWidgets);
    expect(find.text('EUR 66.00'), findsWidgets);
    final reverse = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('payment-reverse-'),
    );
    await tester.ensureVisible(reverse);
    await tester.tap(reverse);
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('reverse-reason')),
      'Bank returned it',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('reverse-save')));
    await settleFrames(tester);
    final a = await tester.runAsync(
      () => ConsultingBillingRepository(db).account(oct),
    );
    expect(a!.outstandingMinor, 132000);
    expect(find.textContaining('Reversed'), findsOneWidget);
  });

  testAppWidgets('a write-off is reversed and the amount is owed again', (
    tester,
  ) async {
    final (sep, _) = await sampleInvoices(tester, db, now);
    await tester.runAsync(
      () => ConsultingBillingRepository(db).forfeit(
        sep,
        on: CalendarDate(2026, 11, 20),
        reason: 'Client closed',
        at: now,
      ),
    );
    await pump(tester);
    await tester.tap(find.byKey(Key('invoice-$sep')));
    await settleFrames(tester);
    final reverse = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('writeoff-reverse-'),
    );
    await tester.ensureVisible(reverse);
    await tester.tap(reverse);
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('reverse-reason')),
      'Client paid after all',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('reverse-save')));
    await settleFrames(tester);
    final a = await tester.runAsync(
      () => ConsultingBillingRepository(db).account(sep),
    );
    expect(a!.badDebtMinor, 0);
    expect(a.outstandingMinor, 144000);
    expect(find.byKey(const Key('invoice-pay')), findsOneWidget);
  });
}
