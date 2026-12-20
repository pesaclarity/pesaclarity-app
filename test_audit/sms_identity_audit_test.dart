// Audit area A: SMS identity and deduplication. Synthetic messages only.
// Each test asserts the CORRECT behaviour; a failure proves a defect.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart'
    hide ParserPack;
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../test/helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late SmsIngestor ingestor;

  setUp(() {
    db = openTestDatabase();
    ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: DriftTransactionsRepository(db),
      reviewInbox: DriftReviewInboxRepository(db),
      reads: MessageReadsRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    );
  });

  Institution bank(String id) =>
      institutionCatalogue.singleWhere((i) => i.id == id);

  Future<List<TransactionRecord>> rows() => (db.select(
    db.transactions,
  )..orderBy([(t) => OrderingTerm.asc(t.occurredAt)])).get();

  group('A4 same amount and minute, no reference: two payments merged', () {
    // Standard Chartered card messages print no code and no time, so the
    // time is when the phone got them. A phone back from no network gets
    // both in the same minute.
    SmsMessage card(String shop, DateTime at) => SmsMessage(
      sender: 'StanChart',
      body:
          'Dear Client, a transaction of KES 850.00 was made on card ending '
          '0003 at $shop on 2026-11-08. For any queries call 0700 000 000',
      receivedAt: at,
    );

    test('card payments at two different shops are both kept', () async {
      final result = await ingestor.ingest(
        [
          card('EXAMPLE CAFE', DateTime.utc(2026, 11, 8, 9, 30, 5)),
          card('EXAMPLE SHOP', DateTime.utc(2026, 11, 8, 9, 30, 40)),
        ],
        [bank('standard_chartered')],
      );
      final stored = await rows();
      // ignore: avoid_print
      print(
        'A4: added=${result.added} rows=${stored.length} '
        'keys=${[for (final r in stored) r.dedupeKey]}',
      );
      expect(stored, hasLength(2));
    });

    test('also when read one at a time (live stream)', () async {
      await ingestor.ingest(
        [card('EXAMPLE CAFE', DateTime.utc(2026, 11, 8, 9, 30, 5))],
        [bank('standard_chartered')],
      );
      await ingestor.ingest(
        [card('EXAMPLE SHOP', DateTime.utc(2026, 11, 8, 9, 30, 40))],
        [bank('standard_chartered')],
      );
      expect(await rows(), hasLength(2));
    });
  });

  test(
    'A5 two genuine identical-text deposits minutes apart are both kept',
    () async {
      // Two separate KES 25,000 deposits (e.g. two instalments from one
      // payer) three minutes apart. The text prints no code, time or balance.
      const body =
          'Dear Client, KES 25000.00 has been deposited to Acc. ending with '
          '0000. For any queries call 0700 000 000';
      final result = await ingestor.ingest(
        [
          SmsMessage(
            sender: 'StanChart',
            body: body,
            receivedAt: DateTime.utc(2026, 11, 27, 6),
          ),
          SmsMessage(
            sender: 'StanChart',
            body: body,
            receivedAt: DateTime.utc(2026, 11, 27, 6, 3),
          ),
        ],
        [bank('standard_chartered')],
      );
      // ignore: avoid_print
      print('A5: added=${result.added}');
      expect(await rows(), hasLength(2));
    },
  );

  group('A6 a plain alert is merged into an unrelated payment', () {
    // Co-op prints a code for a paybill payment but none for a card
    // payment. Two different payments of the same amount, to different
    // parties, five minutes apart.
    final paybill = SmsMessage(
      sender: 'CoopBank',
      body:
          'Dear JANE DOE, you have sent Ksh. 450.0 to EXAMPLE CHURCH for '
          '12345 on 11/2/2026 at 10:00:00. MPESA Ref. TST0000001.',
      receivedAt: DateTime.utc(2026, 11, 2, 7, 0, 10),
    );
    final cardPayment = SmsMessage(
      sender: 'CoopBank',
      body:
          'Dear JANE, Card PAYMENT transaction dated 02-NOV-2026 10:05:10 of '
          'KES 450  EXAMPLE SHOP>NAIROBI KE Was Successful.Enquiries '
          '0000000000.',
      receivedAt: DateTime.utc(2026, 11, 2, 7, 5, 20),
    );

    test('paybill then card payment: both kept', () async {
      await ingestor.ingest([paybill], [bank('co_op_bank')]);
      await ingestor.ingest([cardPayment], [bank('co_op_bank')]);
      final stored = await rows();
      // ignore: avoid_print
      print(
        'A6a: ${[for (final r in stored) (r.amountMinor, r.counterpartyName, r.twinMessageHash != null)]}',
      );
      expect(stored, hasLength(2));
    });

    test('card payment then paybill: both kept', () async {
      await ingestor.ingest([cardPayment], [bank('co_op_bank')]);
      await ingestor.ingest([paybill], [bank('co_op_bank')]);
      final stored = await rows();
      // ignore: avoid_print
      print(
        'A6b: ${[for (final r in stored) (r.amountMinor, r.counterpartyName, r.kind)]}',
      );
      expect(stored, hasLength(2));
    });
  });

  test('rescanning the same messages adds nothing (regression)', () async {
    final messages = [
      SmsMessage(
        sender: 'MPESA',
        body:
            'TST0000001 Confirmed. Ksh1,000.00 paid to EXAMPLE SHOP. on '
            '3/11/26 at 10:00 AM.New M-PESA balance is Ksh9,000.00. '
            'Transaction cost, Ksh0.00. Amount you can transact within the '
            'day is 499,000.00.',
        receivedAt: DateTime.utc(2026, 11, 3, 7, 0, 5),
      ),
    ];
    final first = await ingestor.ingest(messages, [bank('mpesa')]);
    final again = await ingestor.ingest(messages, [bank('mpesa')], again: true);
    final third = await ingestor.ingest(messages, [bank('mpesa')]);
    expect(first.added, 1);
    expect(again.added + third.added, 0);
    expect(await rows(), hasLength(1));
  });
}
