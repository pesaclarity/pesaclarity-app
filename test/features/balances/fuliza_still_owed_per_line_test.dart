// Phase 1, FZ-1 per line and FZ-2's question (doc 22, doc 23): every
// M-Pesa line owing Fuliza with no message for three months is asked about
// on its own, and each line keeps its own answer. A balance typed above
// zero since a line's last message asks at once: the wallet holding money
// does not show Fuliza paid. Synthetic data only.
//
// Lines are asked about only once messages are read past three months
// from their last Fuliza message, as before.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/balances/application/fuliza_still_owed.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late int line1;
  late int line2;

  ProviderContainer at(DateTime now) {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    c.listen(fulizaStillOwedAllProvider, (_, _) {});
    return c;
  }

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

  Future<void> drawOn(int line, int month, int day, int owed) async {
    await add(line, eat(2026, month, day, 10), owed - 10, balance: 0);
    await add(
      line,
      eat(2026, month, day, 10, 1),
      owed - 10,
      direction: TransactionDirection.inflow,
      kind: TransactionKind.fulizaDraw,
      fee: 10,
      owed: owed,
    );
  }

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    Future<int> mpesa(String name) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: AccountType.mpesa,
            openingDate: eat(2026, 8, 1, 0),
            openingBalanceMinor: const Value(0),
          ),
        );
    line1 = await mpesa('M-Pesa');
    line2 = await mpesa('M-Pesa 2');
    // Messages are read up to date: a bank spend on 18 Nov.
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Bank',
            type: AccountType.bank,
            openingDate: eat(2026, 8, 1, 0),
            openingBalanceMinor: Value(kes(10000)),
          ),
        );
    await add(bank, eat(2026, 11, 18, 9), 1000, kind: TransactionKind.bank);
  });

  test('two quiet lines are both asked about, each named', () async {
    await drawOn(line1, 8, 1, 1010);
    await drawOn(line2, 8, 2, 505);
    final asked = await at(eat(2026, 11, 20, 9))
        .read(fulizaStillOwedAllProvider.future);
    expect(
      [for (final q in asked) (q.accountId, q.owedMinor)],
      [(line1, kes(1010)), (line2, kes(505))],
    );
    expect([for (final q in asked) q.accountName], ['M-Pesa', 'M-Pesa 2']);
  });

  test('"Yes, still owed" on one line leaves the other asked', () async {
    await drawOn(line1, 8, 1, 1010);
    await drawOn(line2, 8, 2, 505);
    var c = at(eat(2026, 11, 20, 9));
    final first = (await c.read(fulizaStillOwedAllProvider.future)).first;
    await confirmFulizaStillOwed(c, first);
    c = at(eat(2026, 11, 20, 9));
    final asked = await c.read(fulizaStillOwedAllProvider.future);
    expect([for (final q in asked) q.accountId], [line2]);
    expect(asked.single.accountName, isNull, reason: 'one line: not named');
  });

  test(
    'a line with a recent message is not asked about; a quiet one is',
    () async {
      await drawOn(line1, 11, 15, 1010);
      await drawOn(line2, 8, 2, 505);
      final asked = await at(eat(2026, 11, 20, 9))
          .read(fulizaStillOwedAllProvider.future);
      expect([for (final q in asked) q.accountId], [line2]);
    },
  );

  test('FZ-2: a balance typed above zero since the last message asks at '
      'once', () async {
    await drawOn(line1, 11, 15, 1010);
    await add(
      line1,
      eat(2026, 11, 18, 9),
      0,
      kind: TransactionKind.correction,
      balance: 500,
    );
    final asked = await at(eat(2026, 11, 20, 9))
        .read(fulizaStillOwedAllProvider.future);
    expect(asked.single.accountId, line1);
    expect(asked.single.owedMinor, kes(1010));
    expect(asked.single.afterTypedBalance, isTrue);
  });

  // Phase 3, R-2 (doc 26): a message naming Fuliza that no reader read,
  // since the line's last Fuliza message, may have repaid it, so the line
  // is asked about at once, not after three months. A set-aside or
  // checked message, or one on the other line, asks nothing.
  group('an unread Fuliza message', () {
    Future<int> unread(DateTime at, {int? on, String body = _repaid}) => db
        .into(db.reviewItems)
        .insert(
          ReviewItemsCompanion.insert(
            institutionId: 'mpesa',
            sender: 'MPESA',
            receivedAt: at,
            messageHash: 'h${at.microsecondsSinceEpoch}',
            body: Value(body),
            reason: 'no rule matched',
            accountId: Value(on),
          ),
        );

    test('asks about its line at once', () async {
      await drawOn(line1, 11, 10, 1010);
      await drawOn(line2, 11, 10, 505);
      await unread(eat(2026, 11, 12, 8), on: line1);
      final asked = await at(eat(2026, 11, 20, 9))
          .read(fulizaStillOwedAllProvider.future);
      expect(
        [for (final q in asked) (q.accountId, q.afterUnread)],
        [(line1, true)],
      );
    });

    test('on no known line, it asks about each line owing', () async {
      await drawOn(line1, 11, 10, 1010);
      await unread(eat(2026, 11, 12, 8));
      final asked = await at(eat(2026, 11, 20, 9))
          .read(fulizaStillOwedAllProvider.future);
      expect([for (final q in asked) q.accountId], [line1]);
    });

    test('older than the last Fuliza message, checked, or not about '
        'Fuliza, it asks nothing', () async {
      await unread(eat(2026, 11, 9, 8), on: line1);
      final checked = await unread(eat(2026, 11, 12, 8), on: line1);
      await (db.update(db.reviewItems)..where((r) => r.id.equals(checked)))
          .write(ReviewItemsCompanion(resolvedAt: Value(eat(2026, 11, 13))));
      await unread(eat(2026, 11, 14, 8), on: line1, body: 'Your bundle');
      await drawOn(line1, 11, 10, 1010);
      final asked = await at(eat(2026, 11, 20, 9))
          .read(fulizaStillOwedAllProvider.future);
      expect(asked, isEmpty);
    });
  });
}

const _repaid =
    'TJA0000999\n Confirmed. Ksh 1010.00 from your M-PESA has been used to '
    'fully pay your outstanding Fuliza M-PESA. Your M-PESA balance is 0.00.';
