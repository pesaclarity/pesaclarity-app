// HX-30, D-30: Home's On hand gave no sign that it left out an account
// with no exchange rate, and Safe to spend showed a figure worked from that
// part. Now On hand shows its figure "Without …", and Safe to spend shows
// no figure, with Add rate and Leave out. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/accounts/account_info.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/budget/until_next_money.dart';
import 'package:pesaclarity/src/domain/income/income_sources.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';
import 'package:pesaclarity/src/domain/spaces/money_between_spaces.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/application/my_accounts_providers.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/balances/presentation/on_hand_sheet.dart';
import 'package:pesaclarity/src/features/currency/application/currency_controller.dart';
import 'package:pesaclarity/src/features/currency/data/rates_client.dart';
import 'package:pesaclarity/src/features/home/application/cash_flow_forecast_provider.dart';
import 'package:pesaclarity/src/features/home/application/health_index_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/home/application/upcoming_bills_provider.dart';
import 'package:pesaclarity/src/features/home/presentation/safe_withheld_card.dart';
import 'package:pesaclarity/src/features/home/presentation/your_month_section.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/review/application/review_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/money_between_spaces_providers.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

const _dollars = LeftOutAccount(id: 2, name: 'Dollar account', currency: 'USD');
const _euros = LeftOutAccount(id: 3, name: 'Euro account', currency: 'EUR');

class _NoRates implements RatesClient {
  @override
  Future<ExchangeRates?> fetch(String base) async => null;
}

class _FixedSources extends IncomeSourcesController {
  @override
  Future<IncomeSources> build() async =>
      const IncomeSources({IncomeSource.support});
}

UntilNextMoney _withheld(List<LeftOutAccount> withoutRate) =>
    UntilNextMoney.calculate(
      today: CalendarDate(2026, 11, 14),
      basis: NextMoneyBasis.rhythm,
      onHandAtStartMinor: 500000,
      billsMinor: 0,
      spentTodayMinor: 0,
      paceMinor: 40000,
      usualTodayMinor: 40000,
      historyDays: 60,
      nextMoney: CalendarDate(2026, 11, 24),
      withoutRate: withoutRate,
    );

Future<void> _pumpMonth(
  WidgetTester tester,
  List<LeftOutAccount> withoutRate,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        readsMpesaHereProvider.overrideWithValue(const AsyncData(false)),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 14, 6)),
        pendingReviewProvider.overrideWith((ref) => Stream.value(const [])),
        safeToSpendTodayProvider.overrideWith((ref) async => null),
        untilNextMoneyProvider.overrideWith(
          (ref) async => _withheld(withoutRate),
        ),
        onHandProvider.overrideWith(
          (ref) async => OnHand(
            byAccount: const {1: 500000},
            rainyDayMinor: 0,
            fulizaOwedMinor: 0,
            leftOutAccountIds: {for (final a in withoutRate) a.id},
          ),
        ),
        moneyBetweenSpacesProvider.overrideWith(
          (ref) async =>
              MoneyBetweenSpaces.of(const [], JournalBalances(const [])),
        ),
        incomeSourcesProvider.overrideWith(_FixedSources.new),
        cashFlowForecastProvider.overrideWith((ref) async => null),
        healthIndexProvider.overrideWith((ref) async => null),
        upcomingBillsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SingleChildScrollView(child: YourMonthSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('On hand shows its figure, without the account with no rate', (
    tester,
  ) async {
    await _pumpMonth(tester, const [_dollars]);
    final tile = find.byKey(const Key('home-on-hand'));
    expect(
      find.descendant(of: tile, matching: find.text('5,000')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile,
        matching: find.text('Without Dollar account: no exchange rate'),
      ),
      findsOneWidget,
    );
    // Runway is never worked from a part.
    expect(find.text('Not known'), findsOneWidget);
  });

  testWidgets('several accounts are counted, not named', (tester) async {
    await _pumpMonth(tester, const [_dollars, _euros]);
    expect(find.text('Without 2 accounts: no exchange rate'), findsOneWidget);
  });

  testAppWidgets('the On hand sheet names its total as a part', (tester) async {
    AccountInfo account(int id, String name, String currency) => AccountInfo(
      id: id,
      name: name,
      type: AccountType.bank,
      currency: currency,
      openingBalanceMinor: 0,
      openingDate: DateTime.utc(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onHandProvider.overrideWith(
            (ref) async => const OnHand(
              byAccount: {1: 500000},
              rainyDayMinor: 0,
              fulizaOwedMinor: 0,
              leftOutAccountIds: {2},
            ),
          ),
          accountInfosProvider.overrideWithValue(
            AsyncData({
              1: account(1, 'Shilling account', 'KES'),
              2: account(2, 'Dollar account', 'USD'),
            }),
          ),
          moneyBetweenSpacesProvider.overrideWith(
            (ref) async =>
                MoneyBetweenSpaces.of(const [], JournalBalances(const [])),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: OnHandSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('On hand: KES 5,000'), findsNothing);
    expect(
      find.text('On hand without Dollar account: KES 5,000'),
      findsOneWidget,
    );
    expect(find.text('On hand without Dollar account'), findsOneWidget);
    expect(
      find.textContaining(
        'Dollar account has no exchange rate, so Safe to spend waits.',
      ),
      findsOneWidget,
    );
  });

  group('Safe to spend withheld', () {
    late AppDatabase db;
    late int dollarsId;

    setUp(() async {
      db = openTestDatabase();
      dollarsId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Dollar account',
              type: AccountType.bank,
              currency: const Value('USD'),
              openingDate: DateTime.utc(2026),
            ),
          );
    });

    Future<void> pumpCard(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            ratesClientProvider.overrideWithValue(_NoRates()),
            clockProvider.overrideWithValue(
              () => DateTime.utc(2026, 11, 14, 6),
            ),
            deviceRegionProvider.overrideWithValue('KE'),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: SafeWithheldCard(
                withoutRate: [
                  LeftOutAccount(
                    id: dollarsId,
                    name: 'Dollar account',
                    currency: 'USD',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testAppWidgets('shows no figure, and says why', (tester) async {
      await pumpCard(tester);
      expect(find.text('Not shown'), findsOneWidget);
      expect(
        find.text(
          'Needs a rate for Dollar account. A part is never shown as the '
          'whole.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('KES'), findsNothing);
      expect(find.text('Add rate'), findsOneWidget);
      expect(find.text('Leave out Dollar account'), findsOneWidget);
    });

    testAppWidgets('Add rate asks for a rate for that currency', (
      tester,
    ) async {
      await pumpCard(tester);
      await tester.tap(find.byKey(const Key('home-safe-add-rate')));
      await tester.pumpAndSettle();
      expect(find.text('Set my own rate'), findsOneWidget);
      final code = tester.widget<TextFormField>(
        find.byKey(const Key('own-rate-code')),
      );
      expect(code.controller!.text, 'USD');
    });

    testAppWidgets('Leave out takes the account out of On hand', (
      tester,
    ) async {
      await pumpCard(tester);
      await tester.tap(find.byKey(const Key('home-safe-leave-out')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      final row = await tester.runAsync(
        () => (db.select(
          db.accounts,
        )..where((a) => a.id.equals(dollarsId))).getSingle(),
      );
      expect(row!.countsOnHand, isFalse);
    });
  });
}
