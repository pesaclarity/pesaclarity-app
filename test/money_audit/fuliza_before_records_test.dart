// HX-63 (owner rule, doc 27): a Fuliza repayment counts even when the
// borrowing it repaid is older than the records.
//
// 500.00 comes in and M-Pesa takes 213.00 at once for Fuliza owed from
// before the first message read: 287.00 left. The 213.00 is debt repaid,
// a cash outflow, never spending, a cost or income, and no draw is made
// up for it. With nothing showing what was drawn and what was charged, it
// stays one amount owed from before the records. The balance agrees, so
// there is no balance difference. When the earlier messages are read in
// later, the same repayment pays the draw and its access fee they show,
// once.
//
// Synthetic messages in wordings already in the repository's fixtures:
// money received and the automatic repayment of the 29 Dec sequence
// (fuliza_sequence_messages.dart), and a send with its Fuliza draw
// (fuliza_savings_spaces_test.dart).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/activity/application/activity_providers.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../helpers/test_app.dart';
import 'fuliza_sequence_messages.dart' as dec29;

final _mpesa = [institutionCatalogue.singleWhere((i) => i.id == 'mpesa')];

// December in Nairobi.
final _from = DateTime.utc(2026, 11, 30, 21);
final _to = DateTime.utc(2026, 12, 31, 21);
final _now = DateTime.utc(2026, 12, 30);
const kes = dec29.kes;

/// 500.00 received, the wallet at 500.00 before Fuliza took its share.
SmsMessage _moneyIn() => dec29.mpesa(
  'TJA0000301 Confirmed.You have received Ksh500.00 from Example Mutual '
  'Mobile Services 600000 on 29/12/26 at 4:16 PM New M-PESA balance is '
  'Ksh500.00.  See all your balances now https://example.com/aaaaa',
  dec29.eat(16, 16, 20),
);

/// M-Pesa takes 213.00 for Fuliza: 287.00 left.
SmsMessage _repaid() => dec29.mpesa(
  'TJA0000302\n Confirmed. Ksh 213.00 from your M-PESA has been used to '
  'fully pay your outstanding Fuliza M-PESA. Available Fuliza M-PESA limit '
  'is Ksh 5000.00. Your M-PESA balance is 287.00.',
  dec29.eat(16, 16, 40),
);

/// The earlier messages: 203.89 sent with 7.00 cost from an empty wallet,
/// so Fuliza lent 210.89 with an access fee of 2.11: 213.00 owed.
List<SmsMessage> _earlier() => [
  dec29.mpesa(
    'TJA0000300 Confirmed. Ksh203.89 sent to JOHN  DOE 0700000101 on '
    '20/12/26 at 8:10 AM. New M-PESA balance is Ksh0.00. Transaction '
    'cost, Ksh7.00.',
    dec29.eat(8, 10, 5, 20),
  ),
  dec29.mpesa(
    'TJA0000300 Confirmed. Fuliza M-PESA amount is Ksh 210.89. Access Fee '
    'charged Ksh 2.11. Total Fuliza M-PESA outstanding amount is '
    'Ksh213.00 due on 19/01/27.',
    dec29.eat(8, 10, 30, 20),
  ),
];

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = openTestDatabase();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> read(List<SmsMessage> messages) => SmsIngestor(
    accounts: DriftAccountsRepository(db),
    transactions: DriftTransactionsRepository(db),
    reviewInbox: DriftReviewInboxRepository(db, clock: () => _now),
  ).ingest(messages, _mpesa);

  Future<List<LedgerEntry>> entries() =>
      DriftTransactionsRepository(db)
          .ledgerEntries(from: DateTime.utc(2026), to: _to);

  Future<JournalBalances> journal() async {
    container.invalidate(activityJournalProvider);
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.read(activityJournalProvider.future);
    }
    return container.read(activityJournalProvider.future);
  }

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

  test('with no draw in the records: 213.00 is debt repaid, no draw is '
      'made up, and the wallet agrees at 287.00', () async {
    await read([_moneyIn(), _repaid()]);
    final all = await entries();
    final account = await wallet();
    final repayment = all.singleWhere(
      (e) => e.kind == TransactionKind.fulizaRepayment,
    );

    // No borrowing is invented, and nothing is left owed.
    expect(all.where((e) => e.kind == TransactionKind.fulizaDraw), isEmpty);
    expect(FulizaDebt.of(all).owedMinor, 0);

    // Owed from before the records; what was drawn and what was charged
    // is not known, so none of it is a cost.
    final split = FulizaLedger.of(all).splitOf(repayment)!;
    expect(split.beforeRecordsMinor, kes(213));
    expect(split.draws, isEmpty);
    expect(split.accessFeesMinor, 0);
    expect(split.dailyChargesMinor, 0);
    expect(split.unexplainedMinor, 0);

    // The wallet: 500.00 − 213.00 = 287.00, with no gap.
    expect(WalletWalk.of(account, all).checkpoints[repayment.id], kes(287));
    expect(checkAccount(account, all).gaps, isEmpty);

    // Debt repaid, a cash outflow; never spending, a cost, borrowing or
    // income. The same with and without the journal.
    for (final books in [null, await journal()]) {
      final t = LedgerTotals.of(all, from: _from, to: _to, journal: books);
      expect(t.debtRepaymentMinor, kes(213), reason: 'journal: $books');
      expect(t.spendingMinor, 0);
      expect(t.feesMinor, 0);
      expect(t.borrowingMinor, 0);
      expect(t.incomeMinor, lessThanOrEqualTo(kes(500)));
    }

    // The journal holds 287.00, with nothing left unsorted for it.
    final books = await journal();
    expect(
      books.heldAt(account, at: _now.add(const Duration(days: 1))),
      kes(287),
    );
    expect(books.partsOf(repayment)?.spendingMinor ?? 0, 0);
    // Only the 500.00 from a sender not yet named waits to be sorted;
    // nothing of the repayment does.
    expect(
      books.balanceOf(BookAccount.notYetSorted, currency: 'KES'),
      kes(500),
    );
  });

  test('the earlier messages read in later: the same repayment pays the draw '
      'and its access fee, once', () async {
    await read([_moneyIn(), _repaid()]);
    await read(_earlier());
    // Read again: nothing is added twice.
    await read([..._earlier(), _moneyIn(), _repaid()]);
    final all = await entries();
    final repayments = all
        .where((e) => e.kind == TransactionKind.fulizaRepayment)
        .toList();
    expect(repayments, hasLength(1));
    expect(
      all.where((e) => e.kind == TransactionKind.fulizaDraw),
      hasLength(1),
    );
    expect(FulizaDebt.of(all).owedMinor, 0);

    final split = FulizaLedger.of(all).splitOf(repayments.single)!;
    expect(split.draws.map((d) => d.$2), [kes(210, 89)]);
    expect(split.accessFeesMinor, kes(2, 11));
    expect(split.beforeRecordsMinor, 0);
    expect(split.unexplainedMinor, 0);

    // The wallet now opens with its first message, so the earlier
    // messages count in its balances and Fuliza, not as held before it.
    final opened = await (db.select(
      db.accounts,
    )..where((a) => a.type.equalsValue(AccountType.mpesa))).getSingle();
    // The send's own time, 8:10 AM on 20 Dec in Nairobi.
    expect(
      opened.openingDate.isAtSameMomentAs(DateTime.utc(2026, 12, 20, 5, 10)),
      isTrue,
    );
    final account = await wallet();
    expect(checkAccount(account, all).gaps, isEmpty);
    final books = await journal();
    expect(
      books.balanceOf(BookAccount.fulizaOwed(account.id), currency: 'KES'),
      0,
      reason: 'nothing owed once repaid',
    );
    expect(
      books.balanceOf(BookAccount.openingBalances, currency: 'KES'),
      0,
      reason: 'no debt from before the records once its draw is read',
    );
    for (final books in [null, books]) {
      final t = LedgerTotals.of(all, from: _from, to: _to, journal: books);
      expect(t.borrowingMinor, kes(210, 89), reason: 'journal: $books');
      // What was drawn is repaid; the access fee is a cost once, when
      // charged.
      expect(t.debtRepaymentMinor, kes(210, 89));
      expect(t.feesMinor, kes(7) + kes(2, 11));
      expect(t.spendingMinor, kes(203, 89));
    }
  });
}
