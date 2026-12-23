// E5: changing a SACCO's shares moved the account's OPENING balance by the
// whole difference. A contribution that bought those shares was already
// counted as a move into the SACCO, so the SACCO was counted twice. Owner
// decision (20 Dec 2026): the shares typed are what they hold now,
// payments since they were last set included. Moved from test_audit/
// unchanged, with its limits added. Synthetic SACCO, paybill and receipts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/sacco_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/payees/payee_identifier.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  test('updating shares after a contribution bought them does not count '
      'the contribution twice', () async {
    final db = openTestDatabase();
    final transactions = DriftTransactionsRepository(db);
    final saccos = SaccoRepository(db);
    final journal = JournalRepository(db, clock: () => eat(2026, 12, 1));
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 1, 1),
            openingBalanceMinor: Value(kes(50000)),
            institutionId: const Value('mpesa'),
          ),
        );
    final id = await saccos.add(
      name: 'Mwangaza SACCO',
      currency: 'KES',
      paybill: '400 222',
      depositsMinor: kes(50000),
      sharesMinor: kes(10000),
      at: eat(2026, 11, 1, 9),
    );
    // 5,000 paid to the SACCO; the SACCO put it all into shares.
    await transactions.addNew([
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: eat(2026, 11, 10),
        amountMinor: kes(5000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        counterpartyKind: const Value(PayeeIdentifierKind.paybill),
        counterpartyValue: Value(
          PayeeIdentifier.paybill('MWANGAZA SACCO', '400222')!.value,
        ),
        counterpartyName: const Value('MWANGAZA SACCO'),
        receiptNo: const Value('TSA0000001'),
        source: TransactionSource.sms,
        messageHash: const Value('hash-TSA0000001'),
        dedupeKey: Value('TSA0000001|${kes(5000)}'),
      ),
    ]);
    Future<int> held() async {
      await journal.sync();
      return (await journal.balances())[(BookAccount.money(id), 'KES')] ?? 0;
    }

    expect(await held(), kes(65000), reason: 'setup: payment moved in');
    // The statement now shows deposits 50,000 and shares 15,000.
    await saccos.update(id, name: 'Mwangaza SACCO', sharesMinor: kes(15000));
    final after = await held();
    expect(
      after,
      kes(65000),
      reason: 'SACCO now reads ${after / 100}: the 5,000 is counted twice',
    );
  });

  group('E5 limits', () {
    late AppDatabase db;
    late SaccoRepository saccos;
    late JournalRepository journal;
    late int id;

    setUp(() async {
      db = openTestDatabase();
      saccos = SaccoRepository(db);
      journal = JournalRepository(db, clock: () => eat(2026, 12, 1));
      final mpesa = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: eat(2026, 1, 1),
              openingBalanceMinor: Value(kes(50000)),
              institutionId: const Value('mpesa'),
            ),
          );
      id = await saccos.add(
        name: 'Mwangaza SACCO',
        currency: 'KES',
        paybill: '400 222',
        depositsMinor: kes(50000),
        sharesMinor: kes(10000),
        at: eat(2026, 11, 1, 9),
      );
      await DriftTransactionsRepository(db).addNew([
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: eat(2026, 11, 10),
          amountMinor: kes(5000),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          counterpartyKind: const Value(PayeeIdentifierKind.paybill),
          counterpartyValue: Value(
            PayeeIdentifier.paybill('MWANGAZA SACCO', '400222')!.value,
          ),
          counterpartyName: const Value('MWANGAZA SACCO'),
          receiptNo: const Value('TSA0000002'),
          source: TransactionSource.sms,
          messageHash: const Value('hash-TSA0000002'),
          dedupeKey: Value('TSA0000002|${kes(5000)}'),
        ),
      ]);
    });
    tearDown(() => db.close());

    Future<int> held() async {
      await journal.sync();
      return (await journal.balances())[(BookAccount.money(id), 'KES')] ?? 0;
    }

    Future<void> setShares(int minor, DateTime at) =>
        saccos.update(id, name: 'Mwangaza SACCO', sharesMinor: minor, at: at);

    test('a rise beyond the payments adds only the rest', () async {
      await setShares(kes(20000), eat(2026, 12, 1));
      expect(await held(), kes(70000));
    });

    test('a payment explains one rise, not the next', () async {
      await setShares(kes(15000), eat(2026, 12, 1));
      await setShares(kes(20000), eat(2026, 12, 15));
      expect(await held(), kes(70000));
    });

    test('a payment after the shares were set explains nothing', () async {
      await setShares(kes(15000), eat(2026, 11, 5));
      expect(await held(), kes(70000));
    });

    test('a fall moves the balance in full, as before', () async {
      await setShares(kes(8000), eat(2026, 12, 1));
      expect(await held(), kes(63000));
    });

    test('the unexplained part is a correction dated when the shares were '
        'set; the opening never moves (I4)', () async {
      // Opened on 1 Nov with 50,000 deposits and 10,000 shares; 5,000 paid
      // in on 10 Nov. Shares set to 20,000 on 1 Dec: the payment explains
      // 5,000 of the 10,000 rise, so 5,000 is a correction on 1 Dec.
      await setShares(kes(20000), eat(2026, 12, 1));
      final account = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(id))).getSingle();
      expect(account.openingBalanceMinor, kes(60000));
      final corrections =
          await (db.select(db.transactions)..where(
                (t) =>
                    t.accountId.equals(id) &
                    t.kind.equalsValue(TransactionKind.correction),
              ))
              .get();
      expect(corrections, hasLength(1));
      expect(corrections.single.amountMinor, kes(5000));
      expect(corrections.single.direction, TransactionDirection.inflow);
      expect(
        corrections.single.occurredAt.isAtSameMomentAs(eat(2026, 12, 1)),
        isTrue,
      );
      await journal.sync();
      final money = BookAccount.money(id);
      Future<int> at(DateTime t) async =>
          (await journal.balances(at: t))[(money, 'KES')] ?? 0;
      // 60,000 + 5,000 paid in, until the shares were set; then 70,000.
      expect(await at(eat(2026, 11, 30)), kes(65000));
      expect(await held(), kes(70000));
      // Never income: Balance corrections holds it (as its own sign).
      expect(
        (await journal.balances())[(BookAccount.balanceCorrections, 'KES')],
        kes(5000),
      );
    });

    test('changing only the name keeps when shares were set', () async {
      await setShares(kes(10000), eat(2026, 12, 1));
      await setShares(kes(15000), eat(2026, 12, 2));
      expect(await held(), kes(65000));
    });
  });
}
