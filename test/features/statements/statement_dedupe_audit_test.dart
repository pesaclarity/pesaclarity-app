// Statement lines without a code are never duplicates of each other (A1),
// and a message after its statement line is the same money (A2). Moved
// from test_audit once fixed. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/statement_imports_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/statements/application/statement_importer.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../domain/fixtures.dart';
import '../../helpers/statement_samples.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;

  setUp(() {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
  });

  var files = 0;
  Future<StatementImportOutcome> import(StatementRead read) {
    final file = 'stmt-${files++}';
    return StatementImporter(
      extractor: FakePdfTextExtractor({file: mpesaStatementPages()}),
      read: (_) async => read,
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      imports: DriftStatementImportsRepository(db),
      institutions: institutionCatalogue,
      now: () => DateTime.utc(2026, 12, 1, 9),
    ).importPdf(fakePdf(file));
  }

  /// A KCB statement line printing only its date (midnight EAT).
  ParsedTransaction kcbLine(
    int day,
    int amount, {
    String? ref,
    int? balance,
    bool inflow = false,
    String hash = '',
    TransactionType type = TransactionType.bank,
    String? account,
  }) => ParsedTransaction(
    packId: 'kcb_statement',
    packVersion: '0.1.0',
    ruleId: 'statement_other',
    type: type,
    direction: inflow ? Direction.incoming : Direction.outgoing,
    amountMinor: amount,
    currency: 'KES',
    time: DateTime.utc(2026, 11, day - 1, 21),
    timeFromMessage: true,
    rawHash: 'kcb-line-$day-$amount-${ref ?? ''}-$hash-$balance',
    balanceMinor: balance,
    receipt: ref,
    account: account,
  );

  StatementRead kcb(
    List<ParsedTransaction> lines, {
    required int opening,
    required int closing,
  }) => StatementRead(
    institutionId: 'kcb',
    periodStart: DateTime.utc(2026, 11),
    periodEnd: DateTime.utc(2026, 11, 30),
    transactions: lines,
    openingBalanceMinor: opening,
    closingBalanceMinor: closing,
    unreadCount: 0,
    datesOnly: true,
    utcOffset: const Duration(hours: 3),
  );

  group('A1 statement lines without a reference share a dedupe key', () {
    test('two genuine KES 30 charge lines on one day are both added', () async {
      // Two separate KES 30 charges the bank printed without a reference
      // (e.g. two "Excise Duty"/"Ledger Fee" rows): different running
      // balances, so two rows on the statement.
      final outcome = await import(
        kcb(
          [
            kcbLine(10, kes(30), balance: kes(9970), hash: 'a'),
            kcbLine(10, kes(30), balance: kes(9940), hash: 'b'),
          ],
          opening: kes(10000),
          closing: kes(9940),
        ),
      );
      final summary = (outcome as StatementImported).summary;
      final rows = await db.select(db.transactions).get();
      // ignore: avoid_print
      print(
        'A1 charges: rows=${rows.length} added=${summary.addedCount} '
        'duplicates=${summary.duplicateCount} gap=${summary.gapMinor}',
      );
      // Correct: 2 rows, and the statement reconciles.
      expect(rows, hasLength(2), reason: 'second genuine line was dropped');
      expect(summary.addedCount, 2);
      expect(summary.gapMinor, 0);
    });

    test('two KES 400 reversal lines on one day are both added', () async {
      // Two payments failed and were given back the same day. The reader
      // drops the receipt of a reversal line (it keeps the reversed code
      // as `account`), so both lines key as "|40000|<midnight>".
      final outcome = await import(
        kcb(
          [
            kcbLine(4, kes(400), ref: 'FT26000AAA01', balance: kes(9600)),
            kcbLine(4, kes(400), ref: 'FT26000AAA02', balance: kes(9200)),
            kcbLine(
              4,
              kes(400),
              inflow: true,
              balance: kes(9600),
              type: TransactionType.reversal,
              account: 'FT26000AAA01',
            ),
            kcbLine(
              4,
              kes(400),
              inflow: true,
              balance: kes(10000),
              type: TransactionType.reversal,
              account: 'FT26000AAA02',
            ),
          ],
          opening: kes(10000),
          closing: kes(10000),
        ),
      );
      final summary = (outcome as StatementImported).summary;
      final rows = await db.select(db.transactions).get();
      // ignore: avoid_print
      print(
        'A1 reversals: rows=${rows.length} added=${summary.addedCount} '
        'duplicates=${summary.duplicateCount} gap=${summary.gapMinor}',
      );
      expect(rows, hasLength(4), reason: 'second reversal line was dropped');
      expect(summary.gapMinor, 0);
    });
  });

  group('A2 an SMS that arrives after its statement line', () {
    SmsIngestor ingestor() => SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      reviewInbox: DriftReviewInboxRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    );

    test('is the same payment, not a second one', () async {
      // The KCB statement is imported first (e.g. on a new phone, or for a
      // month whose messages were not scanned yet).
      await import(
        kcb(
          [
            kcbLine(
              2,
              kes(5000),
              ref: 'FT0000000011',
              balance: kes(10000),
              inflow: true,
            ),
            kcbLine(10, kes(1000), ref: 'FT0000000012', balance: kes(9000)),
          ],
          opening: kes(5000),
          closing: kes(9000),
        ),
      );
      expect(await db.select(db.transactions).get(), hasLength(2));

      // Then the messages for the same two payments are read.
      await ingestor().ingest([
        SmsMessage(
          sender: 'KCB',
          body:
              'Dear JANE DOE, your KCB A/C 123***890 has been credited with '
              'KES 5,000.00 from EXAMPLE EMPLOYER on 02/11/2026 at 9:00 AM. '
              'Ref: FT0000000011. Avail Bal KES 10,000.00',
          receivedAt: DateTime.utc(2026, 11, 2, 6, 0, 30),
        ),
        SmsMessage(
          sender: 'KCB',
          body:
              'Dear JANE DOE, your KCB A/C 123***890 has been debited with '
              'KES 1,000.00 to EXAMPLE SHOP on 10/11/2026 at 10:00 AM. Ref: '
              'FT0000000012. Avail Bal KES 9,000.00',
          receivedAt: DateTime.utc(2026, 11, 10, 7, 0, 30),
        ),
      ], institutionCatalogue);

      final rows = await db.select(db.transactions).get();
      var net = 0;
      for (final r in rows) {
        net += r.direction == TransactionDirection.inflow
            ? r.amountMinor
            : -r.amountMinor;
      }
      // ignore: avoid_print
      print(
        'A2: rows=${rows.length} net movement=$net (expected ${kes(4000)})',
      );
      final opening = (await DriftAccountsRepository(db).openings()).single;
      final end = eat(2026, 12, 1, 0);
      final journal = await JournalRepository(db, clock: () => end).read();
      // ignore: avoid_print
      print(
        'A2: Balances shows ${journal.heldAt(opening, at: end)} '
        '(statement closing ${kes(9000)})',
      );
      final byRef = <String?, int>{};
      for (final r in rows) {
        byRef[r.receiptNo] = (byRef[r.receiptNo] ?? 0) + 1;
      }
      expect(byRef, {
        'FT0000000011': 1,
        'FT0000000012': 1,
      }, reason: 'the delayed SMS was stored again beside its statement line');
    });
  });
}
