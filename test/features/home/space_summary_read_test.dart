// HX-32: a space's summary added its accounts' balances in their own
// units whatever the currency, and a failed read showed as "Shows once
// this space has transactions." Now the balance converts at the day's rate
// with an account that has none left out and named, and a failed read says
// so. Synthetic data only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/income/income_sources.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_summary.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/cash_flow_forecast_provider.dart';
import 'package:pesaclarity/src/features/home/application/health_index_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/home/application/upcoming_bills_provider.dart';
import 'package:pesaclarity/src/features/home/presentation/home_screen.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/review/application/review_providers.dart';
import 'package:pesaclarity/src/features/review/application/skip_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/routing_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/journal_reads.dart';

class _Sources extends IncomeSourcesController {
  @override
  Future<IncomeSources> build() async => const IncomeSources({});
}

Future<void> _pump(
  WidgetTester tester,
  Future<SpaceSummary?> Function() summary,
) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 20, 6)),
        activeSpaceProvider.overrideWithValue(
          const Space(
            id: 'grp1',
            name: 'Test chama',
            kind: SpaceKind.savingsGroup,
          ),
        ),
        spaceSummaryProvider.overrideWith((ref) => summary()),
        skippedItemsProvider.overrideWith((ref) => Stream.value(const [])),
        incomeSourcesProvider.overrideWith(_Sources.new),
        pendingReviewProvider.overrideWith((ref) => Stream.value(const [])),
        purposeQueueProvider.overrideWith((ref) async => const []),
        safeToSpendTodayProvider.overrideWith((ref) async => null),
        untilNextMoneyProvider.overrideWith((ref) async => null),
        cashFlowForecastProvider.overrideWith((ref) async => null),
        healthIndexProvider.overrideWith((ref) async => null),
        upcomingBillsProvider.overrideWith((ref) async => []),
        sharedLineQuestionsProvider.overrideWith((ref) async => const []),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a failed read says so, never "no transactions"', (tester) async {
    await _pump(
      tester,
      () async => throw StateError('synthetic: space unreadable'),
    );
    expect(
      find.text("Couldn't read this space. Nothing was changed."),
      findsOneWidget,
    );
    expect(find.text('Shows once this space has transactions.'), findsNothing);
  });

  testWidgets('a balance that leaves out an account says without what', (
    tester,
  ) async {
    await _pump(
      tester,
      () async => SpaceSummary(
        kind: SpaceKind.savingsGroup,
        from: CalendarDate(2026, 11, 1),
        inMinor: 0,
        outMinor: 0,
        balanceMinor: 500000,
        balanceWithout: const ['Dollar account'],
      ),
    );
    expect(
      find.textContaining('Without Dollar account: no exchange rate'),
      findsOneWidget,
    );
  });

  test('the balance converts each account, and leaves out one with no '
      'rate', () {
    final opened = eat(2026, 11, 1, 0);
    final kesAccount = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(5000),
      openingDate: opened,
    );
    final usd = AccountOpening(
      id: 2,
      type: AccountType.bank,
      openingBalanceMinor: 100000,
      openingDate: opened,
      currency: 'USD',
    );
    final eur = AccountOpening(
      id: 3,
      type: AccountType.bank,
      openingBalanceMinor: 100000,
      openingDate: opened,
      currency: 'EUR',
    );
    final accounts = [kesAccount, usd, eur];
    final held = journalOf(accounts, const []).totalHeldInBaseAt(
      accounts,
      at: eat(2026, 11, 20, 0),
      base: 'KES',
      converter: const CurrencyConverter(
        base: 'KES',
        ownRates: {'USD': 1 / 129},
      ),
    );
    // KES 5,000 and USD 1,000 at 129; the euros have no rate. Never
    // 5,000 + 1,000 + 1,000 "shillings".
    expect(held.minor, kes(5000) + kes(129000));
    expect(held.leftOut, {3});
  });
}
