// Audit FZ-1, the "Still owed?" question (mockup approved 27 Dec 2026):
// Fuliza owed that no message has backed for three months still counts
// (D-1), so the person is asked whether it is still owed. "Yes, still
// owed" quiets the question for 90 days or until what is owed changes;
// nothing in the books changes.
//
// Synthetic, as fuliza_owed_still_counts_test.dart: M-Pesa from 1 Aug
// 2026, 2,020 Fuliza owed after a 2,000 draw (+20 fee) on 1 Aug; a bank
// spends 1,000 on 2 Nov; no Fuliza message after 1 Aug.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/account_items.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/balances/application/fuliza_still_owed.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late int mpesa;

  ProviderContainer at(DateTime now) {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    c.listen(fulizaStillOwedProvider, (_, _) {});
    return c;
  }

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    Future<int> account(String name, AccountType type, int opening) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: eat(2026, 8, 1, 0),
            openingBalanceMinor: Value(kes(opening)),
          ),
        );
    mpesa = await account('M-Pesa', AccountType.mpesa, 0);
    final bank = await account('Bank', AccountType.bank, 10000);
    Future<void> add(
      int on,
      DateTime at,
      int shillings, {
      TransactionDirection direction = TransactionDirection.outflow,
      TransactionKind kind = TransactionKind.till,
      int fee = 0,
      int? balance,
      int? owed,
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: on,
            occurredAt: at,
            amountMinor: kes(shillings),
            direction: direction,
            kind: Value(kind),
            feeMinor: Value(kes(fee)),
            balanceAfterMinor: Value(balance == null ? null : kes(balance)),
            owedAfterMinor: Value(owed == null ? null : kes(owed)),
            source: TransactionSource.sms,
          ),
        );
    await add(
      mpesa,
      eat(2026, 8, 1, 9),
      2000,
      direction: TransactionDirection.inflow,
      kind: TransactionKind.received,
      balance: 2000,
    );
    await add(mpesa, eat(2026, 8, 1, 10), 3000, balance: 0);
    await add(
      mpesa,
      eat(2026, 8, 1, 10, 1),
      2000,
      direction: TransactionDirection.inflow,
      kind: TransactionKind.fulizaDraw,
      fee: 20,
      owed: 2020,
    );
    await add(bank, eat(2026, 11, 2, 9), 1000, kind: TransactionKind.bank);
  });

  test('asks on 3 Nov: 2,020 owed, last Fuliza message 1 Aug', () async {
    final q = await at(eat(2026, 11, 3, 9))
        .read(fulizaStillOwedProvider.future);
    expect(q, isNotNull);
    expect(q!.accountId, mpesa);
    expect(q.owedMinor, kes(2020));
    expect(q.lastSeen, CalendarDate(2026, 8, 1));
  });

  test('no question while a Fuliza message is in the last three months of '
      'records', () async {
    // Counted back from the newest record: without the 2 Nov spend, the
    // newest is the 1 Aug draw itself.
    await (db.delete(
      db.transactions,
    )..where((t) => t.kind.equalsValue(TransactionKind.bank))).go();
    final q = await at(eat(2026, 11, 3, 9))
        .read(fulizaStillOwedProvider.future);
    expect(q, isNull);
  });
  test('no question while a recent message printed what Fuliza owes', () async {
    // A 1 Oct payment whose message says 2,020 is still owed: evidence
    // under three months old, though not a draw or repayment.
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 10, 1, 9),
            amountMinor: 0,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            owedAfterMinor: Value(kes(2020)),
            source: TransactionSource.sms,
          ),
        );
    final q = await at(eat(2026, 11, 3, 9))
        .read(fulizaStillOwedProvider.future);
    expect(q, isNull);
  });

  test(
    '"Yes, still owed" quiets it for 90 days; nothing else changes',
    () async {
      final c = at(eat(2026, 11, 3, 9));
      c.listen(onHandProvider, (_, _) {});
      final before = (await c.read(onHandProvider.future))!;
      final q = (await c.read(fulizaStillOwedProvider.future))!;
      final rows = await db.select(db.transactions).get();

      await confirmFulizaStillOwed(c, q);

      expect(await c.read(fulizaStillOwedProvider.future), isNull);
      // Still counted, and no transaction added or changed.
      final after = (await c.read(onHandProvider.future))!;
      expect(after.fulizaOwedMinor, kes(2020));
      expect(after.totalMinor, before.totalMinor);
      expect(await db.select(db.transactions).get(), rows);

      // 89 days on, still quiet; 90 days on, asked again.
      expect(
        await at(eat(2027, 1, 31, 9)).read(fulizaStillOwedProvider.future),
        isNull,
      );
      expect(
        await at(eat(2027, 2, 1, 9)).read(fulizaStillOwedProvider.future),
        isNotNull,
      );
    },
  );

  test('"I owe a different amount" keeps an open item; owed still counts '
      'the records; "The records are right" closes it', () async {
    final c = at(eat(2026, 11, 3, 9));
    c
      ..listen(onHandProvider, (_, _) {})
      ..listen(accountItemsProvider, (_, _) {});
    final before = (await c.read(onHandProvider.future))!;
    final q = (await c.read(fulizaStillOwedProvider.future))!;
    final rows = await db.select(db.transactions).get();

    // The person says nothing is owed; the records count 2,020.
    await reportFulizaOwed(c, q, 0);

    expect(await c.read(fulizaStillOwedProvider.future), isNull);
    final item = (await db.select(db.reconciliationItems).get()).single;
    expect(item.subjectKind, 'fuliza');
    expect(item.subjectId, mpesa);
    expect(item.amountMinor, -kes(2020));
    expect(item.statedMinor, 0);
    expect(item.status, 'open');
    expect(item.journalEntryId, isNull);
    final listed = (await c.read(accountItemsProvider.future)).single;
    expect(listed.fuliza, isTrue);
    expect(listed.typedMinor, 0);
    expect(listed.statedMinor, kes(2020));
    // Nothing invented: owed, On hand and the transactions are as before.
    final after = (await c.read(onHandProvider.future))!;
    expect(after.fulizaOwedMinor, kes(2020));
    expect(after.totalMinor, before.totalMinor);
    expect(await db.select(db.transactions).get(), rows);

    await acceptStatementFor(c, listed);

    final closed = (await db.select(db.reconciliationItems).get()).single;
    expect(closed.status, 'resolved');
    expect(closed.resolution, 'correction');
    expect(closed.resolvedBy, 'person');
    expect(closed.statedMinor, 0);
    expect(await c.read(accountItemsProvider.future), isEmpty);
    // Counts as "Yes, still owed" for the records' 2,020.
    expect(await c.read(fulizaStillOwedProvider.future), isNull);
    expect(
      (await c.read(onHandProvider.future))!.totalMinor,
      before.totalMinor,
    );
  });

  test(
    'the same amount as the records is "Yes, still owed": no item',
    () async {
      final c = at(eat(2026, 11, 3, 9));
      final q = (await c.read(fulizaStillOwedProvider.future))!;
      await reportFulizaOwed(c, q, kes(2020));
      expect(await db.select(db.reconciliationItems).get(), isEmpty);
      expect(await c.read(fulizaStillOwedProvider.future), isNull);
    },
  );
}
