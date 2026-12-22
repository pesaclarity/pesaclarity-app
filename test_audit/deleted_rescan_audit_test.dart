// Audit area A: a transaction the person deleted comes back when the same
// messages are read again. Synthetic data only. The test asserts the
// CORRECT behaviour; a failure proves the defect.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../test/helpers/test_app.dart';

void main() {
  test('A13 a deleted message transaction stays deleted after Read messages '
      'again / a rescan from the start', () async {
    final db = openTestDatabase();
    final transactions = DriftTransactionsRepository(db);
    final ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      reviewInbox: DriftReviewInboxRepository(db),
      reads: MessageReadsRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    );
    final mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');
    final message = SmsMessage(
      sender: 'MPESA',
      body:
          'TST0000001 Confirmed. Ksh1,000.00 paid to EXAMPLE SHOP. on '
          '3/11/26 at 10:00 AM.New M-PESA balance is Ksh9,000.00. '
          'Transaction cost, Ksh0.00. Amount you can transact within the '
          'day is 499,000.00.',
      receivedAt: DateTime.utc(2026, 11, 3, 7, 0, 5),
    );
    await ingestor.ingest([message], [mpesa]);
    final row = (await db.select(db.transactions).get()).single;
    await TransactionEdits(db, transactions).delete(row.id, reason: 'test');
    expect(await db.select(db.transactions).get(), isEmpty);

    // A plain scan from the start (scan marks cleared) first, then Read
    // messages again.
    final scan = await ingestor.ingest([message], [mpesa]);
    final again = await ingestor.ingest([message], [mpesa], again: true);
    // ignore: avoid_print
    print('A13: re-added again=${again.added} scan=${scan.added}');
    expect(await db.select(db.transactions).get(), isEmpty);
    await db.close();
  });
}
