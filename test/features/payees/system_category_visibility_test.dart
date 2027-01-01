// Unused system categories are hidden; hiding never changes a total, and
// the first matching record shows the category again (owner, 2026-12-16).
// Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/features/payees/application/system_category_providers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<int> idOf(String key) async => (await (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingle()).id;

  Future<Set<int>> hidden() async {
    final sub = container.listen(hiddenSystemCategoryIdsProvider, (_, _) {});
    // Let the streams behind it deliver.
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final value = container.read(hiddenSystemCategoryIdsProvider);
    sub.close();
    return value;
  }

  Future<int> spending() async {
    final entries = await DriftTransactionsRepository(db)
        .categoryEntries(from: DateTime.utc(2026, 12), to: DateTime.utc(2027));
    // Counted as money out: loan interest as a financial cost, never as
    // spending (HX-35; was: spendingOf alone).
    return entries.fold<int>(
      0,
      (sum, e) => sum + spendingOf(e) + loanInterestOf(e),
    );
  }

  test('hidden until used, recorded and counted all the same', () async {
    final interest = await idOf('loan_interest');
    final tax = await idOf('tax');
    final fees = await idOf('fees_charges');
    final before = await hidden();
    expect(before, containsAll([interest, tax]));
    expect(before, isNot(contains(fees)));

    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 12, 10),
            amountMinor: 45000,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(interest),
          ),
        );
    // Recorded and counted while the category was hidden.
    expect(await spending(), 45000);
    // The first record shows it again; Tax stays hidden.
    final after = await hidden();
    expect(after, isNot(contains(interest)));
    expect(after, contains(tax));
  });
}
