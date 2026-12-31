import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/mpesa_line_accounts.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_links.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/savings/savings_lines.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/sms/data/sms_source.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../helpers/test_app.dart';

// One savings account per M-Pesa line (HX-20, decision D-31): M-Shwari and
// Ziidi are known by product and line, and two lines are never put in one
// account without the person's answer. Synthetic messages in the wording of
// the pack's fixtures (see mpesa_family_messages_test.dart): receipts,
// amounts, times, names and numbers are invented.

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

/// Money sent to Ziidi on day [day] of November 2026.
SmsMessage _ziidiIn(String receipt, int amount, int day, {String? sim}) {
  final body =
      '$receipt Confirmed. Ksh$amount.00 sent to ZIIDI on $day/11/26 at '
      '2:30 PM New M-PESA balance is Ksh50.00. Transaction cost, Ksh0.00.';
  final at = DateTime.utc(2026, 11, day, 11, 30, 5);
  return sim == null
      ? SmsMessage(sender: 'MPESA', body: body, receivedAt: at)
      : LineSmsMessage(sender: 'MPESA', body: body, receivedAt: at, line: sim);
}

/// Money moved to M-Shwari on day [day] of October 2026, printing the
/// M-Shwari balance [balance].
SmsMessage _shwariIn(
  String receipt,
  int amount,
  int balance,
  int day, {
  String? sim,
}) {
  final body =
      '$receipt Confirmed.Ksh$amount.00 transferred to M-Shwari account on '
      '$day/10/26 at 4:00 PM. M-PESA balance is Ksh247.50 .New M-Shwari '
      'saving account balance is Ksh$balance.00. Transaction cost Ksh.0.00';
  final at = DateTime.utc(2026, 10, day, 13, 0, 5);
  return sim == null
      ? SmsMessage(sender: 'MPESA', body: body, receivedAt: at)
      : LineSmsMessage(sender: 'MPESA', body: body, receivedAt: at, line: sim);
}

void main() {
  late AppDatabase db;
  late DriftSavingsRepository savings;
  late SmsIngestor byLine;
  late SmsIngestor unsplit;

  SmsIngestor ingestorOf({MessageLines? lines}) => SmsIngestor(
    accounts: DriftAccountsRepository(db),
    transactions: DriftTransactionsRepository(db),
    reviewInbox: DriftReviewInboxRepository(
      db,
      clock: () => DateTime.utc(2026, 11, 21),
    ),
    reads: MessageReadsRepository(db),
    parse: (packs, messages) async => parseAll(packs, messages),
    lines: lines,
  );

  setUp(() {
    db = openTestDatabase();
    savings = DriftSavingsRepository(db);
    addTearDown(savings.dispose);
    byLine = ingestorOf(lines: _TwoLines());
    unsplit = ingestorOf();
  });

  tearDown(() => db.close());

  Future<List<Account>> accounts() =>
      (db.select(db.accounts)..orderBy([(a) => OrderingTerm.asc(a.id)])).get();

  Future<List<Account>> productAccounts(String product) async => [
    for (final a in await accounts())
      if (a.product == product) a,
  ];

  Future<Account> lineWallet(String line) async =>
      (await mpesaLineAccount(db, line))!;

  /// The receipts of the moves mirrored on [accountId], oldest first.
  Future<List<String>> mirrored(int accountId) async {
    final paid = <String>[];
    for (final e in await savingsEntriesOf(db, accountId)) {
      if (!isSavingsMirror(e)) continue;
      final row = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(e.row.transferPairId!))).getSingle();
      paid.add(row.receiptNo!);
    }
    return paid;
  }

  /// Both lines' M-Pesa accounts, as splitting the lines makes them.
  Future<void> twoLines() async {
    for (final line in ['1', '2']) {
      await DriftAccountsRepository(db).accountForInstitution(
        'mpesa',
        name: 'M-Pesa',
        type: AccountType.mpesa,
        openingDate: DateTime.utc(2026, 10),
        currency: 'KES',
        reference: lineReference(line),
      );
    }
  }

  test('references and identities: line 1 keeps `ziidi`, line N is '
      '`ziidi:N`', () {
    expect(keptPerLine(ziidi), isTrue);
    expect(keptPerLine(mshwari), isTrue);
    expect(keptPerLine(chumz), isFalse);
    expect(keptPerLine(eticaMmf), isFalse);
    expect(savingsReferenceOn('ziidi', null), isNull);
    expect(savingsReferenceOn('ziidi', '1'), isNull);
    expect(savingsReferenceOn('ziidi', '2'), 'ziidi:2');
    expect(savingsReferenceOn('ziidi', '1', plainTaken: true), 'ziidi:1');
    expect(savingsLineOfReference('ziidi', 'ziidi:2'), '2');
    expect(savingsLineOfReference('ziidi', null), isNull);
    expect(savingsLineOfReference('ziidi', 'mshwari:2'), isNull);
    expect(savingsLineOfReference('etica', '000000M'), isNull);
    AccountIdentity? identity(String product, String? reference) =>
        identityOfAccount(
          institutionId: null,
          reference: reference,
          product: product,
          type: AccountType.moneyMarket,
        );
    // Existing identities stay as they were.
    expect(
      identity('ziidi', null),
      const AccountIdentity(IdentityKind.product, 'ziidi'),
    );
    expect(
      identity('ziidi', 'ziidi:2'),
      const AccountIdentity(IdentityKind.product, 'ziidi:2'),
    );
    expect(
      identityOfAccount(
        institutionId: 'etica',
        reference: '000000M',
        product: 'etica',
        type: AccountType.moneyMarket,
      ),
      const AccountIdentity(IdentityKind.product, 'etica'),
    );
  });

  test('Add makes one account for each line, under its own wallet', () async {
    await twoLines();
    await byLine.ingest(
      [
        _ziidiIn('TJA0000201', 1000, 12, sim: 'sim:1'),
        _ziidiIn('TJA0000202', 300, 13, sim: 'sim:2'),
      ],
      [_mpesa],
    );
    await savings.add(ziidi, at: DateTime.utc(2026, 11, 20));
    final kept = await productAccounts('ziidi');
    expect(kept, hasLength(2));
    final (one, two) = (kept[0], kept[1]);
    expect(one.reference, isNull);
    expect(two.reference, 'ziidi:2');
    expect(one.familyOf, (await lineWallet('1')).id);
    expect(two.familyOf, (await lineWallet('2')).id);
    expect(one.name, 'Ziidi · Line 1');
    expect(two.name, 'Ziidi · Line 2');
    expect(await mirrored(one.id), ['TJA0000201']);
    expect(await mirrored(two.id), ['TJA0000202']);
    expect((await savings.account(one.id))!.balanceMinor, 100000);
    expect((await savings.account(two.id))!.balanceMinor, 30000);
    expect(
      identityOfRow(two),
      const AccountIdentity(IdentityKind.product, 'ziidi:2'),
    );
    expect(await savingsLineQuestions(db), isEmpty);
  });

  test(
    'a later move on line 2 goes to its own account, never line 1\'s',
    () async {
      await twoLines();
      await byLine.ingest(
        [_ziidiIn('TJA0000211', 1000, 12, sim: 'sim:1')],
        [_mpesa],
      );
      await savings.add(ziidi, at: DateTime.utc(2026, 11, 13));
      final first = (await productAccounts('ziidi')).single;
      expect(first.reference, isNull);
      expect(first.name, 'Ziidi');

      await byLine.ingest(
        [_ziidiIn('TJA0000212', 400, 14, sim: 'sim:2')],
        [_mpesa],
      );
      final kept = await productAccounts('ziidi');
      expect(kept, hasLength(2));
      final two = kept.singleWhere((a) => a.id != first.id);
      expect(two.reference, 'ziidi:2');
      expect(two.familyOf, (await lineWallet('2')).id);
      expect(two.openingDate.toUtc(), DateTime.utc(2026, 11, 14, 11, 30));
      expect(await mirrored(first.id), ['TJA0000211']);
      expect(await mirrored(two.id), ['TJA0000212']);
      expect((await savings.account(first.id))!.balanceMinor, 100000);
      expect((await savings.account(two.id))!.balanceMinor, 40000);
      // The first account, now sharing its product, says its line.
      expect(kept.singleWhere((a) => a.id == first.id).name, 'Ziidi · Line 1');

      // Bringing everything in step again moves nothing.
      await syncSavingsAccounts(db);
      expect(await mirrored(first.id), ['TJA0000211']);
      expect(await mirrored(two.id), ['TJA0000212']);
      expect(await productAccounts('ziidi'), hasLength(2));
    },
  );

  test(
    'one line only, or M-Pesa not split, keeps one account as before',
    () async {
      await unsplit.ingest(
        [_ziidiIn('TJA0000221', 1000, 12), _ziidiIn('TJA0000222', 200, 13)],
        [_mpesa],
      );
      await savings.add(ziidi, at: DateTime.utc(2026, 11, 20));
      final kept = (await productAccounts('ziidi')).single;
      expect(kept.reference, isNull);
      expect(kept.name, 'Ziidi');
      expect(await mirrored(kept.id), ['TJA0000221', 'TJA0000222']);
      expect(await savingsLineQuestions(db), isEmpty);
    },
  );

  group('history already in one account from two lines', () {
    /// Ziidi added while M-Pesa was read as one account, then the lines
    /// split, as on iPhone: each payment moves to its line's account.
    Future<Account> shared() async {
      await unsplit.ingest(
        [_ziidiIn('TJA0000231', 1000, 10), _ziidiIn('TJA0000232', 300, 11)],
        [_mpesa],
      );
      await savings.add(ziidi, at: DateTime.utc(2026, 11, 12));
      final wallet = (await accounts()).singleWhere(
        (a) => a.type == AccountType.mpesa,
      );
      await setLineOfAccount(db, wallet.id, '1');
      final two = await DriftAccountsRepository(db).accountForInstitution(
        'mpesa',
        name: 'M-Pesa',
        type: AccountType.mpesa,
        openingDate: DateTime.utc(2026, 10),
        currency: 'KES',
        reference: lineReference('2'),
      );
      final second = await (db.select(
        db.transactions,
      )..where((t) => t.receiptNo.equals('TJA0000232'))).getSingle();
      await DriftBalancesRepository(db).moveToAccount(second.id, two);
      return (await productAccounts('ziidi')).single;
    }

    test('nothing is split or merged: the person is asked', () async {
      final kept = await shared();
      expect(await mirrored(kept.id), ['TJA0000231', 'TJA0000232']);
      final questions = await savingsLineQuestions(db);
      expect(questions, hasLength(1));
      expect(questions.single.product, ziidi);
      expect(questions.single.accountId, kept.id);
      expect([for (final l in questions.single.lines) l.lineId], ['1', '2']);
      // Ziidi's messages print no balance.
      expect(
        questions.single.lines.every((l) => l.reportedMinor == null),
        true,
      );

      // Until they answer, a new line 2 move joins the one account, as
      // before: no account is made behind their back.
      await byLine.ingest(
        [_ziidiIn('TJA0000233', 200, 14, sim: 'sim:2')],
        [_mpesa],
      );
      expect(await productAccounts('ziidi'), hasLength(1));
      expect(await mirrored(kept.id), [
        'TJA0000231',
        'TJA0000232',
        'TJA0000233',
      ]);
      await syncSavingsAccounts(db);
      expect(await productAccounts('ziidi'), hasLength(1));
      expect(await savingsLineQuestions(db), hasLength(1));
    });

    test('"Same account" is remembered: both lines keep going to it and the '
        'question does not return', () async {
      final kept = await shared();
      await savings.answerLines(
        'ziidi',
        together: true,
        at: DateTime.utc(2026, 11, 15),
      );
      expect(await savingsLineAnswers(db), {'ziidi': linesTogether});
      expect(await savingsLineQuestions(db), isEmpty);
      await byLine.ingest(
        [_ziidiIn('TJA0000234', 200, 16, sim: 'sim:2')],
        [_mpesa],
      );
      expect(await productAccounts('ziidi'), hasLength(1));
      expect(await mirrored(kept.id), [
        'TJA0000231',
        'TJA0000232',
        'TJA0000234',
      ]);
      expect(await savingsLineQuestions(db), isEmpty);
    });

    test('"Keep two" gives line 2 its own account from now on; what is kept '
        'stays where it is', () async {
      final kept = await shared();
      final before = (await savings.account(kept.id))!.balanceMinor;
      final answeredAt = DateTime.utc(2026, 11, 15);
      await savings.answerLines('ziidi', together: false, at: answeredAt);
      expect(await savingsLineAnswers(db), {'ziidi': linesApart});
      expect(await savingsLineQuestions(db), isEmpty);
      final all = await productAccounts('ziidi');
      expect(all, hasLength(2));
      final two = all.singleWhere((a) => a.id != kept.id);
      expect(two.reference, 'ziidi:2');
      expect(two.familyOf, (await lineWallet('2')).id);
      expect(two.openingDate.toUtc(), answeredAt);
      expect(
        identityOfRow(all.singleWhere((a) => a.id == kept.id)),
        const AccountIdentity(IdentityKind.product, 'ziidi'),
      );
      // History stays: the same moves, the same balance, nothing lost.
      expect(await mirrored(kept.id), ['TJA0000231', 'TJA0000232']);
      expect((await savings.account(kept.id))!.balanceMinor, before);
      expect(await mirrored(two.id), isEmpty);

      await byLine.ingest(
        [
          _ziidiIn('TJA0000235', 200, 16, sim: 'sim:2'),
          _ziidiIn('TJA0000236', 100, 17, sim: 'sim:1'),
        ],
        [_mpesa],
      );
      expect(await mirrored(two.id), ['TJA0000235']);
      expect(await mirrored(kept.id), [
        'TJA0000231',
        'TJA0000232',
        'TJA0000236',
      ]);
      await syncSavingsAccounts(db);
      expect(await mirrored(two.id), ['TJA0000235']);
      expect(await productAccounts('ziidi'), hasLength(2));
    });

    test(
      'M-Shwari: each line shows the balance its messages reported',
      () async {
        await unsplit.ingest(
          [
            _shwariIn('TJA0000241', 500, 1500, 20),
            _shwariIn('TJA0000242', 200, 700, 21),
          ],
          [_mpesa],
        );
        await savings.add(mshwari, at: DateTime.utc(2026, 10, 25));
        final wallet = (await accounts()).singleWhere(
          (a) => a.type == AccountType.mpesa,
        );
        await setLineOfAccount(db, wallet.id, '1');
        final two = await DriftAccountsRepository(db).accountForInstitution(
          'mpesa',
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026, 10),
          currency: 'KES',
          reference: lineReference('2'),
        );
        final second = await (db.select(
          db.transactions,
        )..where((t) => t.receiptNo.equals('TJA0000242'))).getSingle();
        await DriftBalancesRepository(db).moveToAccount(second.id, two);
        final question = (await savingsLineQuestions(db)).single;
        expect(question.product, mshwari);
        expect(question.lines, [
          SavingsLineSeen(
            lineId: '1',
            reportedMinor: 150000,
            at: DateTime.utc(2026, 10, 20, 13),
          ),
          SavingsLineSeen(
            lineId: '2',
            reportedMinor: 70000,
            at: DateTime.utc(2026, 10, 21, 13),
          ),
        ]);
      },
    );
  });
}
