// Settings › This space pages in the Ledger design (Accounts, Categories,
// Payees, Currency and the converter, Business or personal), with made-up
// records, for the accessibility check and docs/audit/screenshots.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/institutions_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/accounts/presentation/choose_accounts_screen.dart';
import 'package:pesaclarity/src/features/currency/application/currency_controller.dart';
import 'package:pesaclarity/src/features/currency/application/rates_settings.dart';
import 'package:pesaclarity/src/features/currency/presentation/base_currency_screen.dart';
import 'package:pesaclarity/src/features/currency/presentation/converter_screen.dart';
import 'package:pesaclarity/src/features/payees/presentation/categories_screen.dart';
import 'package:pesaclarity/src/features/payees/presentation/payees_screen.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/spaces/presentation/business_or_personal_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

final _now = DateTime.utc(2026, 12, 18, 9);

Future<void> _spend(AppDatabase db) async {
  final account = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  final ledger = DriftTransactionsRepository(db);
  for (final (i, (name, number, minor)) in [
    ('JANE WANJIRU', '254700000101', 120000),
    ('PETER OTIENO', '254700000102', 45000),
    (null, '254700000103', 9900),
  ].indexed) {
    await ledger.add(
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: DateTime.utc(2026, 12, 10 + i, 9),
        amountMinor: minor,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.sent),
        source: TransactionSource.sms,
        counterpartyKind: const Value(PayeeIdentifierKind.phone),
        counterpartyValue: Value(number),
        counterpartyName: Value(name),
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  Future<void> Function(AppDatabase db)? seed,
  List<Override> overrides = const [],
  AppDatabase? personal,
}) async {
  final db = openTestDatabase();
  if (seed != null) await tester.runAsync(() => seed(db));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        personalDatabaseProvider.overrideWithValue(personal ?? db),
        clockProvider.overrideWithValue(() => _now),
        deviceRegionProvider.overrideWithValue('KE'),
        ratesConfiguredProvider.overrideWithValue(false),
        ...overrides,
      ],
      child: shotApp(screen),
    ),
  );
  await settleFrames(tester);
}

void main() {
  screenshot('space-payees', (tester) async {
    await _pump(tester, const PayeesScreen(), seed: _spend);
    await snap(tester);
  });
  screenshot('space-categories', (tester) async {
    await _pump(tester, const CategoriesScreen());
    await snap(tester);
  });
  screenshot('space-currency', (tester) async {
    await _pump(tester, const BaseCurrencyScreen());
    await snap(tester);
  });
  screenshot('space-converter', (tester) async {
    await _pump(tester, const ConverterScreen());
    await snap(tester);
  });
  screenshot('space-choose-accounts', (tester) async {
    await _pump(tester, const ChooseAccountsScreen());
    await snap(tester);
  });
  screenshot('space-business-or-personal', (tester) async {
    final personal = openTestDatabase();
    await _pump(
      tester,
      const BusinessOrPersonalScreen(),
      seed: (db) =>
          DriftInstitutionsRepository(db).setSelected('mpesa', selected: true),
      personal: personal,
      overrides: [
        activeSpaceIdProvider.overrideWith(() => ActiveSpaceId('shop1')),
        activeSpaceProvider.overrideWithValue(
          const Space(
            id: 'shop1',
            name: 'Vegetable stall',
            kind: SpaceKind.business,
          ),
        ),
      ],
    );
    await snap(tester);
  });
}
