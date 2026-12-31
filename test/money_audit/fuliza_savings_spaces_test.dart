// HX-52 (doc 27 §1.4): Fuliza repaid from savings, and Fuliza in a
// business space beside Personal. Read through the M-Pesa reader into
// each space's own database, as on a phone.
//
// Synthetic messages, every one in a wording already in the repository's
// fixtures: a send and its Fuliza draw (the earlier draws of
// fuliza_sequence_test.dart), money received from ZIIDI and moved from
// M-Shwari (mpesa_family_messages_test.dart), and the automatic repayment
// of the genuine 29 Dec sequence (fuliza_sequence_messages.dart). Every
// figure is worked out by hand from them.
//
// Savings: 145.50 sent with 7.00 cost from an empty wallet, so Fuliza lent
// 152.50 with an access fee of 1.52: 154.02 owed. Then savings came in to
// M-Pesa (600.00 from Ziidi, or 200.00 from M-Shwari) and M-Pesa took the
// 154.02 at once: 445.98 (or 45.98) left, nothing owed.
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
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../helpers/test_app.dart';
import 'fuliza_sequence_messages.dart' as dec29;

final _mpesa = [institutionCatalogue.singleWhere((i) => i.id == 'mpesa')];

// December in Nairobi.
final _from = DateTime.utc(2026, 11, 30, 21);
final _to = DateTime.utc(2026, 12, 31, 21);

Future<void> _read(AppDatabase db, List<SmsMessage> messages) => SmsIngestor(
  accounts: DriftAccountsRepository(db),
  transactions: DriftTransactionsRepository(db),
  reviewInbox: DriftReviewInboxRepository(
    db,
    clock: () => DateTime.utc(2026, 12, 30),
  ),
).ingest(messages, _mpesa);

Future<List<LedgerEntry>> _entries(AppDatabase db) =>
    DriftTransactionsRepository(db)
        .ledgerEntries(from: DateTime.utc(2026), to: _to);

Future<AccountOpening> _wallet(AppDatabase db) async {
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

/// Fuliza owed on [db]'s M-Pesa line after its records, as its messages
/// say; nothing with no M-Pesa line.
Future<int> _fulizaOwed(AppDatabase db) async {
  final lines = await (db.select(
    db.accounts,
  )..where((a) => a.type.equalsValue(AccountType.mpesa))).get();
  if (lines.isEmpty) return 0;
  final all = await _entries(db);
  return FulizaDebt.of([
    for (final e in all)
      if (e.accountId == lines.single.id) e,
  ]).owedMinor;
}

/// The send and the draw that paid for it, on 20 Dec at 8:10 AM.
List<SmsMessage> _borrowed() => [
  dec29.mpesa(
    'TJA0000201 Confirmed. Ksh145.50 sent to JOHN  DOE 0700000101 on '
    '20/12/26 at 8:10 AM. New M-PESA balance is Ksh0.00. Transaction '
    'cost, Ksh7.00.',
    dec29.eat(8, 10, 5, 20),
  ),
  dec29.mpesa(
    'TJA0000201 Confirmed. Fuliza M-PESA amount is Ksh 152.50. Access Fee '
    'charged Ksh 1.52. Total Fuliza M-PESA outstanding amount is '
    'Ksh154.02 due on 19/01/27.',
    dec29.eat(8, 10, 30, 20),
  ),
];

/// M-Pesa's automatic repayment of 154.02, leaving [balance].
SmsMessage _repaid(String balance, DateTime at) => dec29.mpesa(
  'TJA0000203\n Confirmed. Ksh 154.02 from your M-PESA has been used to '
  'fully pay your outstanding Fuliza M-PESA. Available Fuliza M-PESA limit '
  'is Ksh 5000.00. Your M-PESA balance is $balance.',
  at,
);

void main() {
  group('Fuliza repaid from savings', () {
    late AppDatabase db;
    setUp(() => db = openTestDatabase());
    tearDown(() => db.close());

    Future<void> expectRepaidFromSavings({
      required int fromSavingsMinor,
      required int leftMinor,
    }) async {
      expect(await db.select(db.reviewItems).get(), isEmpty);
      final all = await _entries(db);
      final account = await _wallet(db);
      final own = all.where((e) => e.accountId == account.id).toList();

      // Nothing owed once the savings paid it.
      expect(FulizaDebt.of(own).owedMinor, 0);
      final repayment = own.singleWhere(
        (e) => e.kind == TransactionKind.fulizaRepayment,
      );
      expect(repayment.amountMinor, dec29.kes(154, 2));
      final split = FulizaLedger.of(all).splitOf(repayment)!;
      expect(split.draws.map((d) => d.$2), [dec29.kes(152, 50)]);
      expect(split.accessFeesMinor, dec29.kes(1, 52));
      expect(split.beforeRecordsMinor, 0);
      expect(split.unexplainedMinor, 0);

      // The wallet after the repayment, with no gap on the way.
      expect(WalletWalk.of(account, all).checkpoints[repayment.id], leftMinor);
      expect(checkAccount(account, all).gaps, isEmpty);

      // Savings coming back are not income or money from someone not
      // named; the repayment is not spending; the access fee counts once.
      final t = LedgerTotals.of(all, from: _from, to: _to);
      expect(t.incomeMinor, 0);
      expect(t.awaitingPayeeMinor, 0);
      expect(t.moneyInMinor, 0);
      expect(t.spendingMinor, dec29.kes(145, 50));
      expect(t.feesMinor, dec29.kes(7) + dec29.kes(1, 52));
      expect(t.borrowingMinor, dec29.kes(152, 50));
      expect(t.debtRepaymentMinor, dec29.kes(152, 50));
      // The money from savings is the person's own, moved in.
      final fromSavings = own.singleWhere(
        (e) => e.isInflow && e.amountMinor == fromSavingsMinor,
      );
      expect(roleOf(fromSavings), isNot(LedgerRole.income));
      expect(roleOf(fromSavings), isNot(LedgerRole.awaitingPayee));
    }

    test('from Ziidi: 600.00 in, 154.02 repaid, 445.98 left', () async {
      await _read(db, [
        ..._borrowed(),
        dec29.mpesa(
          'TJA0000202 Confirmed.You have received Ksh600.00 from ZIIDI on '
          '22/12/26 5:03 PM. New M-PESA balance is Ksh600.00.',
          dec29.eat(17, 3, 5, 22),
        ),
        _repaid('445.98', dec29.eat(17, 3, 40, 22)),
      ]);
      await expectRepaidFromSavings(
        fromSavingsMinor: dec29.kes(600),
        leftMinor: dec29.kes(445, 98),
      );
    });

    test('from M-Shwari: 200.00 in, 154.02 repaid, 45.98 left', () async {
      await _read(db, [
        ..._borrowed(),
        dec29.mpesa(
          'TJA0000204 Confirmed.Ksh200.00 transferred from M-Shwari account '
          'on 22/12/26 at 4:10 PM. M-Shwari balance is Ksh1,300.00 .M-PESA '
          'balance is Ksh200.00 .Transaction cost Ksh.0.00',
          dec29.eat(16, 10, 5, 22),
        ),
        _repaid('45.98', dec29.eat(16, 10, 40, 22)),
      ]);
      await expectRepaidFromSavings(
        fromSavingsMinor: dec29.kes(200),
        leftMinor: dec29.kes(45, 98),
      );
    });
  });

  group('Fuliza in a business space beside Personal', () {
    late AppDatabase personal;
    late AppDatabase business;

    setUp(() async {
      personal = openTestDatabase();
      business = openTestDatabase();
      await business.becomeSpace(SpaceKind.business);
    });
    tearDown(() async {
      await personal.close();
      await business.close();
    });

    /// The 29 Dec sequence's figures in [db], as fuliza_sequence_test.dart
    /// works them out: repaid in full, the repayment never spending.
    Future<void> expectTheSequenceIn(AppDatabase db) async {
      final all = await _entries(db);
      expect(await _fulizaOwed(db), 0);
      final t = LedgerTotals.of(all, from: _from, to: _to);
      expect(t.incomeMinor, 0, reason: 'borrowing is never income');
      expect(t.spendingMinor, dec29.kes(400 + 800));
      expect(t.feesMinor, dec29.kes(7) + dec29.kes(4, 7) + dec29.kes(13));
      expect(t.borrowingMinor, dec29.kes(407));
      expect(t.debtRepaymentMinor, dec29.kes(407) + dec29.kes(460, 5));
    }

    /// Nothing at all in [db]: no record, no Fuliza owed, no spending.
    Future<void> expectNothingIn(AppDatabase db) async {
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await _fulizaOwed(db), 0);
      final t = LedgerTotals.of(await _entries(db), from: _from, to: _to);
      expect(t.spendingMinor, 0);
      expect(t.feesMinor, 0);
      expect(t.borrowingMinor, 0);
      expect(t.debtRepaymentMinor, 0);
    }

    test('read in the business: repaid there, nothing in Personal', () async {
      await _read(business, dec29.sequence());
      await expectTheSequenceIn(business);
      await expectNothingIn(personal);
    });

    test('read in Personal: repaid there, nothing in the business', () async {
      await _read(personal, dec29.sequence());
      await expectTheSequenceIn(personal);
      await expectNothingIn(business);
    });

    test('a repayment read in the business, its draw in Personal: neither '
        'space gets debt or spending from the other', () async {
      // The draw and its send on the Personal line; the money in and the
      // repayment on the business line.
      final [send, draw, moneyIn, repaid, _, _] = dec29.sequence();
      await _read(personal, [send, draw]);
      await _read(business, [moneyIn, repaid]);

      // Personal: Fuliza still owed, as its messages say, and spending
      // only its own send.
      final p = LedgerTotals.of(await _entries(personal), from: _from, to: _to);
      expect(await _fulizaOwed(personal), dec29.kes(871, 12));
      expect(p.spendingMinor, dec29.kes(400));
      expect(p.debtRepaymentMinor, 0, reason: 'not repaid in Personal');

      // The business: the repayment is never its spending or borrowing,
      // and leaves nothing owed there. (Which figure it counts in, with no
      // draw in the business's records, is reported apart: HX-52 found it
      // counts in none.)
      final b = LedgerTotals.of(await _entries(business), from: _from, to: _to);
      expect(await _fulizaOwed(business), 0);
      expect(b.spendingMinor, 0);
      expect(b.borrowingMinor, 0);
      expect(b.incomeMinor, 0);
    });
  });
}
