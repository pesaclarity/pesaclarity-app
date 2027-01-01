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
import 'fuliza_sequence_messages.dart' as dec29;

// Phase 3 (doc 26 §1): the owner's six M-Pesa messages of 29 Dec 2026, in
// their wording, spacing, line breaks, amounts and dates, with every
// receipt, name, number and link replaced (D-26). The send and its Fuliza
// draw share a receipt; the money in and the repayment it paid do not.
// Every expected figure is worked out by hand from the messages, in doc 26
// §1, not read from a screen.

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

    final draw = own.singleWhere((e) => e.amountMinor == dec29.kes(407));
    final debt = FulizaDebt.of(own);
    expect(debt.owedMinor, 0, reason: 'S2 paid Fuliza in full');
    expect(
      debt.beforeRecordsOn(draw.id),
      dec29.kes(460, 5),
      reason: 'no earlier Fuliza message: owed from before the records',
    );

    final repayment = own.singleWhere(
      (e) => e.amountMinor == dec29.kes(871, 12),
    );
    // HX-50: 2,900.00 in, 871.12 repaid from it, 2,028.88 left, as the
    // repayment message prints and as the walk works it out, with no gap
    // between the money in and the repayment.
    final moneyIn = own.singleWhere((e) => e.amountMinor == dec29.kes(2900));
    expect(moneyIn.balanceAfterMinor, dec29.kes(2900));
    expect(repayment.balanceAfterMinor, dec29.kes(2028, 88));
    expect(
      dec29.kes(2900) - repayment.amountMinor,
      dec29.kes(2028, 88),
      reason: '2,900.00 less 871.12',
    );
    final walk = WalletWalk.of(account, all);
    expect(
      walk.checkpoints[repayment.id],
      dec29.kes(2028, 88),
      reason: 'the wallet after the repayment',
    );

    final split = FulizaLedger.of(all).splitOf(repayment)!;
    expect(split.draws.map((d) => (d.$1.id, d.$2)), [
      (draw.id, dec29.kes(407)),
    ]);
    expect(split.accessFeesMinor, dec29.kes(4, 7));
    expect(split.dailyChargesMinor, 0);
    expect(split.beforeRecordsMinor, dec29.kes(460, 5));
    expect(split.unexplainedMinor, 0);
    expect(split.totalMinor, dec29.kes(871, 12));

    final check = checkAccount(account, all);
    expect(
      check.gaps.map((g) => g.gapMinor),
      [dec29.kes(362, 17)],
      reason:
          'nothing unexplained at 4:16 PM; only the money in no '
          'message shows, before S5',
    );
    expect(check.gaps.single.to.amountMinor, dec29.kes(800));
    expect(
      check.gaps.where((g) => g.to.id == repayment.id || g.to.id == moneyIn.id),
      isEmpty,
      reason: 'HX-50: no false gap at the money in or the repayment',
    );

    final t = LedgerTotals.of(all, from: from, to: to);
    expect(t.incomeMinor, 0, reason: 'borrowing is never income');
    expect(t.awaitingPayeeMinor, dec29.kes(2900), reason: 'the money in');
    expect(t.spendingMinor, dec29.kes(400 + 800));
    expect(t.feesMinor, dec29.kes(7) + dec29.kes(4, 7) + dec29.kes(13));
    expect(t.borrowingMinor, dec29.kes(407));
    expect(
      t.debtRepaymentMinor,
      dec29.kes(407) + dec29.kes(460, 5),
      reason:
          'D-23: the draw and what was owed before the records; the '
          'access fee counted once, when charged',
    );
    expect(t.ownTransferMinor, dec29.kes(80), reason: 'Ziidi is the person\'s');
  }

  group('29 Dec 2026 sequence', () {
    test('six messages in the order they arrived', () async {
      await ingestor.ingest(dec29.sequence(), mpesa);
      await expectTheSequence();
    });

    test('the repayment arriving before the money it was paid from', () async {
      // S2 prints no time; delayed money in leaves it sorted first.
      await ingestor.ingest(
        dec29.sequence(repaidAt: dec29.eat(16, 15, 50)),
        mpesa,
      );
      await expectTheSequence();
    });

    test('read twice, and read again, nothing is counted twice', () async {
      await ingestor.ingest(dec29.sequence(), mpesa);
      await ingestor.ingest(dec29.sequence(), mpesa);
      await ingestor.ingest(dec29.sequence(), mpesa, again: true);
      await expectTheSequence();
    });

    test('the same draw arriving again a minute later is one draw', () async {
      await ingestor.ingest([
        ...dec29.sequence(),
        dec29.draw(dec29.eat(16, 17, 10)),
      ], mpesa);
      await expectTheSequence();
    });

    test('the repayment arriving again later, spaced differently, is one '
        'repayment (R-7)', () async {
      final again = dec29.mpesa(
        dec29.repaid(dec29.eat(16, 16, 40)).body.replaceFirst('\n ', ' '),
        dec29.eat(16, 19, 5),
      );
      await ingestor.ingest([...dec29.sequence(), again], mpesa);
      await expectTheSequence();
    });

    test('a message never read leaves the rest as they are', () async {
      // S2 lost: Fuliza still owed after the money in, as the messages
      // say, and nothing is made up to cover it.
      await ingestor.ingest([
        for (final m in dec29.sequence())
          if (!m.body.contains('TJA0000102')) m,
      ], mpesa);
      final all = await entries();
      final account = await wallet();
      final own = all.where((e) => e.accountId == account.id).toList();
      expect(own, hasLength(5));
      expect(FulizaDebt.of(own).owedMinor, dec29.kes(871, 12));
      expect(
        checkAccount(account, all).gaps.map((g) => g.gapMinor),
        [-dec29.kes(871, 12) + dec29.kes(362, 17)],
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
      dec29.mpesa(
        'TJA0000091 Confirmed. Ksh145.50 sent to JOHN  DOE 0700000101 on '
        '22/12/26 at 8:10 AM. New M-PESA balance is Ksh0.00. Transaction '
        'cost, Ksh7.00.',
        dec29.eat(8, 10, 5, 22),
      ),
      dec29.mpesa(
        'TJA0000091 Confirmed. Fuliza M-PESA amount is Ksh 152.50. Access Fee '
        'charged Ksh 1.52. Total Fuliza M-PESA outstanding amount is '
        'Ksh154.02 due on 21/01/27.',
        dec29.eat(8, 10, 30, 22),
      ),
      dec29.mpesa(
        'TJA0000092 Confirmed. Ksh290.00 sent to MARY  ROE 0700000102 on '
        '26/12/26 at 6:30 PM. New M-PESA balance is Ksh0.00. Transaction '
        'cost, Ksh13.00.',
        dec29.eat(18, 30, 5, 26),
      ),
      dec29.mpesa(
        'TJA0000092 Confirmed. Fuliza M-PESA amount is Ksh 303.00. Access Fee '
        'charged Ksh 3.03. Total Fuliza M-PESA outstanding amount is '
        'Ksh460.05 due on 25/01/27.',
        dec29.eat(18, 30, 30, 26),
      ),
    ];

    test('the 460.05 is the earlier draws and fees, none from before the '
        'records', () async {
      await ingestor.ingest([...earlier(), ...dec29.sequence()], mpesa);
      final all = await entries();
      final account = await wallet();
      final own = all.where((e) => e.accountId == account.id).toList();
      final debt = FulizaDebt.of(own);
      expect(debt.owedMinor, 0);
      for (final e in own) {
        expect(debt.beforeRecordsOn(e.id), 0, reason: 'every draw is known');
      }
      expect(checkAccount(account, all).gaps.map((g) => g.gapMinor), [
        dec29.kes(362, 17),
      ]);
      final repayment = own.singleWhere(
        (e) => e.amountMinor == dec29.kes(871, 12),
      );
      final split = FulizaLedger.of(all).splitOf(repayment)!;
      expect(split.draws.map((d) => d.$2), [
        dec29.kes(152, 50),
        dec29.kes(303),
        dec29.kes(407),
      ]);
      expect(
        split.accessFeesMinor,
        dec29.kes(1, 52) + dec29.kes(3, 3) + dec29.kes(4, 7),
      );
      expect(split.beforeRecordsMinor, 0);
      expect(split.unexplainedMinor, 0);
      expect(split.totalMinor, dec29.kes(871, 12));
      final t = LedgerTotals.of(all, from: from, to: to);
      expect(
        t.borrowingMinor,
        dec29.kes(152, 50) + dec29.kes(303) + dec29.kes(407),
      );
      expect(
        t.debtRepaymentMinor,
        dec29.kes(152, 50) + dec29.kes(303) + dec29.kes(407),
        reason: 'the three draws repaid; their fees counted when charged',
      );
      expect(
        t.feesMinor,
        dec29.kes(7 + 13 + 7 + 13) +
            dec29.kes(1, 52) +
            dec29.kes(3, 3) +
            dec29.kes(4, 7),
      );
      expect(
        t.spendingMinor,
        dec29.kes(145, 50) + dec29.kes(290) + dec29.kes(400 + 800),
      );
      expect(t.incomeMinor, 0);
    });
  });
}
