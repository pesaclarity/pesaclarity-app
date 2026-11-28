import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/balances_repair.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_twins_store.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/statement_imports_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/sms/application/transaction_mapping.dart';
import 'package:pesaclarity/src/features/statements/application/statement_importer.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../domain/fixtures.dart';
import '../../helpers/statement_samples.dart';
import '../../helpers/test_app.dart';

// M-Pesa at nothing pays a till KES 1,000, all of it on Fuliza. Fuliza's
// notice carries the payment's own code, as real ones do (synthetic
// messages).
SmsMessage _m(String body, DateTime at) =>
    SmsMessage(sender: 'MPESA', body: body, receivedAt: at);

final _received = _m(
  'TJC0000001 Confirmed.You have received Ksh500.00 from JOHN KAMAU '
  '0700***002 on 26/10/26 at 9:00 AM  New M-PESA balance is Ksh500.00.',
  DateTime.utc(2026, 10, 26, 6, 0, 4),
);
final _small = _m(
  'TJC0000002 Confirmed. Ksh500.00 paid to EXAMPLE GROCERS. on 26/10/26 at '
  '1:40 PM.New M-PESA balance is Ksh0.00. Transaction cost, Ksh0.00. Amount '
  'you can transact within the day is 499,500.00.',
  DateTime.utc(2026, 10, 26, 10, 40, 5),
);
final _payment = _m(
  'TJC0000003 Confirmed. Ksh1,000.00 paid to EXAMPLE GROCERS. on 26/10/26 '
  'at 1:45 PM.New M-PESA balance is Ksh0.00. Transaction cost, Ksh0.00. '
  'Amount you can transact within the day is 498,500.00.',
  DateTime.utc(2026, 10, 26, 10, 45, 5),
);
final _notice = _m(
  'TJC0000003 Confirmed. Fuliza M-PESA amount is Ksh 1,000.00. Access Fee '
  'charged Ksh 10.00. Total Fuliza M-PESA outstanding amount is Ksh 1,010.00 '
  'due on 25/11/26. To check daily charges, Dial *000#OK Select Query '
  'Charges',
  DateTime.utc(2026, 10, 26, 10, 45, 8),
);

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late SmsIngestor ingestor;
  final end = eat(2026, 12, 1, 0);
  final mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');

  setUp(() {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      reviewInbox: DriftReviewInboxRepository(db),
      reads: MessageReadsRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    );
  });

  Future<List<TransactionRecord>> rows() => (db.select(
    db.transactions,
  )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();

  /// Fuliza owed, the fees and the spending for October, as Balances and
  /// Insights show them.
  Future<({int owed, int wallet, int fees, int spending})> figures() async {
    final balances = await JournalRepository(db, clock: () => end).read();
    final opening = (await DriftAccountsRepository(db).openings()).single;
    final totals = LedgerTotals.of(
      await transactions.ledgerEntries(
        from: DateTime.utc(1970),
        to: DateTime.utc(9999),
      ),
      from: eat(2026, 10, 1, 0),
      to: end,
      journal: balances,
    );
    return (
      owed: balances.fulizaOwedAt(opening, at: end),
      wallet: balances.walletAt(opening, at: end),
      fees: totals.feesMinor,
      spending: totals.spendingMinor,
    );
  }

  ParsedTransaction parsed(SmsMessage m) =>
      parseAll([mpesa.pack], [m]).single as ParsedTransaction;

  for (final noticeFirst in [false, true]) {
    test('a payment Fuliza paid for in full and its notice are two, the '
        '${noticeFirst ? 'notice' : 'payment'} read first', () async {
      await ingestor.ingest([_received, _small], [mpesa]);
      for (final m in noticeFirst ? [_notice, _payment] : [_payment, _notice]) {
        await ingestor.ingest([m], [mpesa]);
      }

      expect(
        [for (final r in await rows()) r.kind],
        [
          TransactionKind.received,
          TransactionKind.till,
          if (noticeFirst) TransactionKind.fulizaDraw,
          TransactionKind.till,
          if (!noticeFirst) TransactionKind.fulizaDraw,
        ],
      );
      expect(await figures(), (
        owed: 101000,
        wallet: 0,
        fees: 1000,
        spending: 150000,
      ));

      // Read again, both stay as they are.
      final again = await ingestor.ingest(
        [_received, _small, _payment, _notice],
        [mpesa],
        again: true,
      );
      expect(again.added, 0);
      expect(again.updated, 0);
      expect(await rows(), hasLength(4));
    });
  }

  final statementRows = <StatementRowSample>[
    (
      receipt: 'TJD0000001',
      time: '2026-10-26 09:00:00',
      details: 'OverDraft of Credit Party',
      amount: 100000,
    ),
    (
      receipt: 'TJD0000001',
      time: '2026-10-26 09:00:00',
      details: 'Merchant Payment Fuliza M-Pesa to 5000001 - EXAMPLE GROCERS',
      amount: -100000,
    ),
    (
      receipt: 'TJD0000002',
      time: '2026-10-27 09:00:00',
      details: 'Funds received from - 0700***002 JOHN KAMAU',
      amount: 300000,
    ),
  ];

  Future<StatementImportSummary> importStatement() async {
    final outcome = await StatementImporter(
      extractor: FakePdfTextExtractor({
        'fuliza': mpesaStatementPages(rows: statementRows, opening: 0),
      }),
      read: (pages) async => readStatement(pages),
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      imports: DriftStatementImportsRepository(db),
      institutions: institutionCatalogue,
      now: () => DateTime.utc(2026, 11, 2, 9),
    ).importPdf(fakePdf('fuliza'));
    return (outcome as StatementImported).summary;
  }

  test(
    'a statement keeps the payment and the Fuliza line with its code',
    () async {
      final summary = await importStatement();

      expect(summary.addedCount, 3);
      expect(summary.gapMinor, 0);
      expect(
        [for (final r in await rows()) (r.direction, r.amountMinor)],
        [
          (TransactionDirection.inflow, 100000),
          (TransactionDirection.outflow, 100000),
          (TransactionDirection.inflow, 300000),
        ],
      );
      expect((await figures()).spending, 100000);
    },
  );

  group('the repair on update puts back apart what an earlier version kept '
      'as one', () {
    Future<void> repairedAndReadAgain() async {
      await repairBalances(db);
      expect(await figures(), (
        owed: 101000,
        wallet: 0,
        fees: 1000,
        spending: 150000,
      ));
      // The messages read again later add nothing more.
      final again = await ingestor.ingest(
        [_received, _small, _payment, _notice],
        [mpesa],
        again: true,
      );
      expect(again.added, 0);
      expect(await rows(), hasLength(4));
      expect(await figures(), (
        owed: 101000,
        wallet: 0,
        fees: 1000,
        spending: 150000,
      ));
    }

    test('the notice merged into the payment', () async {
      await ingestor.ingest([_received, _small, _payment], [mpesa]);
      // As the earlier version stored the notice.
      final payment = (await rows()).last;
      await mergeTwin(
        db,
        payment,
        transactionFromParsed(parsed(_notice), accountId: payment.accountId),
      );
      expect((await figures()).owed, isNot(101000));

      await repairedAndReadAgain();
      final [..., till, draw] = await rows();
      expect(till.kind, TransactionKind.till);
      expect(till.feeMinor, 0);
      expect(till.owedAfterMinor, isNull);
      expect(draw.kind, TransactionKind.fulizaDraw);
      expect(draw.feeMinor, 1000);
      expect(draw.messageHash, hashMessageBody(_notice.body));
    });

    test('the payment merged into the notice', () async {
      await ingestor.ingest([_received, _small, _notice], [mpesa]);
      final notice = (await rows()).last;
      await mergeTwin(
        db,
        notice,
        transactionFromParsed(parsed(_payment), accountId: notice.accountId),
      );
      expect((await figures()).spending, 50000);

      await repairedAndReadAgain();
      // Read again, the payment written back is read in full.
      final payment = (await rows()).singleWhere(
        (r) => r.messageHash == hashMessageBody(_payment.body),
      );
      expect(payment.kind, TransactionKind.till);
      expect(payment.counterpartyName, 'EXAMPLE GROCERS');
      expect(payment.balanceAfterMinor, 0);
    });

    test('a statement whose payment line was dropped', () async {
      await importStatement();
      // The earlier version never stored the payment line.
      await (db.delete(db.transactions)..where(
            (t) => t.direction.equalsValue(TransactionDirection.outflow),
          ))
          .go();
      expect((await figures()).spending, 0);

      await repairBalances(db);
      expect((await figures()).spending, 100000);
      expect(await rows(), hasLength(3));
      // Run again, it writes nothing more.
      await repairBalances(db);
      expect(await rows(), hasLength(3));
    });
  });
}
