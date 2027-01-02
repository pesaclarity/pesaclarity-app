// Activity's week reads the query layer (doc 20 §7): with no account
// picked it is the whole space's, as Home's This week (DB-16). Interest a
// lender added on no account moved no money, so neither counts it as money
// out (D-40). Synthetic names and numbers only.
//
// Thursday 19 November 2026; the week runs from Monday 16 November.
// - 17 Nov: groceries 1,000 at a till from M-Pesa.
// - 17 Nov: KCB sends M-Pesa 5,000 (an own transfer, paired).
// - A bank loan of 100,000 whose lender's statement of 18 November says
//   102,000: 2,000 of interest, on no account.
// Out this week: 1,000, as Home's This week says
// (loan_interest_adjustment_test). Before D-40 it was 1,000 + 2,000 =
// 3,000, the interest added counted as money out.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/categoriser/rule_categoriser.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/activity/presentation/activity_screen.dart';
import 'package:pesaclarity/src/features/categoriser/application/categoriser_providers.dart';
import 'package:pesaclarity/src/features/categoriser/data/model_store.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

DateTime _now() => eat(2026, 11, 19, 9, 30);

Future<void> _seed(AppDatabase db) async {
  Future<int> account(String name, AccountType type, int opening) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 9, 1, 0),
          openingBalanceMinor: Value(opening),
        ),
      );
  final mpesa = await account('M-Pesa', AccountType.mpesa, kes(10000));
  final kcb = await account('KCB', AccountType.bank, kes(50000));
  final food = (await (db.select(
    db.categories,
  )..where((c) => c.key.equals('groceries'))).getSingleOrNull())?.id;
  Future<int> add(
    int account,
    int amount,
    TransactionDirection direction,
    TransactionKind kind, {
    int? filedAs,
    String? name,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: eat(2026, 11, 17, 10),
          amountMinor: amount,
          direction: direction,
          kind: Value(kind),
          categoryOverrideId: Value(filedAs),
          counterpartyName: Value(name),
          source: TransactionSource.sms,
        ),
      );
  await add(
    mpesa,
    kes(1000),
    TransactionDirection.outflow,
    TransactionKind.till,
    filedAs: food,
    name: 'GREEN BASKET',
  );
  final sent = await add(
    kcb,
    kes(5000),
    TransactionDirection.outflow,
    TransactionKind.bank,
  );
  final got = await add(
    mpesa,
    kes(5000),
    TransactionDirection.inflow,
    TransactionKind.received,
  );
  await (db.update(db.transactions)..where((t) => t.id.equals(sent))).write(
    TransactionsCompanion(transferPairId: Value(got)),
  );
  await (db.update(db.transactions)..where((t) => t.id.equals(got))).write(
    TransactionsCompanion(transferPairId: Value(sent)),
  );
  final debts = DriftDebtsRepository(db);
  final loan = await debts.add(
    DebtsCompanion.insert(
      lender: 'Example bank loan',
      type: DebtType.bankLoan,
      startingBalanceMinor: kes(100000),
      currency: const Value('KES'),
    ),
  );
  await debts.addInterestAdjustment(
    loan,
    await debts.loanCheck(
      loan,
      lenderBalanceMinor: kes(102000),
      statementDate: CalendarDate(2026, 11, 18),
    ),
    reason: 'Interest the app had not recorded',
    at: eat(2026, 11, 18),
  );
}

void main() {
  // D-40 rule change: was "Activity's week is the whole space's, interest
  // included" (accrued interest counted as money out).
  testAppWidgets("Activity's week is the whole space's, as Home's", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = openTestDatabase();
    await tester.runAsync(() => _seed(db));
    final overrides = [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(_now),
      activeSpaceProvider.overrideWithValue(Space.personal),
      loadedCategoriserProvider.overrideWithValue(
        const AsyncData(
          LoadedCategoriser(RuleCategoriser(), ModelStatus.notInstalled),
        ),
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(theme: AppTheme.light, home: const ActivityScreen()),
      ),
    );
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
    expect(find.text('Out this week'), findsOneWidget);
    // D-40 rule change: was '3,000' (accrued interest counted as money
    // out).
    expect(find.text('1,000'), findsWidgets);
    expect(find.text('3,000'), findsNothing);
  });
}
