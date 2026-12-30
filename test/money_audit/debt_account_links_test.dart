// Phase 1, NW-2 and NW-3 (doc 22; owner, 29 Dec 2026): a Fuliza or
// overdraft debt counts once, through the account it is on. It is linked
// by itself when exactly one account can be it, and asked about when more
// than one can; never matched by amount. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debt_accounts.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(goalsOverviewProvider, (_, _) {})
      ..listen(debtsOverviewProvider, (_, _) {});
    return c;
  }

  Future<int> account(String name, AccountType type, {int opening = 0}) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: DateTime.utc(2026, 12),
          openingBalanceMinor: Value(kes(opening)),
        ),
      );

  /// A 1,000 payment Fuliza funded on [mpesa]: 1,010 owed.
  Future<void> fuliza(int mpesa, int day) async {
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 12, day, 9),
            amountMinor: kes(1000),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            balanceAfterMinor: const Value(0),
            source: TransactionSource.sms,
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 12, day, 9, 1),
            amountMinor: kes(1000),
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.fulizaDraw),
            feeMinor: Value(kes(10)),
            owedAfterMinor: Value(kes(1010)),
            source: TransactionSource.sms,
          ),
        );
  }

  Future<int> debt(String lender, DebtType type, int shillings) => db
      .into(db.debts)
      .insert(
        DebtsCompanion.insert(
          lender: lender,
          type: type,
          startingBalanceMinor: kes(shillings),
        ),
      );

  Future<int?> linkedTo(int id) async => (await (db.select(
    db.debts,
  )..where((d) => d.id.equals(id))).getSingle()).accountId;

  test(
    'NW-3: an overdraft on the one overdrawn bank account counts once',
    () async {
      final bank = await account(
        'Example Bank',
        AccountType.bank,
        opening: -20000,
      );
      final od = await debt(
        'Example Bank overdraft',
        DebtType.overdraft,
        20000,
      );
      final c = container();
      await linkDebtAccounts(c.read);
      expect(await linkedTo(od), bank);

      final goals = await c.read(goalsOverviewProvider.future);
      final owed = (await c.read(debtsOverviewProvider.future)).owed;
      expect(goals.netWorth.valueMinor, -kes(20000), reason: 'was -40,000');
      expect(owed.totalMinor, kes(20000));
      expect(owed.lines.single.name, 'Example Bank overdraft');
    },
  );

  test('NW-2: Fuliza in Debts with one M-Pesa line owing is that line\'s, '
      'counted once', () async {
    final mpesa = await account('M-Pesa', AccountType.mpesa);
    await fuliza(mpesa, 10);
    final typed = await debt('Fuliza', DebtType.fuliza, 1010);
    final c = container();
    await linkDebtAccounts(c.read);
    expect(await linkedTo(typed), mpesa);
    final owed = (await c.read(debtsOverviewProvider.future)).owed;
    expect(owed.totalMinor, kes(1010));
  });

  test('NW-2: with two lines owing Fuliza it is asked which, and counts '
      'beside them until answered', () async {
    final line1 = await account('M-Pesa', AccountType.mpesa);
    final line2 = await account('M-Pesa 2', AccountType.mpesa);
    await fuliza(line1, 10);
    await fuliza(line2, 11);
    final typed = await debt('Fuliza', DebtType.fuliza, 1010);
    var c = container();
    await linkDebtAccounts(c.read);
    expect(await linkedTo(typed), isNull);

    var overview = await c.read(debtsOverviewProvider.future);
    expect(overview.accountQuestions.single.debt.id, typed);
    expect(
      [for (final a in overview.accountQuestions.single.accounts) a.id],
      [line1, line2],
    );
    expect(overview.owed.totalMinor, kes(3030));

    await debtIsOnAccount(c, typed, line2);
    c = container();
    overview = await c.read(debtsOverviewProvider.future);
    expect(overview.accountQuestions, isEmpty);
    expect(overview.owed.totalMinor, kes(2020));
  });

  test('"Another account": a debt of its own, not asked again', () async {
    final line1 = await account('M-Pesa', AccountType.mpesa);
    final line2 = await account('M-Pesa 2', AccountType.mpesa);
    await fuliza(line1, 10);
    await fuliza(line2, 11);
    final typed = await debt('Fuliza', DebtType.fuliza, 500);
    var c = container();
    await debtOnNoListedAccount(c, typed);
    c = container();
    await linkDebtAccounts(c.read);
    expect(await linkedTo(typed), isNull);
    final overview = await c.read(debtsOverviewProvider.future);
    expect(overview.accountQuestions, isEmpty);
    expect(overview.owed.totalMinor, kes(2520));
  });

  test('no account can be it: it counts as a debt of its own', () async {
    await account('Example Bank', AccountType.bank, opening: 5000);
    final od = await debt('Overdraft', DebtType.overdraft, 20000);
    final c = container();
    await linkDebtAccounts(c.read);
    expect(await linkedTo(od), isNull);
    final goals = await c.read(goalsOverviewProvider.future);
    expect(goals.netWorth.valueMinor, kes(5000) - kes(20000));
    expect(goals.owed.totalMinor, kes(20000));
  });
}
