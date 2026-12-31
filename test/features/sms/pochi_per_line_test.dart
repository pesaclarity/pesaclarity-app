import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_family.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/features/accounts/application/pochi_ask.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/sms/data/sms_source.dart';

import '../../helpers/test_app.dart';

// One Pochi la Biashara per M-Pesa line (D-27). Synthetic messages in the
// shape of the pack's fixtures: receipts, amounts, names and numbers are
// invented.

final _mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');

/// Line 1 on SIM `sim:1`, line 2 on `sim:2`, both read here.
class _TwoLines implements MessageLines {
  @override
  Future<List<LineRead>> place(List<LineFacts> facts) async => [
    for (final f in facts)
      ReadOnAccount(lineReference(f.sim == 'sim:2' ? '2' : '1')),
  ];

  @override
  Future<String?> referenceOfSim(String? sim) async => switch (sim) {
    'sim:1' => lineReference('1'),
    'sim:2' => lineReference('2'),
    _ => null,
  };
}

LineSmsMessage _pochi(String receipt, int amount, int balance, String sim) =>
    LineSmsMessage(
      sender: 'MPESA',
      body:
          '$receipt Confirmed.You have received Ksh$amount.00 from JOHN DOE '
          '0711***000 on 15/11/26 at 8:40 AM New Pochi balance is '
          'Ksh$balance.00.',
      receivedAt: DateTime.utc(2026, 11, 15, 5, 40, 5),
      line: sim,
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
        clock: () => DateTime.utc(2026, 11, 21),
      ),
      reads: MessageReadsRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
      lines: _TwoLines(),
    );
  });

  tearDown(() => db.close());

  Future<Map<String, int>> pochiRows() async {
    final out = <String, int>{};
    for (final a in await db.select(db.accounts).get()) {
      if (!isPochiReference(a.reference)) continue;
      out[a.reference!] = (await (db.select(
        db.transactions,
      )..where((t) => t.accountId.equals(a.id))).get()).length;
    }
    return out;
  }

  test('references: line 1 keeps `pochi`, another line is `pochi:N`', () {
    expect(pochiReferenceOn(null), 'pochi');
    expect(pochiReferenceOn('1'), 'pochi');
    expect(pochiReferenceOn('2'), 'pochi:2');
    expect(isPochiReference('pochi:2'), isTrue);
    expect(isPochiReference('line:2'), isFalse);
    expect(pochiLineOf('pochi'), '1');
    expect(pochiLineOf('pochi:3'), '3');
    expect(pochiLineOf('pochi:'), isNull);
  });

  test('a Pochi on each line is its own account, under the wallet', () async {
    final accounts = DriftAccountsRepository(db);
    await accounts.accountForInstitution(
      'mpesa',
      name: pochiName,
      type: AccountType.other,
      openingDate: DateTime.utc(2026, 11),
      currency: 'KES',
      reference: pochiReference,
    );
    await ingestor.ingest(
      [
        _pochi('TJA0000101', 200, 1200, 'sim:1'),
        _pochi('TJA0000102', 300, 300, 'sim:2'),
      ],
      [_mpesa],
    );
    expect(await pochiRows(), {'pochi': 1, 'pochi:2': 1});
    // Read again: nothing moves between them, nothing doubles.
    await ingestor.ingest(
      [
        _pochi('TJA0000101', 200, 1200, 'sim:1'),
        _pochi('TJA0000102', 300, 300, 'sim:2'),
      ],
      [_mpesa],
      again: true,
    );
    expect(await pochiRows(), {'pochi': 1, 'pochi:2': 1});
  });

  test('Add on a second line\'s waiting Pochi makes that line\'s, and no '
      'empty first-line Pochi', () async {
    // M-Pesa is split into two lines here.
    for (final line in ['1', '2']) {
      await DriftAccountsRepository(db).accountForInstitution(
        'mpesa',
        name: 'M-Pesa',
        type: AccountType.mpesa,
        openingDate: DateTime.utc(2026, 11),
        currency: 'KES',
        reference: lineReference(line),
      );
    }
    await ingestor.ingest([_pochi('TJA0000102', 300, 300, 'sim:2')], [_mpesa]);
    expect(await pochiRows(), isEmpty);
    final ask = PochiAsk(db, ingestor: ingestor, mpesa: _mpesa);
    expect((await ask.waiting())!.payments, 1);
    expect(await ask.add(), 1);
    expect(await pochiRows(), {'pochi:2': 1});
  });
}
