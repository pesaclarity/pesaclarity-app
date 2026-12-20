// Audit B: reconciliation, openGaps, the 90-day window, closed periods and
// correction trails, against the stored journal. Synthetic data only.
// Each test asserts the CORRECT behaviour; a failure proves a defect.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';

import '../test/helpers/spaces_harness.dart';
import '../test/helpers/test_app.dart';

int kes(int s) => s * 100;

Future<int> account(
  AppDatabase db,
  String name,
  AccountType type, {
  required DateTime opened,
  int opening = 0,
}) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: name,
        type: type,
        openingDate: opened,
        openingBalanceMinor: Value(opening),
      ),
    );

Future<int> sms(
  AppDatabase db,
  int accountId,
  DateTime at,
  int amount, {
  int? balance,
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  TransactionSource source = TransactionSource.sms,
}) => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: at,
        amountMinor: amount,
        direction: inflow
            ? TransactionDirection.inflow
            : TransactionDirection.outflow,
        kind: Value(kind),
        source: source,
        balanceAfterMinor: Value(balance),
      ),
    );

void main() {
  group('B1 openGaps()', () {
    test(
      'opposing differences on one account do not net to "reconciled"',
      () async {
        final db = openTestDatabase();
        final journal = JournalRepository(db);
        final bank = await account(
          db,
          'Sample bank',
          AccountType.bank,
          opened: DateTime.utc(2026, 9),
        );
        await sms(
          db,
          bank,
          DateTime.utc(2026, 9, 5, 9),
          kes(100),
          balance: kes(9900),
        );
        // Records say 9,800; the bank says 14,800: +5,000 unexplained.
        await sms(
          db,
          bank,
          DateTime.utc(2026, 10, 1, 9),
          kes(100),
          balance: kes(14800),
        );
        // Records say 14,700; the bank says 9,700: -5,000 unexplained.
        await sms(
          db,
          bank,
          DateTime.utc(2026, 11, 1, 9),
          kes(100),
          balance: kes(9700),
        );
        await journal.rebuild();
        final diffs = (await journal.entries(live: true))
            .where((e) => e.source == JournalSource.balanceDifference)
            .toList();
        expect(diffs, hasLength(2), reason: 'two separate unexplained gaps');
        final open = await journal.openGaps();
        expect(
          open.containsKey(bank),
          isTrue,
          reason: 'two open gaps of +5,000 and -5,000 reported as $open',
        );
      },
    );

    test(
      'a gap the person confirmed as a correction is not an open gap',
      () async {
        final db = openTestDatabase();
        final journal = JournalRepository(db);
        final mpesa = await account(
          db,
          'M-Pesa',
          AccountType.mpesa,
          opened: DateTime.utc(2026, 11),
        );
        final at = DateTime.utc(2026, 11, 10, 6);
        await sms(db, mpesa, at, kes(100), balance: kes(5800));
        await sms(db, mpesa, at, kes(100), balance: kes(9000));
        await DriftBalancesRepository(db).setBalance(
          mpesa,
          statedMinor: kes(9000),
          differenceMinor: kes(3300),
          at: at,
          currency: 'KES',
        );
        await journal.rebuild();
        final ns = (await journal
            .balances())[(BookAccount.notYetSorted, 'KES')];
        expect(ns ?? 0, 0, reason: 'confirmed: Balance corrections, not NYS');
        expect(
          await journal.openGaps(),
          isEmpty,
          reason: 'openGaps counts the confirmed correction as open',
        );
      },
    );
  });

  group('B4 90-day window', () {
    test('an unresolved difference older than 90 days still shows', () async {
      final db = openTestDatabase();
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 6),
      );
      await sms(
        db,
        bank,
        DateTime.utc(2026, 7, 1, 9),
        kes(100),
        balance: kes(10000),
      );
      // Records say 9,900; the bank says 4,900. Its last message.
      await sms(
        db,
        bank,
        DateTime.utc(2026, 8, 1, 9),
        kes(100),
        balance: kes(4900),
      );
      final c = twoSpaces(
        personal: db,
        other: openTestDatabase(),
        clock: () => DateTime.utc(2026, 12, 20, 9),
      );
      addTearDown(c.dispose);
      final sub = c.listen(balancesOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      final overview = await c.read(balancesOverviewProvider.future);
      final row = overview.byId(bank)!;
      final journal = JournalRepository(db);
      final ns = (await journal.balances())[(BookAccount.notYetSorted, 'KES')];
      expect(ns, -kes(5000), reason: 'the journal still holds the gap');
      expect(
        row.check.status,
        isNot(BalanceStatus.matches),
        reason:
            'latest balance is 5,000 off, but status is '
            '${row.check.status.name}, needsALook=${row.check.needsALook}',
      );
    });
  });

  group('B5 closed period', () {
    test(
      'a closed month\'s spending total does not change after an edit',
      () async {
        final db = openTestDatabase();
        final now = DateTime.utc(2026, 12, 14, 9);
        final journal = JournalRepository(db, clock: () => now);
        final bank = await account(
          db,
          'Sample bank',
          AccountType.bank,
          opened: DateTime.utc(2026, 9),
        );
        final spend = await sms(
          db,
          bank,
          DateTime.utc(2026, 10, 10, 9),
          kes(2500),
          source: TransactionSource.manual,
        );
        await sms(
          db,
          bank,
          DateTime.utc(2026, 10, 1, 9),
          kes(10000),
          inflow: true,
          kind: TransactionKind.received,
          source: TransactionSource.manual,
        );
        await journal.rebuild();
        final from = DateTime.utc(2026, 10);
        final to = DateTime.utc(2026, 11);
        Future<int> octoberSpending() async {
          final parts = await journal.read();
          final history = await DriftTransactionsRepository(db)
              .ledgerEntries(from: DateTime.utc(2026, 9), to: now);
          return LedgerTotals.of(
            history,
            from: from,
            to: to,
            journal: parts,
          ).spendingMinor;
        }

        final before = await octoberSpending();
        expect(before, kes(2500));
        await LedgerControlsRepository(db)
            .closePeriod('2026-10', totals: {'x': 0}, at: now);
        await (db.update(db.transactions)..where((t) => t.id.equals(spend)))
            .write(const TransactionsCompanion(amountMinor: Value(300000)));
        await journal.sync();
        // Journal balances at the end of October are kept ...
        expect(
          (await journal.balances(at: to))[(BookAccount.money(bank), 'KES')],
          kes(7500),
        );
        // ... but the October totals the app shows (Insights, Plan, Home)
        // now read 3,000.
        expect(await octoberSpending(), before);
      },
    );
  });

  group('B7 correction trail', () {
    test('undoing a correction leaves a record of what was removed', () async {
      final db = openTestDatabase();
      final mpesa = await account(
        db,
        'M-Pesa',
        AccountType.mpesa,
        opened: DateTime.utc(2026, 11),
      );
      final balances = DriftBalancesRepository(db);
      final id = await balances.setBalance(
        mpesa,
        statedMinor: kes(4000),
        differenceMinor: kes(4000),
        at: DateTime.utc(2026, 11, 10),
        currency: 'KES',
      );
      await balances.undoCorrection(id);
      final kept = await db.select(db.deletedTransactions).get();
      expect(
        kept,
        isNotEmpty,
        reason: 'the correction was hard-deleted with no trail or reason',
      );
    });
  });

  group('B8 one-tap cash withdrawal guess', () {
    test('accepting the KES-50-multiple guess must not add money that no '
        'record shows: total money stays as reported', () async {
      final db = openTestDatabase();
      final journal = JournalRepository(db);
      final mpesa = await account(
        db,
        'M-Pesa',
        AccountType.mpesa,
        opened: DateTime.utc(2026, 11),
      );
      final cash = await account(
        db,
        'Cash',
        AccountType.cash,
        opened: DateTime.utc(2026, 11),
        opening: kes(100),
      );
      await sms(
        db,
        mpesa,
        DateTime.utc(2026, 11, 10, 6),
        kes(100),
        balance: kes(5000),
      );
      // KES 1,000 left M-Pesa unrecorded (it could be a missed payment).
      await sms(
        db,
        mpesa,
        DateTime.utc(2026, 11, 12, 6),
        kes(100),
        balance: kes(3900),
      );
      await journal.rebuild();
      Future<int> total() async {
        final b = await journal.balances();
        return (b[(BookAccount.money(mpesa), 'KES')] ?? 0) +
            (b[(BookAccount.money(cash), 'KES')] ?? 0);
      }

      final before = await total();
      expect(before, kes(4000));
      // What "Cash withdrawal" in the gap sheet does (balance_actions.dart
      // addCashWithdrawal): a manual withdrawal out of M-Pesa and into Cash,
      // paired, with no link to the gap or a note that it was a guess.
      final t = DriftTransactionsRepository(db);
      final out = await t.add(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: DateTime.utc(2026, 11, 11, 6),
          amountMinor: kes(1000),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.withdrawal),
          source: TransactionSource.manual,
        ),
      );
      final into = await t.add(
        TransactionsCompanion.insert(
          accountId: cash,
          occurredAt: DateTime.utc(2026, 11, 11, 6),
          amountMinor: kes(1000),
          direction: TransactionDirection.inflow,
          kind: const Value(TransactionKind.withdrawal),
          source: TransactionSource.manual,
        ),
      );
      await t.match(out, into);
      await journal.sync();
      final opening = (await DriftAccountsRepository(
        db,
      ).openings()).singleWhere((o) => o.id == mpesa);
      final check = checkAccount(
        opening,
        await t.ledgerEntries(
          from: DateTime.utc(2026, 11),
          to: DateTime.utc(2026, 12),
        ),
      );
      expect(check.gaps, isEmpty, reason: 'the gap closed');
      expect(
        await total(),
        before,
        reason:
            'one tap on a size-based guess added KES 1,000 of cash that '
            'no record or count shows',
      );
    });
  });
}
