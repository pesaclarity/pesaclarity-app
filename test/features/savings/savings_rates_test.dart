import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/account_rates_repository.dart';
import 'package:pesaclarity/src/domain/savings/account_rate.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/presentation/account_page.dart';
import 'package:pesaclarity/src/features/balances/presentation/add_account_sheet.dart';
import 'package:pesaclarity/src/features/savings/presentation/rate_fields.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

void main() {
  rateLines();
  final now = DateTime.utc(2026, 12, 5, 9);

  Future<void> pump(WidgetTester tester, AppDatabase db, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(theme: AppTheme.light, home: child),
      ),
    );
    await settle(tester);
  }

  testAppWidgets('a fixed deposit shows when it matures and what it pays', (
    tester,
  ) async {
    final db = openTestDatabase();
    await pump(
      tester,
      db,
      const Scaffold(body: SingleChildScrollView(child: AddAccountSheet())),
    );
    await tester.tap(find.byKey(const Key('add-account-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixed deposit').last);
    await tester.pumpAndSettle();
    expect(find.text(RateText.bank), findsOneWidget);
    await tester.enterText(fieldLabelled(RateText.bank), 'KCB');
    await tester.enterText(fieldLabelled(RateText.amount), '200000');
    await tester.enterText(fieldLabelled(RateText.fixedRate), '10.5');
    await tester.pump();
    // Starts today, 5 Dec, for six months, paid at maturity.
    expect(find.text('5 Jun 2027'), findsOneWidget);
    expect(find.text('10,500'), findsOneWidget);
    expect(find.text('−1,575'), findsOneWidget);
    expect(find.text('208,925'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, RateText.add));
    await settle(tester);
    final account = await tester.runAsync(
      () => db.select(db.accounts).getSingle(),
    );
    expect(account!.name, 'KCB fixed deposit');
    expect(account.type, AccountType.fixedDeposit);
    final rate = (await tester.runAsync(
      () => AccountRatesRepository(db).watch().first,
    ))![account.id]!;
    expect(rate.basisPoints, 1050);
    expect(rate.termMonths, 6);
    expect(rate.start, CalendarDate(2026, 12, 5));
  });

  testAppWidgets('a money market fund estimates a month at its yield', (
    tester,
  ) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final id = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Etica MMF',
              type: AccountType.moneyMarket,
              openingDate: DateTime.utc(2026, 11),
              openingBalanceMinor: const Value(12000000),
            ),
          );
      await AccountRatesRepository(db)
          .setYield(id, 1120, DateTime.utc(2026, 12, 2, 9));
      return id;
    }))!;
    await pump(tester, db, AccountPage(accountId: id));
    expect(find.text(RateText.currentYield), findsOneWidget);
    expect(find.textContaining('last set 2 Dec'), findsOneWidget);
    expect(find.text('1,120'), findsOneWidget);
    expect(find.text('−168'), findsOneWidget);
    expect(find.text('952'), findsOneWidget);

    await tester.enterText(fieldLabelled(RateText.currentYield), '');
    await tester.pump();
    expect(find.byKey(const Key('yield-estimate')), findsNothing);
    await tester.tap(find.byKey(const Key('account-save')));
    await settle(tester);
    expect(
      await tester.runAsync(() => AccountRatesRepository(db).watch().first),
      isEmpty,
    );
  });
}

void rateLines() {
  test('My accounts says the rate and, for a deposit, when it matures', () {
    final setAt = DateTime.utc(2026, 12, 2);
    expect(
      rateLine(
        AccountType.moneyMarket,
        AccountRate(basisPoints: 1120, setAt: setAt),
      ),
      '~11.2% variable',
    );
    expect(
      rateLine(
        AccountType.fixedDeposit,
        AccountRate(
          basisPoints: 1050,
          setAt: setAt,
          start: CalendarDate(2026, 12, 1),
          termMonths: 6,
        ),
      ),
      '10.5% fixed · matures 1 Jun 2027',
    );
    expect(rateLine(AccountType.moneyMarket, null), isNull);
    expect(
      rateLine(AccountType.bank, AccountRate(basisPoints: 1, setAt: setAt)),
      isNull,
    );
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}
