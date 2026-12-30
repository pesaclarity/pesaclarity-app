import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../helpers/test_app.dart';

// Phase 3 (doc 26 §1): the owner's six M-Pesa messages of 29 Dec 2026, in
// their wording, spacing, line breaks, amounts and dates, with every
// receipt, name, number and link replaced (D-26). The send and its Fuliza
// draw share a receipt; the money in and the repayment it paid do not.
// Every expected figure is worked out by hand from the messages, in doc 26
// §1, not read from a screen.

int _kes(int shillings, [int cents = 0]) => shillings * 100 + cents;

/// 29 Dec 2026 (or [day] of December) in Nairobi, as UTC.
DateTime _eat(int hour, int minute, [int second = 0, int day = 29]) =>
    DateTime.utc(2026, 12, day, hour - 3, minute, second);

SmsMessage _mpesa(String body, DateTime at) =>
    SmsMessage(sender: 'MPESA', body: body, receivedAt: at);

/// S3: KES 400.00 sent, cost 7.00, the wallet at 0.00: Fuliza covered it.
SmsMessage _send([DateTime? at]) => _mpesa(
  'TJA0000103 Confirmed. Ksh400.00 sent to JOHN  DOE 0700000101 on 29/12/26 '
  'at 4:15 PM. New M-PESA balance is Ksh0.00. Transaction cost, Ksh7.00.  '
  'Amount you can transact within the day is 498,391.00. See all your '
  'balances now https://example.com/bbbbb',
  at ?? _eat(16, 15, 5),
);

/// S4: the draw, with the send's receipt. 871.12 − 407.00 − 4.07 = 460.05
/// was owed before it.
SmsMessage _draw([DateTime? at]) => _mpesa(
  'TJA0000103 Confirmed. Fuliza M-PESA amount is Ksh 407.00. Access Fee '
  'charged Ksh 4.07. Total Fuliza M-PESA outstanding amount is Ksh871.12 '
  'due on 28/01/27. To check daily charges, Dial *000#OK Select Query '
  'Charges',
  at ?? _eat(16, 15, 30),
);

/// S1: money in, printing the balance before Fuliza took its share.
SmsMessage _moneyIn([DateTime? at]) => _mpesa(
  'TJA0000101 Confirmed.You have received Ksh2,900.00 from Example Mutual '
  'Mobile Services 600000 on 29/12/26 at 4:16 PM New M-PESA balance is '
  'Ksh2,900.00.  See all your balances now https://example.com/aaaaa',
  at ?? _eat(16, 16, 20),
);

/// S2: the automatic repayment, its own receipt, a line break after it and
/// no Ksh before the balance printed after it. No time of its own.
SmsMessage _repaid(DateTime at) => _mpesa(
  'TJA0000102\n Confirmed. Ksh 871.12 from your M-PESA has been used to '
  'fully pay your outstanding Fuliza M-PESA. Available Fuliza M-PESA limit '
  'is Ksh 5000.00. Your M-PESA balance is 2028.88.',
  at,
);

/// S5: a later send. 2,028.88 − 813.00 = 1,215.88, but 1,578.05 is
/// printed: 362.17 came in that no message shows.
SmsMessage _laterSend() => _mpesa(
  'TJA0000104 Confirmed. Ksh800.00 sent to MARY  ROE 0700000102 on 29/12/26 '
  'at 9:39 PM. New M-PESA balance is Ksh1,578.05. Transaction cost, '
  'Ksh13.00.  Amount you can transact within the day is 481,953.17. See all '
  'your balances now https://example.com/bbbbb',
  _eat(21, 39, 5),
);

/// S6: saving into Ziidi, an own transfer: 1,578.05 − 80.00 = 1,498.05.
SmsMessage _ziidi() => _mpesa(
  'TJA0000105 Confirmed. Ksh80.00 sent to ZIIDI on 29/12/26 at 9:40 PM New '
  'M-PESA balance is Ksh1,498.05. Transaction cost, Ksh0.00.Amount you can '
  'transact within the day is 481,873.17. See all your balances now '
  'https://example.com/aaaaa',
  _eat(21, 40, 5),
);

List<SmsMessage> _sequence({DateTime? repaidAt}) => [
  _send(),
  _draw(),
  _moneyIn(),
  _repaid(repaidAt ?? _eat(16, 16, 40)),
  _laterSend(),
  _ziidi(),
];

void main() {
  late AppDatabase db;
  late SmsIngestor ingestor;
  late DriftTransactionsRepository transactions;
  final mpesa = [institutionCatalogue.singleWhere((i) => i.id == 'mpesa')];
  // December in Nairobi.
  final from = DateTime.utc(2026, 11, 30, 21);
  final to = DateTime.utc(2026, 12, 31, 21);

  setUp(() {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      reviewInbox: DriftReviewInboxRepository(
        db,
        clock: () => DateTime.utc(2026, 12, 30),
      ),
    );
  });
  tearDown(() => db.close());

  Future<List<LedgerEntry>> entries() =>
      transactions.ledgerEntries(from: DateTime.utc(2026), to: to);

  Future<AccountOpening> wallet() async {
    final row = await (db.select(
      db.accounts,
    )..where((a) => a.type.equalsValue(AccountType.mpesa))).getSingle();
    return AccountOpening(
      id: row.id,
      type: row.type,
      openingBalanceMinor: 0,
      openingDate: DateTime.utc(2026, 12),
      openingSource: BalanceSource.unknown,
    );
  }

  Future<void> expectTheSequence() async {
    final all = await entries();
    final account = await wallet();
    final own = all.where((e) => e.accountId == account.id).toList();

    final review = await db.select(db.reviewItems).get();
    expect(review, isEmpty, reason: 'every message is read (R-1)');
    expect(own, hasLength(6));

    final draw = own.singleWhere((e) => e.amountMinor == _kes(407));
    final debt = FulizaDebt.of(own);
    expect(debt.owedMinor, 0, reason: 'S2 paid Fuliza in full');
    expect(
      debt.beforeRecordsOn(draw.id),
      _kes(460, 5),
      reason: 'no earlier Fuliza message: owed from before the records',
    );

    final repayment = own.singleWhere((e) => e.amountMinor == _kes(871, 12));
    final split = FulizaLedger.of(all).splitOf(repayment)!;
    expect(split.draws.map((d) => (d.$1.id, d.$2)), [(draw.id, _kes(407))]);
    expect(split.accessFeesMinor, _kes(4, 7));
    expect(split.dailyChargesMinor, 0);
    expect(split.beforeRecordsMinor, _kes(460, 5));
    expect(split.unexplainedMinor, 0);
    expect(split.totalMinor, _kes(871, 12));

    final check = checkAccount(account, all);
    expect(
      check.gaps.map((g) => g.gapMinor),
      [_kes(362, 17)],
      reason:
          'nothing unexplained at 4:16 PM; only the money in no '
          'message shows, before S5',
    );
    expect(check.gaps.single.to.amountMinor, _kes(800));

    final t = LedgerTotals.of(all, from: from, to: to);
    expect(t.incomeMinor, 0, reason: 'borrowing is never income');
    expect(t.awaitingPayeeMinor, _kes(2900), reason: 'the money in');
    expect(t.spendingMinor, _kes(400 + 800));
    expect(t.feesMinor, _kes(7) + _kes(4, 7) + _kes(13));
    expect(t.borrowingMinor, _kes(407));
    expect(
      t.debtRepaymentMinor,
      _kes(407) + _kes(460, 5),
      reason:
          'D-23: the draw and what was owed before the records; the '
          'access fee counted once, when charged',
    );
    expect(t.ownTransferMinor, _kes(80), reason: 'Ziidi is the person\'s');
  }

  group('29 Dec 2026 sequence', () {
    test('six messages in the order they arrived', () async {
      await ingestor.ingest(_sequence(), mpesa);
      await expectTheSequence();
    });

    test('the repayment arriving before the money it was paid from', () async {
      // S2 prints no time; delayed money in leaves it sorted first.
      await ingestor.ingest(_sequence(repaidAt: _eat(16, 15, 50)), mpesa);
      await expectTheSequence();
    });

    test('read twice, and read again, nothing is counted twice', () async {
      await ingestor.ingest(_sequence(), mpesa);
      await ingestor.ingest(_sequence(), mpesa);
      await ingestor.ingest(_sequence(), mpesa, again: true);
      await expectTheSequence();
    });

    test('the same draw arriving again a minute later is one draw', () async {
      await ingestor.ingest([..._sequence(), _draw(_eat(16, 17, 10))], mpesa);
      await expectTheSequence();
    });

    test('the repayment arriving again later, spaced differently, is one '
        'repayment (R-7)', () async {
      final again = _mpesa(
        _repaid(_eat(16, 16, 40)).body.replaceFirst('\n ', ' '),
        _eat(16, 19, 5),
      );
      await ingestor.ingest([..._sequence(), again], mpesa);
      await expectTheSequence();
    });

    test('a message never read leaves the rest as they are', () async {
      // S2 lost: Fuliza still owed after the money in, as the messages
      // say, and nothing is made up to cover it.
      await ingestor.ingest([
        for (final m in _sequence())
          if (!m.body.contains('TJA0000102')) m,
      ], mpesa);
      final all = await entries();
      final account = await wallet();
      final own = all.where((e) => e.accountId == account.id).toList();
      expect(own, hasLength(5));
      expect(FulizaDebt.of(own).owedMinor, _kes(871, 12));
      expect(
        checkAccount(account, all).gaps.map((g) => g.gapMinor),
        [-_kes(871, 12) + _kes(362, 17)],
        reason:
            'the lost repayment and the money in no message shows, '
            'together, before S5',
      );
    });
  });

  group('with the earlier draws on the phone', () {
    // Synthetic draws before the sequence that make up the 460.05:
    // 152.50 + 1.52 = 154.02, then 303.00 + 3.03, 460.05 owed.
    List<SmsMessage> earlier() => [
      _mpesa(
        'TJA0000091 Confirmed. Ksh145.50 sent to JOHN  DOE 0700000101 on '
        '22/12/26 at 8:10 AM. New M-PESA balance is Ksh0.00. Transaction '
        'cost, Ksh7.00.',
        _eat(8, 10, 5, 22),
      ),
      _mpesa(
        'TJA0000091 Confirmed. Fuliza M-PESA amount is Ksh 152.50. Access Fee '
        'charged Ksh 1.52. Total Fuliza M-PESA outstanding amount is '
        'Ksh154.02 due on 21/01/27.',
        _eat(8, 10, 30, 22),
      ),
      _mpesa(
        'TJA0000092 Confirmed. Ksh290.00 sent to MARY  ROE 0700000102 on '
        '26/12/26 at 6:30 PM. New M-PESA balance is Ksh0.00. Transaction '
        'cost, Ksh13.00.',
        _eat(18, 30, 5, 26),
      ),
      _mpesa(
        'TJA0000092 Confirmed. Fuliza M-PESA amount is Ksh 303.00. Access Fee '
        'charged Ksh 3.03. Total Fuliza M-PESA outstanding amount is '
        'Ksh460.05 due on 25/01/27.',
        _eat(18, 30, 30, 26),
      ),
    ];

    test('the 460.05 is the earlier draws and fees, none from before the '
        'records', () async {
      await ingestor.ingest([...earlier(), ..._sequence()], mpesa);
      final all = await entries();
      final account = await wallet();
      final own = all.where((e) => e.accountId == account.id).toList();
      final debt = FulizaDebt.of(own);
      expect(debt.owedMinor, 0);
      for (final e in own) {
        expect(debt.beforeRecordsOn(e.id), 0, reason: 'every draw is known');
      }
      expect(checkAccount(account, all).gaps.map((g) => g.gapMinor), [
        _kes(362, 17),
      ]);
      final repayment = own.singleWhere((e) => e.amountMinor == _kes(871, 12));
      final split = FulizaLedger.of(all).splitOf(repayment)!;
      expect(split.draws.map((d) => d.$2), [
        _kes(152, 50),
        _kes(303),
        _kes(407),
      ]);
      expect(split.accessFeesMinor, _kes(1, 52) + _kes(3, 3) + _kes(4, 7));
      expect(split.beforeRecordsMinor, 0);
      expect(split.unexplainedMinor, 0);
      expect(split.totalMinor, _kes(871, 12));
      final t = LedgerTotals.of(all, from: from, to: to);
      expect(t.borrowingMinor, _kes(152, 50) + _kes(303) + _kes(407));
      expect(
        t.debtRepaymentMinor,
        _kes(152, 50) + _kes(303) + _kes(407),
        reason: 'the three draws repaid; their fees counted when charged',
      );
      expect(
        t.feesMinor,
        _kes(7 + 13 + 7 + 13) + _kes(1, 52) + _kes(3, 3) + _kes(4, 7),
      );
      expect(t.spendingMinor, _kes(145, 50) + _kes(290) + _kes(400 + 800));
      expect(t.incomeMinor, 0);
    });
  });
}
