// A8-A11, A14 (audit 19): reversals pair once, by the code as printed;
// charges that left stay money out. Moved from test_audit. Synthetic
// data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;

  setUp(() {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
  });

  final mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');

  Future<int> mpesaAccount() => DriftAccountsRepository(db)
      .accountForInstitution(
        'mpesa',
        name: mpesa.name,
        type: mpesa.type,
        openingDate: eat(2026, 10, 1),
        currency: 'KES',
      );

  group('reversals', () {
    Future<List<int>> payAndReverse({
      required int account,
      int fee = 0,
      int reversals = 1,
    }) async {
      final ids = <int>[];
      await transactions.addNew([
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: eat(2026, 11, 3, 10),
          amountMinor: kes(1000),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          feeMinor: Value(fee),
          source: TransactionSource.sms,
          receiptNo: const Value('TST0000010'),
          messageHash: const Value('pay-10'),
          dedupeKey: const Value('TST0000010|100000|2026-11-03T07:00Z'),
          counterpartyName: const Value('EXAMPLE SHOP'),
        ),
        for (var i = 0; i < reversals; i++)
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: eat(2026, 11, 3, 11, i),
            amountMinor: kes(1000),
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.reversal),
            source: i == 0
                ? TransactionSource.sms
                : TransactionSource.statement,
            receiptNo: Value(i == 0 ? 'TST0000011' : null),
            linkedReceiptNo: const Value('TST0000010'),
            messageHash: Value('rev-$i'),
            dedupeKey: Value(
              '${i == 0 ? 'TST0000011' : ''}|100000|2026-11-03T08:0${i}Z',
            ),
          ),
      ]);
      for (final r in await db.select(db.transactions).get()) {
        ids.add(r.id);
      }
      return ids;
    }

    test('A8 a second reversal naming the same payment is not hidden as a '
        'correction', () async {
      final account = await mpesaAccount();
      await payAndReverse(account: account, reversals: 2);
      final entries = await transactions.ledgerEntries(
        from: DateTime.utc(2026),
        to: DateTime.utc(2027),
      );
      final corrections = [
        for (final e in entries)
          if (roleOf(e) == LedgerRole.correction) e.id,
      ];
      // ignore: avoid_print
      print('A8: rows=${entries.length} paired as reversal=$corrections');
      // One payment can be taken back once: exactly the payment and one
      // reversal pair; the other KES 1,000 inflow must stay visible.
      expect(corrections, hasLength(2));
    });

    test('A9 a reversed payment\'s unrefunded fee counts the same in Wrapped '
        'money out as in the journal\'s fees', () async {
      final account = await mpesaAccount();
      await payAndReverse(account: account, fee: kes(13));
      final entries = await transactions.ledgerEntries(
        from: DateTime.utc(2026),
        to: DateTime.utc(2027),
      );
      final out = entries.fold(0, (s, e) => s + ledgerOutOf(e));
      final fees = entries.fold(0, (s, e) => s + feeOf(e));
      // ignore: avoid_print
      print('A9: ledger-level out=$out fees=$fees');
      // The KES 13 left the wallet and was not given back.
      expect(out, fees);
    });

    test('A10 a reversal whose payment is not in the ledger does not make '
        'spending negative', () async {
      final account = await mpesaAccount();
      // The payment's message was never read; only the reversal is here.
      await transactions.addNew([
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: eat(2026, 11, 3, 11),
          amountMinor: kes(1000),
          direction: TransactionDirection.inflow,
          kind: const Value(TransactionKind.reversal),
          source: TransactionSource.sms,
          receiptNo: const Value('TST0000011'),
          linkedReceiptNo: const Value('TST0000010'),
          messageHash: const Value('rev-only'),
          dedupeKey: const Value('TST0000011|100000|2026-11-03T08:00Z'),
        ),
      ]);
      final entries = await transactions.ledgerEntries(
        from: DateTime.utc(2026),
        to: DateTime.utc(2027),
      );
      final spending = entries.fold(0, (s, e) => s + spendingOf(e));
      // ignore: avoid_print
      print('A10: spending=$spending role=${roleOf(entries.single)}');
      expect(spending, greaterThanOrEqualTo(0));
    });
  });

  test('A14 a reversal pairs with its payment whatever the case or spacing '
      'of the stored code', () async {
    final account = await mpesaAccount();
    await transactions.addNew([
      // A payment confirmed from the review inbox with the code typed in
      // lower case and a trailing space.
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: eat(2026, 11, 3, 10),
        amountMinor: kes(1000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        source: TransactionSource.sms,
        receiptNo: const Value('tst0000010 '),
        messageHash: const Value('pay-typed'),
        dedupeKey: const Value('TST0000010 |100000|2026-11-03T07:00Z'),
      ),
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: eat(2026, 11, 3, 11),
        amountMinor: kes(1000),
        direction: TransactionDirection.inflow,
        kind: const Value(TransactionKind.reversal),
        source: TransactionSource.sms,
        receiptNo: const Value('TST0000011'),
        linkedReceiptNo: const Value('TST0000010'),
        messageHash: const Value('rev-typed'),
        dedupeKey: const Value('TST0000011|100000|2026-11-03T08:00Z'),
      ),
    ]);
    final entries = await transactions.ledgerEntries(
      from: DateTime.utc(2026),
      to: DateTime.utc(2027),
    );
    expect([for (final e in entries) e.reversedPair], [true, true]);
  });

  test('A11 an own transfer\'s fee is money out at the ledger level', () {
    final transfer = entry(
      at: eat(2026, 11, 3, 10),
      amount: kes(5000),
      kind: TransactionKind.paybill,
      fee: kes(33),
      transferPairId: 99,
    );
    // The KES 33 charge left the person's money; only the KES 5,000 moved
    // between their own accounts.
    expect(ledgerOutOf(transfer), kes(33));
  });
}
