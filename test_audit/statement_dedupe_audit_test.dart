// Audit area A: statement import identity and deduplication.
// Synthetic data only. Each test asserts the CORRECT behaviour; a failure
// proves a defect.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/statement_imports_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/statements/statement_dedupe.dart';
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

  group('statement matching (pure)', () {
    DedupeFields f(
      DateTime at,
      int amount, {
      String? receipt,
      String? party,
      bool dayOnly = false,
    }) => DedupeFields(
      amountMinor: amount,
      direction: TransactionDirection.outflow,
      occurredAt: at,
      receipt: receipt,
      counterparty: party,
      dayOnly: dayOnly,
    );

    test('one SMS and two equal date-only lines: exactly one line is new', () {
      final day = DateTime.utc(2026, 11, 9, 21);
      final result = matchStatementLines(
        [f(day, kes(1000), dayOnly: true), f(day, kes(1000), dayOnly: true)],
        [LedgerCandidate(1, f(eat(2026, 11, 10, 10), kes(1000)))],
        dayOffset: const Duration(hours: 3),
      );
      expect(result.where((m) => m == null), hasLength(1));
    });

    test('A3 greedy matching: two lines and two messages within the window '
        'all match', () {
      // Two KES 500 payments to EXAMPLE SHOP minutes apart; neither the
      // statement nor the messages print a shared reference. A one-to-one
      // pairing exists (L1-C2 9 min, L2-C1 3 min) but the first line takes
      // the closer message and the second is left with none.
      final t = DateTime.utc(2026, 11, 10, 7);
      final result = matchStatementLines(
        [
          f(t, kes(500), party: 'EXAMPLE SHOP'),
          f(t.add(const Duration(minutes: 9)), kes(500), party: 'EXAMPLE SHOP'),
        ],
        [
          LedgerCandidate(
            1,
            f(
              t.add(const Duration(minutes: 6)),
              kes(500),
              party: 'EXAMPLE SHOP',
            ),
          ),
          LedgerCandidate(
            2,
            f(
              t.subtract(const Duration(minutes: 9)),
              kes(500),
              party: 'EXAMPLE SHOP',
            ),
          ),
        ],
      );
      expect(
        result.whereType<int>().toSet(),
        {1, 2},
        reason:
            'a matchable message was left unmatched; its line is added '
            'again as a duplicate',
      );
    });
  });

  test('lead: one plain SMS and two equal date-only lines with references '
      'end as two payments that reconcile (regression)', () async {
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'KCB',
            type: AccountType.bank,
            openingDate: eat(2026, 10, 1),
            institutionId: const Value('kcb'),
          ),
        );
    await transactions.addNew([
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: eat(2026, 11, 10, 10),
        amountMinor: kes(1000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.bank),
        source: TransactionSource.sms,
        messageHash: const Value('plain-alert-1'),
        dedupeKey: const Value('|100000|2026-11-10T07:00Z'),
      ),
    ]);
    final outcome = await import(
      kcb(
        [
          kcbLine(10, kes(1000), ref: 'FT0000000031', balance: kes(9000)),
          kcbLine(10, kes(1000), ref: 'FT0000000032', balance: kes(8000)),
        ],
        opening: kes(10000),
        closing: kes(8000),
      ),
    );
    expect(await db.select(db.transactions).get(), hasLength(2));
    expect((outcome as StatementImported).summary.gapMinor, 0);
  });

  test('overlapping imports of the same KCB month add nothing twice', () async {
    final lines = [
      kcbLine(10, kes(1000), ref: 'FT0000000021', balance: kes(9000)),
      kcbLine(12, kes(2000), ref: 'FT0000000022', balance: kes(7000)),
    ];
    await import(kcb(lines, opening: kes(10000), closing: kes(7000)));
    // A second file covering the same month and one more line (different
    // bytes, so not recognised as the same file).
    final again = await import(
      kcb(
        [
          ...lines,
          kcbLine(20, kes(500), ref: 'FT0000000023', balance: kes(6500)),
        ],
        opening: kes(10000),
        closing: kes(6500),
      ),
    );
    final rows = await db.select(db.transactions).get();
    expect(rows, hasLength(3));
    expect((again as StatementImported).summary.gapMinor, 0);
  });
}
