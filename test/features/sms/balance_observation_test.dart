import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart'
    hide ParserPack;
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart'
    show ParserPack, SmsMessage, hashMessageBody;

import '../../helpers/test_app.dart';

// A synthetic pack and messages (D-21): no institution's real wording is
// assumed. Its observations stand in for balance and Fuliza enquiries until
// real samples give the M-Pesa rules.
const _packYaml = r'''
schema: 1
id: example_wallet
name: Example Wallet
version: 1.0.0
min_engine: 0.7.0
currency: KES
utc_offset: "+03:00"
senders: [EXWALLET]
time_format: "dd/MM/yyyy HH:mm"
rules:
  - id: sent
    type: sent
    direction: out
    pattern: '^(?<receipt>EX\d{4}) sent Ksh(?<amount>[\d,]+\.\d{2}) to (?<counterparty>.+?) on (?<time>\d{2}/\d{2}/\d{4} \d{2}:\d{2})\. Bal Ksh(?<balance>[\d,]+\.\d{2})\.$'
observations:
  - id: balance_enquiry
    pattern: '^Your balance on (?<time>\d{2}/\d{2}/\d{4} \d{2}:\d{2}) was (?<currency>[A-Z]{3}|Ksh)(?<balance>[\d,]+\.\d{2})\.$'
  - id: credit_enquiry
    pattern: '^Credit owed Ksh(?<owed>[\d,]+\.\d{2})\. Limit Ksh(?<limit>[\d,]+\.\d{2})\.$'
''';

final _wallet = [Institution.fromPack(ParserPack.fromYaml(_packYaml))];

SmsMessage _sms(String body, {int minute = 0}) => SmsMessage(
  sender: 'EXWALLET',
  body: body,
  receivedAt: DateTime.utc(2026, 12, 29, 7, minute),
);

final _sent = _sms(
  'EX0001 sent Ksh400.00 to JANE DOE on 29/12/2026 10:00. Bal Ksh1,000.00.',
);
final _enquiry = _sms(
  'Your balance on 29/12/2026 10:30 was Ksh950.00.',
  minute: 30,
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
        clock: () => DateTime.utc(2026, 12, 30),
      ),
    );
  });

  Future<List<BalanceObservationRow>> enquiries() => (db.select(
    db.balanceObservations,
  )..where((o) => o.kind.equals('enquiry'))).get();
  Future<List<ReviewItem>> waiting() => db.select(db.reviewItems).get();
  Future<int> transactions() async =>
      (await db.select(db.transactions).get()).length;

  test('a balance enquiry is a dated balance on its account, with no '
      'transaction', () async {
    await ingestor.ingest([_sent], _wallet);
    await ingestor.ingest([_enquiry], _wallet);

    final account = await (db.select(
      db.accounts,
    )..where((a) => a.institutionId.equals('example_wallet'))).getSingle();
    final [kept] = await enquiries();
    expect(kept.accountId, account.id);
    expect(kept.balanceMinor, 95000);
    expect(kept.currency, 'KES');
    expect(kept.at.toUtc(), DateTime.utc(2026, 12, 29, 7, 30));
    expect(kept.transactionId, isNull);
    expect(kept.messageHash, hashMessageBody(_enquiry.body));
    expect(await transactions(), 1, reason: 'only the payment');
    expect(await waiting(), isEmpty);
  });

  test('the same enquiry read again is kept once', () async {
    await ingestor.ingest([_sent, _enquiry], _wallet);
    await ingestor.ingest([_enquiry], _wallet, again: true);
    expect(await enquiries(), hasLength(1));
    expect(await waiting(), isEmpty);
  });

  test('an enquiry with only what is owed and the limit waits to be checked '
      'and adds nothing', () async {
    await ingestor.ingest([_sent], _wallet);
    await ingestor.ingest([
      _sms('Credit owed Ksh871.12. Limit Ksh5,000.00.', minute: 40),
    ], _wallet);
    expect(await enquiries(), isEmpty);
    expect(await transactions(), 1);
    final [item] = await waiting();
    expect(
      item.reason,
      'example_wallet/credit_enquiry: read, but not kept '
      'on an account',
    );
    expect(item.body, 'Credit owed Ksh871.12. Limit Ksh5,000.00.');
  });

  test('an enquiry before the account exists waits to be checked', () async {
    await ingestor.ingest([_enquiry], _wallet);
    expect(await enquiries(), isEmpty);
    expect(await waiting(), hasLength(1));
  });

  test(
    'a balance in another currency is not taken as the account\'s',
    () async {
      await ingestor.ingest([_sent], _wallet);
      await ingestor.ingest([
        _sms('Your balance on 29/12/2026 10:30 was USD950.00.', minute: 30),
      ], _wallet);
      expect(await enquiries(), isEmpty);
      expect(await waiting(), hasLength(1));
    },
  );
}
