// Phase 2, L-9 (batch J, mockup approved 30 Dec 2026): a card payment in
// another currency and the account's debit a minute later, with no rate
// for their day, are asked about as "Same payment?" on Not yet sorted.
// Synthetic KCB messages: invented card, account, merchant and amounts.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/currency/application/currency_controller.dart';
import 'package:pesaclarity/src/features/review/presentation/not_yet_sorted_screen.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../helpers/test_app.dart';

/// Friday 23 October 2026, 09:00 in Nairobi.
final _now = DateTime.utc(2026, 10, 23, 6);

/// No rate for dollars on any day.
const _noRates = CurrencyConverter(base: 'KES', ownRates: {});

final _cardPair = [
  SmsMessage(
    sender: 'KCB',
    body:
        'USD 42.50 transaction made on KCB card 4111***0007 at '
        'example-store.co on 22/10/2026 21:05pm, Avail balance KES 2,310.40 '
        'Enquiries call +254700000000.',
    receivedAt: DateTime.utc(2026, 10, 22, 18, 6),
  ),
  SmsMessage(
    sender: 'KCB',
    body:
        'Dear Customer, your acc 1234567890 has been debited KES 5,482.50 '
        'Card Purchase at KCB DATA PROCESSING CENTRE at 21:06:10 on 22 OCT '
        '2026. For any queries call KCB on  +254700000000',
    receivedAt: DateTime.utc(2026, 10, 22, 18, 7),
  ),
];

void main() {
  late AppDatabase db;

  Future<void> pump(WidgetTester tester) async {
    db = openTestDatabase();
    await tester.runAsync(
      () =>
          SmsIngestor(
            accounts: DriftAccountsRepository(db),
            transactions: DriftTransactionsRepository(db, converter: _noRates),
            reviewInbox: DriftReviewInboxRepository(db),
          ).ingest(_cardPair, [
            institutionCatalogue.singleWhere((i) => i.id == 'kcb'),
          ]),
    );
    expect(
      (await tester.runAsync(() => db.select(db.transactions).get()))!,
      hasLength(2),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => _now),
          currencyConverterProvider.overrideWithValue(_noRates),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const NotYetSortedScreen(),
        ),
      ),
    );
    await settleFrames(tester);
  }

  testAppWidgets('the pair is one question, saying why it is asked', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Same payment?'), findsOneWidget);
    expect(
      find.text(
        'No rate for 22 Oct, so the two amounts cannot be checked against '
        'each other.',
      ),
      findsOneWidget,
    );
    expect(find.text('USD 42.50'), findsOneWidget);
    expect(find.text('KES 5,482.50'), findsOneWidget);
    expect(find.text('All 1'), findsOneWidget);
    expect(find.text('Looks like a duplicate'), findsNothing);
  });

  testAppWidgets('Same payment keeps one payment of the debit amount', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Same payment'));
    await settleFrames(tester);

    final rows = (await tester.runAsync(
      () => db.select(db.transactions).get(),
    ))!;
    expect(rows, hasLength(1));
    expect((rows.single.amountMinor, rows.single.currency), (4250, 'USD'));
    expect(rows.single.fxRateCurrency, 'KES');
    expect(find.text('Same payment?'), findsNothing);
    expect(
      find.text('One payment kept. The debit is in Recently deleted.'),
      findsOneWidget,
    );
  });

  testAppWidgets('Two payments keeps both and is not asked again', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Two payments'));
    await settleFrames(tester);

    expect(
      (await tester.runAsync(() => db.select(db.transactions).get()))!,
      hasLength(2),
    );
    expect(find.text('Same payment?'), findsNothing);
  });
}
