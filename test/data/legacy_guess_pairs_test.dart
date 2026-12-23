// Audit C1: a pair stored before the app kept what proves a pair
// (`PairEvidence.legacy`) that is still an unanswered guess counts as two
// ordinary transactions to every figure until the person says Yes. The
// stored link stays and "Was this a move between your accounts?" is still
// asked. Synthetic data; every figure is worked out by hand.
//
// A KES 15,000 M-Pesa send to JOHN KAMAU at 10:00 on 3 Dec 2026, paired
// before v100 with an unrelated KES 15,000 credit from ACME TRADERS at KCB
// at 10:10. Read apart: 15,000 spent (Uncategorised) and 15,000 money in
// (from someone not named yet). Read as the old pair: nothing.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/export_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/ledger/activity_feed.dart';
import 'package:pesaclarity/src/domain/ledger/activity_lines.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 9);

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late ProviderContainer container;
  late int mpesa;
  late int bank;

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    Future<int> account(String name, AccountType type, String ref) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: DateTime.utc(2026, 11),
            openingBalanceMinor: const Value(5000000),
            reference: Value(ref),
          ),
        );
    mpesa = await account('M-Pesa', AccountType.mpesa, '0700000000');
    bank = await account('KCB', AccountType.bank, '1234567890');
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(container.dispose);
  });
  tearDown(() => db.close());

  Future<int> tx(
    int accountId,
    DateTime at, {
    required bool out,
    required String name,
    String? receipt,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: at,
          amountMinor: 1500000,
          direction: out
              ? TransactionDirection.outflow
              : TransactionDirection.inflow,
          kind: Value(out ? TransactionKind.sent : TransactionKind.bank),
          source: TransactionSource.sms,
          counterpartyName: Value(name),
          receiptNo: Value(receipt),
        ),
      );

  /// The guessed pair as v100 left it: paired, proven by nothing newer.
  Future<(int, int)> legacyPair({String? receipt}) async {
    final send = await tx(
      mpesa,
      DateTime.utc(2026, 12, 3, 10),
      out: true,
      name: 'JOHN KAMAU',
      receipt: receipt,
    );
    final credit = await tx(
      bank,
      DateTime.utc(2026, 12, 3, 10, 10),
      out: false,
      name: 'ACME TRADERS LTD',
      receipt: receipt,
    );
    await transactions.saveTransferPairs([
      TransferPair(send, credit),
    ], evidence: PairEvidence.legacy);
    return (send, credit);
  }

  Future<InOut> home() async {
    final provider = homePeriodViewProvider(HomePeriod.thisMonth);
    container
      ..invalidate(provider)
      ..listen(provider, (_, _) {});
    return (await container.read(provider.future)).sums;
  }

  Future<int> booksUncategorisedSpending() async {
    final journal = JournalRepository(db);
    await journal.sync();
    return (await journal.balances())[(
          BookAccount.uncategorisedSpending,
          'KES',
        )] ??
        0;
  }

  Future<LedgerTotals> totals() async {
    final journal = JournalRepository(db);
    await journal.sync();
    return LedgerTotals.of(
      await transactions.categoryEntries(
        from: DateTime.utc(2026, 11),
        to: DateTime.utc(2027),
      ),
      from: DateTime.utc(2026, 12),
      to: DateTime.utc(2027),
      journal: await journal.read(),
    );
  }

  test('an unconfirmed legacy guess counts as two ordinary transactions; the '
      'link and the question stay', () async {
    final (send, credit) = await legacyPair();

    expect(await unconfirmedGuessIds(db), {send, credit});
    final asked = await ownMoveQuestions(db);
    expect(asked.keys.toSet(), {send, credit}, reason: 'still asked');
    final rows = await db.select(db.transactions).get();
    expect(
      {for (final r in rows) r.id: r.transferPairId},
      {send: credit, credit: send},
      reason: 'the stored link is kept',
    );

    final sums = await home();
    expect(sums.outMinor, 1500000, reason: 'the send is spending');
    expect(sums.inMinor, 1500000, reason: 'the credit arrived');
    final t = await totals();
    expect(t.spendingMinor, 1500000);
    expect(t.moneyInMinor, 1500000);
    expect(t.ownTransferMinor, 0);
    expect(await booksUncategorisedSpending(), 1500000);

    final exported = await DriftExportRepository(db).transactions();
    expect(exported.where((e) => e.isOwnTransfer), isEmpty);

    // Activity still shows it as one move, so the question is asked there.
    final entries = await transactions.ledgerEntries(
      from: DateTime.utc(2026, 12),
      to: DateTime.utc(2027),
    );
    final lines = buildActivityFeed(entries).expand((d) => d.lines).toList();
    expect(lines.whereType<OwnTransferLine>(), hasLength(1));
  });

  test('once the person says Yes it counts as a move', () async {
    final (send, credit) = await legacyPair();
    expect(await booksUncategorisedSpending(), 1500000);

    await transactions.answerOwnMove(send, credit, yes: true);

    expect(await unconfirmedGuessIds(db), isEmpty);
    final sums = await home();
    expect(sums.outMinor, 0);
    expect(sums.inMinor, 0);
    final t = await totals();
    expect(t.spendingMinor, 0);
    expect(t.moneyInMinor, 0);
    expect(t.ownTransferMinor, 1500000);
    expect(
      await booksUncategorisedSpending(),
      0,
      reason: 'the journal reposts the pair as a move',
    );
    final exported = await DriftExportRepository(db).transactions();
    expect(exported.where((e) => e.isOwnTransfer), hasLength(2));
  });

  test(
    'a legacy pair both sides of which print one code stays a move',
    () async {
      await legacyPair(receipt: 'QAB1CD2EF3');

      expect(await unconfirmedGuessIds(db), isEmpty);
      final t = await totals();
      expect(t.spendingMinor, 0);
      expect(t.moneyInMinor, 0);
      expect(t.ownTransferMinor, 1500000);
    },
  );
}
