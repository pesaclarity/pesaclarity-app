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
