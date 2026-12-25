// A month closed straight after a write keeps that write in its snapshot
// (DB-13). Made-up records only.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/ledger_controls_actions.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  testAppWidgets('closing November straight after a payment is typed in '
      'keeps it: KES 10,000 less KES 1,500 leaves KES 8,500', (tester) async {
    final db = openTestDatabase();
    late int cash;
    await tester.runAsync(() async {
      cash = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'EXAMPLE Cash',
              type: AccountType.cash,
              openingBalanceMinor: Value(kes(10000)),
              openingDate: eat(2026, 11, 1, 0),
            ),
          );
      // Posted once, as a screen read would have.
      await JournalRepository(db).sync();
      // Then a payment typed in, with nothing reading since.
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: cash,
              occurredAt: eat(2026, 11, 20, 9),
              amountMinor: kes(1500),
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
            ),
          );
    });
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => eat(2026, 12, 2, 9)),
        ],
        child: Consumer(
          builder: (_, ref, _) {
            widgetRef = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    final snapshot = await tester.runAsync(() async {
      await closeMonth(widgetRef, YearMonth(2026, 11));
      return LedgerControlsRepository(db).snapshot('2026-11');
    });
    expect(snapshot!['${BookAccount.money(cash).key}/KES'], kes(8500));
  });
}
