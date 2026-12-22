// A7 (audit 19): a payment typed in by hand, then its own message or
// statement line, is one transaction. Moved from test_audit. Synthetic
// data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/statement_imports_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/statements/application/statement_importer.dart';
import 'package:ujumbe/ujumbe.dart';

import '../domain/fixtures.dart';
import '../helpers/statement_samples.dart';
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

  group('A7 limits', () {
    SmsMessage paid(String code, DateTime at) => SmsMessage(
      sender: 'MPESA',
      body:
          '$code Confirmed. Ksh1,000.00 paid to EXAMPLE SHOP. on '
          '${at.day}/11/26 at 10:00 AM.New M-PESA balance is Ksh9,000.00. '
          'Transaction cost, Ksh0.00. Amount you can transact within the '
          'day is 499,000.00.',
      receivedAt: at,
    );

    test('what the person typed stays on the one transaction', () async {
      final account = await mpesaAccount();
      final id = await manual(
        account,
        eat(2026, 11, 3, 10, 2),
        kes(1000),
        'My shop',
      );
      await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
        const TransactionsCompanion(item: Value('Bread and milk')),
      );
      await ingestor().ingest(
        [paid('TST0000001', eat(2026, 11, 3, 10))],
        [mpesa],
      );
      final row = (await db.select(db.transactions).get()).single;
      expect(row.id, id);
      expect(row.item, 'Bread and milk');
      expect(row.counterpartyName, 'My shop');
      expect(row.receiptNo, 'TST0000001');
      expect(row.source, TransactionSource.sms);
    });

    test(
      'two like payments typed in that day are left to the person',
      () async {
        final account = await mpesaAccount();
        await manual(account, eat(2026, 11, 3, 9), kes(1000), 'EXAMPLE SHOP');
        await manual(account, eat(2026, 11, 3, 11), kes(1000), 'EXAMPLE SHOP');
        await ingestor().ingest(
          [paid('TST0000001', eat(2026, 11, 3, 10))],
          [mpesa],
        );
        expect(await db.select(db.transactions).get(), hasLength(3));
      },
    );

    test('a payment typed in for another day is another payment', () async {
      final account = await mpesaAccount();
      await manual(account, eat(2026, 11, 2, 9), kes(1000), 'EXAMPLE SHOP');
      await ingestor().ingest(
        [paid('TST0000001', eat(2026, 11, 3, 10))],
        [mpesa],
      );
      expect(await db.select(db.transactions).get(), hasLength(2));
    });
  });
}
