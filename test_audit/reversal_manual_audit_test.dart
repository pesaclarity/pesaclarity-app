// Audit area A: manual entries versus messages and statements, and
// reversals. Synthetic data only. Each test asserts the CORRECT behaviour;
// a failure proves a defect.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/statement_imports_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/statements/application/statement_importer.dart';
import 'package:ujumbe/ujumbe.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/statement_samples.dart';
import '../test/helpers/test_app.dart';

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

  SmsIngestor ingestor() => SmsIngestor(
    accounts: DriftAccountsRepository(db),
    transactions: transactions,
    reviewInbox: DriftReviewInboxRepository(db),
    parse: (packs, messages) async => parseAll(packs, messages),
  );

  Future<int> manual(int account, DateTime at, int amount, String name) =>
      transactions.add(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: at,
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          source: TransactionSource.manual,
          counterpartyName: Value(name),
        ),
      );

  group('A7 a payment typed in by hand, then its own evidence arrives', () {
    test('its M-Pesa message is the same payment', () async {
      final account = await mpesaAccount();
      // Typed in on the day it happened, a few minutes after paying.
      await manual(account, eat(2026, 11, 3, 10, 2), kes(1000), 'EXAMPLE SHOP');
      await ingestor().ingest(
        [
          SmsMessage(
            sender: 'MPESA',
            body:
                'TST0000001 Confirmed. Ksh1,000.00 paid to EXAMPLE SHOP. on '
                '3/11/26 at 10:00 AM.New M-PESA balance is Ksh9,000.00. '
                'Transaction cost, Ksh0.00. Amount you can transact within the '
                'day is 499,000.00.',
            receivedAt: eat(2026, 11, 3, 10),
          ),
        ],
        [mpesa],
      );
      final rows = await db.select(db.transactions).get();
      // ignore: avoid_print
      print('A7 sms: ${[for (final r in rows) (r.source, r.amountMinor)]}');
      expect(rows, hasLength(1), reason: 'counted twice, nothing flags it');
    });

    test('its statement line is the same payment', () async {
      final account = await mpesaAccount();
      // Added the next day for "yesterday": the app places it at noon.
      await manual(account, eat(2026, 11, 3), kes(1000), 'EXAMPLE SHOP');
      final line = ParsedTransaction(
        packId: 'mpesa',
        packVersion: '0.1.0',
        ruleId: 'statement_paybill',
        type: TransactionType.paybill,
        direction: Direction.outgoing,
        amountMinor: kes(1000),
        currency: 'KES',
        time: eat(2026, 11, 3, 10),
        timeFromMessage: true,
        rawHash: 'mpesa-line-1',
        balanceMinor: kes(9000),
        receipt: 'TST0000001',
        counterparty: 'EXAMPLE SHOP',
      );
      await StatementImporter(
        extractor: FakePdfTextExtractor({'m': mpesaStatementPages()}),
        read: (_) async => StatementRead(
          institutionId: 'mpesa',
          periodStart: DateTime.utc(2026, 11),
          periodEnd: DateTime.utc(2026, 11, 30),
          transactions: [line],
          openingBalanceMinor: kes(10000),
          closingBalanceMinor: kes(9000),
          unreadCount: 0,
          utcOffset: const Duration(hours: 3),
        ),
        accounts: DriftAccountsRepository(db),
        transactions: transactions,
        imports: DriftStatementImportsRepository(db),
        institutions: institutionCatalogue,
        now: () => DateTime.utc(2026, 12, 1, 9),
      ).importPdf(fakePdf('m'));
      final rows = await db.select(db.transactions).get();
      // ignore: avoid_print
      print(
        'A7 statement: ${[for (final r in rows) (r.source, r.amountMinor)]}',
      );
      expect(rows, hasLength(1));
    });
  });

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
