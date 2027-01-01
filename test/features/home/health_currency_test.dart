// HX-31: Financial health added savings balances in their own minor units
// across currencies (a USD SACCO's cents as shillings), and counted a
// savings account nobody knows the balance of as zero. Now savings convert
// at the day's rate, an account with no rate or no balance is left out,
// and the score says what it is without. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/home/application/health_index_provider.dart';
import 'package:pesaclarity/src/features/insights/presentation/insights_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

void main() {
  group('healthIndexProvider across currencies', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          // Monday 26 October 2026, 08:00 EAT: September is scored.
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 5)),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<int> account(
      String name,
      AccountType type, {
      int opening = 0,
      String currency = 'KES',
      bool? countsOnHand,
      BalanceSource source = BalanceSource.userSet,
    }) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            currency: Value(currency),
            openingBalanceMinor: Value(opening),
            openingBalanceSource: Value(source),
            countsOnHand: Value(countsOnHand),
            openingDate: DateTime.utc(2026),
          ),
        );

    Future<void> income(int accountId, DateTime at, int amount) async {
      final salary = await db
          .into(db.categories)
          .insertOnConflictUpdate(
            CategoriesCompanion.insert(
              id: const Value(1),
              name: 'Salary',
              type: CategoryType.income,
            ),
          );
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: accountId,
              occurredAt: at,
              amountMinor: amount,
              direction: TransactionDirection.inflow,
              categoryOverrideId: Value(salary),
              source: TransactionSource.manual,
            ),
          );
    }

    test('savings in another currency with no rate are left out, and '
        'named', () async {
      final mpesa = await account('M-Pesa', AccountType.mpesa);
      await account('Sacco', AccountType.sacco, opening: 3000000);
      // USD 1,000.00: never 1,000 shillings.
      await account(
        'Dollar Sacco',
        AccountType.sacco,
        opening: 100000,
        currency: 'USD',
      );
      await income(mpesa, DateTime.utc(2026, 9, 25, 9), 10000000);

      final result = (await container.read(healthIndexProvider.future))!;
      expect(result.index.inputs.savingsBalanceMinor, 3000000);
      expect(result.leftOut, ['Dollar Sacco']);
    });

    test('a savings account nobody knows the balance of is left out, not '
        'zero', () async {
      final mpesa = await account('M-Pesa', AccountType.mpesa);
      await account('Sacco', AccountType.sacco, opening: 3000000);
      // A bank kept out of On hand (savings), whose balance nobody set.
      await account(
        'Fixed deposit',
        AccountType.bank,
        countsOnHand: false,
        source: BalanceSource.unknown,
      );
      await income(mpesa, DateTime.utc(2026, 9, 25, 9), 10000000);

      final result = (await container.read(healthIndexProvider.future))!;
      expect(result.index.inputs.savingsBalanceMinor, 3000000);
      expect(result.leftOut, ['Fixed deposit']);
    });

    test('nothing left out, nothing said', () async {
      final mpesa = await account('M-Pesa', AccountType.mpesa);
      await account('Sacco', AccountType.sacco, opening: 3000000);
      await income(mpesa, DateTime.utc(2026, 9, 25, 9), 10000000);

      final result = (await container.read(healthIndexProvider.future))!;
      expect(result.leftOut, isEmpty);
    });
  });

  group('the health card says what the score is without', () {
    Future<void> pump(WidgetTester tester, List<String> leftOut) =>
        tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: HealthWithoutLine(leftOut)),
          ),
        );

    testWidgets('one item is named', (tester) async {
      await pump(tester, const ['Dollar Sacco']);
      expect(find.text('Without Dollar Sacco'), findsOneWidget);
    });

    testWidgets('several are counted', (tester) async {
      await pump(tester, const ['Dollar Sacco', 'Fixed deposit']);
      expect(find.text('Without 2 items'), findsOneWidget);
    });

    testWidgets('nothing left out shows nothing', (tester) async {
      await pump(tester, const []);
      expect(find.byKey(const Key('health-without')), findsNothing);
    });
  });
}
