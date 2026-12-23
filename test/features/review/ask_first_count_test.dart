// Owner decision (23 Dec 2026): on Not yet sorted, "All" counts each open
// "Ask first" question once, so a listed duplicate question never sits
// under "All 0". No category and No name count their own rows only.
// Synthetic KCB messages: invented card, account, merchant and amounts.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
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

// One KES bought 0.0078 USD that day.
const _rates = CurrencyConverter(base: 'KES', ownRates: {'USD': 0.0078});

/// A USD 42.50 card payment and a KES 5,482.50 debit a minute later: 0.6%
/// from the day's KES 5,448.72, so kept as two and asked about.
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
  testAppWidgets('the KCB card pair is one question: All 1', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(
      () =>
          SmsIngestor(
            accounts: DriftAccountsRepository(db),
            transactions: DriftTransactionsRepository(db, converter: _rates),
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
          currencyConverterProvider.overrideWithValue(_rates),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const NotYetSortedScreen(),
        ),
      ),
    );
    await settleFrames(tester);

    expect(find.text('Ask first'), findsOneWidget);
    expect(find.text('Looks like a duplicate'), findsOneWidget);
    expect(find.text('All 1'), findsOneWidget);
    expect(find.text('No category 0'), findsOneWidget);
    expect(find.text('No name 0'), findsOneWidget);
  });
}
