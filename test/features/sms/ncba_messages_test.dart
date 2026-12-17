import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../helpers/test_app.dart';

// Synthetic messages in the shapes of NCBA's: invented names, masked
// account numbers, references, amounts and times (the pack's own fixtures).

Institution _institution(String id) =>
    institutionCatalogue.singleWhere((i) => i.id == id);

SmsMessage _ncba(String body, DateTime at) =>
    SmsMessage(sender: 'NCBA_BANK', body: body, receivedAt: at);

/// NCBA's debit alert for an M-Pesa transfer from the account.
SmsMessage _debited() => _ncba(
  'Your account 100****001 has been debited with KES 600.00 on 11/11/2026 '
  'at 20:29. Ref: TJA0000001. For queries call 0700000000.',
  DateTime.utc(2026, 11, 11, 17, 29),
);

/// NCBA's message for the same transfer: same reference and amount.
SmsMessage _transfer() => _ncba(
  'Dear JANE DOE, your MPESA transfer of KES. 600.00 to John Example '
  '(254700000001) has been processed successfully. MPESA ref number '
  'TJA0000001. NCBA, Go for it.',
  DateTime.utc(2026, 11, 11, 17, 30),
);

/// NCBA's credit alert.
SmsMessage _credited() => _ncba(
  'Your account 100****001 has been credited with KES 700.00 on 10/11/2026 '
  'at 11:14. Ref: FTA26000CCCCC. For queries call 0700000000.',
  DateTime.utc(2026, 11, 10, 8, 14),
);

void main() {
  late AppDatabase db;
  late SmsIngestor ingestor;

  setUp(() {
    db = openTestDatabase();
    ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: DriftTransactionsRepository(db),
      reviewInbox: DriftReviewInboxRepository(
        db,
        clock: () => DateTime.utc(2026, 11, 12),
      ),
    );
  });

  Future<List<TransactionRecord>> rows() => (db.select(
    db.transactions,
  )..orderBy([(t) => OrderingTerm.asc(t.occurredAt)])).get();

  test('NCBA is offered in My accounts and reads NCBA_BANK', () {
    final ncba = _institution('ncba');
    expect(ncba.type, AccountType.bank);
    expect(ncba.senderIds, contains('NCBA_BANK'));
  });

  test('a credit alert is money in on the NCBA account', () async {
    await ingestor.ingest([_credited()], [_institution('ncba')]);

    final [only] = await rows();
    expect(only.direction, TransactionDirection.inflow);
    expect(only.amountMinor, 70000);
    expect(only.receiptNo, 'FTA26000CCCCC');
  });

  test('the debit alert and the transfer message are one payment', () async {
    await ingestor.ingest([_debited(), _transfer()], [_institution('ncba')]);

    final [only] = await rows();
    expect(only.direction, TransactionDirection.outflow);
    expect(only.amountMinor, 60000);
    expect(only.receiptNo, 'TJA0000001');
  });
}
