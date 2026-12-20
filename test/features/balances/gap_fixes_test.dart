import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';
import 'balances_harness.dart';
import 'gap_resolution_test.dart' show openGap;

typedef Ids = ({int mpesa, int other});

/// M-Pesa said 3,000 on Sunday 8 November at 13:07; 150 came in at 17:22
/// and M-Pesa then said 1,150, so 2,000 out is not explained. With
/// [bankSide], KCB shows the 2,000 coming in at 15:00 with M-Pesa's side
/// missing; otherwise the space has a Cash account holding 100.
Future<Ids> seed(AppDatabase db, {required bool bankSide}) async {
  Future<int> account(String name, AccountType type, {int opening = 0}) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 11, 1, 0),
          openingBalanceMinor: Value(opening),
        ),
      );
  final mpesa = await account('M-Pesa', AccountType.mpesa);
  final other = bankSide
      ? await account('KCB', AccountType.bank)
      : await account('Cash', AccountType.cash, opening: kes(100));
  var n = 0;
  TransactionsCompanion tx(
    int accountId,
    DateTime at,
    int amount, {
    bool into = false,
    TransactionKind kind = TransactionKind.till,
    int? balance,
  }) => TransactionsCompanion.insert(
    accountId: accountId,
    occurredAt: at,
    amountMinor: amount,
    direction: into
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: Value(kind),
    counterpartyName: const Value('EXAMPLE'),
    source: TransactionSource.sms,
    dedupeKey: Value('fix-${n++}'),
    receiptNo: Value('TST00004$n'),
    balanceAfterMinor: Value(balance),
  );
  await DriftTransactionsRepository(db).addNew([
    tx(mpesa, eat(2026, 11, 8, 13, 7), kes(60), balance: kes(3000)),
    tx(
      mpesa,
      eat(2026, 11, 8, 17, 22),
      kes(150),
      into: true,
      kind: TransactionKind.received,
      balance: kes(1150),
    ),
    if (bankSide)
      tx(
        other,
        eat(2026, 11, 8, 15),
        kes(2000),
        into: true,
        kind: TransactionKind.bank,
      ),
  ]);
  return (mpesa: mpesa, other: other);
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  Future<List<TransactionRecord>> rows(WidgetTester tester) async =>
      (await tester.runAsync(() => db.select(db.transactions).get()))!;

  Future<int> gaps(WidgetTester tester, ProviderContainer c, int id) async =>
      (await tester.runAsync(() => c.read(balancesOverviewProvider.future)))!
          .byId(id)!
          .check
          .gaps
          .length;

  testAppWidgets('went to your other account: one tap adds this side, '
      'paired, and Undo takes it back', (tester) async {
    final ids = (await tester.runAsync(() => seed(db, bankSide: true)))!;
    final c = await pumpBalances(tester, db, AppRoutes.balanceCheck);
    expect(find.text('1 thing to fix'), findsOneWidget);
    await openGap(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('gap-lead-action')),
        matching: find.text('Went to your other account'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('gap-lead-action')));
    await settle(tester);
    final added = (await rows(tester))
        .singleWhere((r) => r.source == TransactionSource.manual);
    final bank = (await rows(tester))
        .singleWhere((r) => r.accountId == ids.other);
    expect(added.accountId, ids.mpesa);
    expect(added.amountMinor, kes(2000));
    expect(added.direction, TransactionDirection.outflow);
    expect(added.transferPairId, bank.id);
    expect(bank.transferPairId, added.id);
    // M-Pesa's balances now add up; nothing was corrected.
    expect(await gaps(tester, c, ids.mpesa), 0);
    expect(
      (await rows(tester)).where((r) => r.kind == TransactionKind.correction),
      isEmpty,
    );

    await tester.tap(find.text('Undo'));
    await settle(tester);
    final after = await rows(tester);
    expect(after.where((r) => r.source == TransactionSource.manual), isEmpty);
    expect(after.singleWhere((r) => r.id == bank.id).transferPairId, isNull);
    expect(await gaps(tester, c, ids.mpesa), 1);
  });

  testAppWidgets('cash withdrawal: one tap moves it into Cash, never '
      'spending, and Undo takes both sides back', (tester) async {
    final ids = (await tester.runAsync(() => seed(db, bankSide: false)))!;
    final c = await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('gap-lead-action')),
        matching: find.text('Cash withdrawal'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('not spending'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gap-lead-action')));
    await settle(tester);
    final added = (await rows(tester))
        .where((r) => r.source == TransactionSource.manual)
        .toList();
    expect(added, hasLength(2));
    final out = added.singleWhere((r) => r.accountId == ids.mpesa);
    final into = added.singleWhere((r) => r.accountId == ids.other);
    expect(out.direction, TransactionDirection.outflow);
    expect(into.direction, TransactionDirection.inflow);
    expect(out.transferPairId, into.id);
    expect(await gaps(tester, c, ids.mpesa), 0);
    final overview = (await tester.runAsync(
      () => c.read(balancesOverviewProvider.future),
    ))!;
    expect(overview.byId(ids.other)!.heldMinor, kes(2100));

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(
      (await rows(tester)).where((r) => r.source == TransactionSource.manual),
      isEmpty,
    );
    expect(await gaps(tester, c, ids.mpesa), 1);
  });

  testAppWidgets("Add what's missing offers a cash withdrawal, into Cash", (
    tester,
  ) async {
    final ids = (await tester.runAsync(() => seed(db, bankSide: false)))!;
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);
    await tester.ensureVisible(find.byKey(const Key('gap-add-missing')));
    await tester.tap(find.byKey(const Key('gap-add-missing')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('add-missing-kind')));
    await settle(tester);
    await tester.tap(
      find.byKey(const Key('add-missing-kind-cashWithdrawal')).last,
    );
    await settle(tester);
    // Nobody was paid: no "Paid to".
    expect(find.byKey(const Key('add-missing-who')), findsNothing);
    await tester.tap(find.byKey(const Key('add-missing-save')));
    await settle(tester);
    final added = (await rows(tester))
        .where((r) => r.source == TransactionSource.manual)
        .toList();
    expect(added.map((r) => r.accountId).toSet(), {ids.mpesa, ids.other});
    expect(added.every((r) => r.transferPairId != null), isTrue);
  });
}
