// Audits B1 and B13: open gaps are separate items, and a gap's answer
// belongs to its item, not to a time window. The B1 tests are the audit
// repros, unchanged. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/period_close.dart';

import '../helpers/test_app.dart';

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

  group('B13 a gap answer belongs to its item', () {
    LedgerEntry entry(int id, int accountId, DateTime at, int balance) =>
        LedgerEntry(
          id: id,
          accountId: accountId,
          occurredAt: at,
          amountMinor: kes(100),
          direction: TransactionDirection.outflow,
          kind: TransactionKind.till,
          balanceAfterMinor: balance,
        );

    BalanceGap gap(int accountId, LedgerEntry from, LedgerEntry to) =>
        BalanceGap(
          accountId: accountId,
          from: from,
          to: to,
          expectedMinor: kes(9800),
          reportedMinor: kes(14800),
          between: [to],
          hints: const [GapHint(GapCause.missed)],
        );

    test('a message found later inside the window keeps the answer', () async {
      final db = openTestDatabase();
      final controls = LedgerControlsRepository(db);
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 9),
      );
      final a = DateTime.utc(2026, 9, 5, 9);
      final b = DateTime.utc(2026, 9, 20, 9);
      final c = DateTime.utc(2026, 10, 1, 9);
      final first = await sms(db, bank, a, kes(100), balance: kes(9900));
      final last = await sms(db, bank, c, kes(100), balance: kes(14800));
      final wide = gap(
        bank,
        entry(first, bank, a, kes(9900)),
        entry(last, bank, c, kes(14800)),
      );
      await controls.keepException(
        wide,
        currency: 'KES',
        choice: ExceptionChoice.stillWaiting,
        reason: 'Waiting for the statement',
        at: c,
      );
      // A statement line read later starts a narrower window, same item.
      final found = await sms(db, bank, b, kes(100), balance: kes(9800));
      final narrow = gap(
        bank,
        entry(found, bank, b, kes(9800)),
        entry(last, bank, c, kes(14800)),
      );
      final kept = await controls.exceptionFor(narrow);
      expect(kept?.reason, 'Waiting for the statement');

      await controls.keepException(
        narrow,
        currency: 'KES',
        choice: ExceptionChoice.ignored,
        reason: 'Bank interest, not worth chasing',
        at: c,
      );
      final all = await controls.exceptions();
      expect(all, hasLength(1), reason: 'one item, one answer');
      expect(all.single.checkpointId, last);
      expect(all.single.periodStart.isAtSameMomentAs(b), isTrue);
      expect(all.single.status, 'written_off');
    });

    test('a gap the person ignored is not open; one waiting is', () async {
      final db = openTestDatabase();
      final journal = JournalRepository(db);
      final controls = LedgerControlsRepository(db);
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 9),
      );
      final a = DateTime.utc(2026, 9, 5, 9);
      final c = DateTime.utc(2026, 10, 1, 9);
      final first = await sms(db, bank, a, kes(100), balance: kes(9900));
      final last = await sms(db, bank, c, kes(100), balance: kes(14800));
      await journal.rebuild();
      final items = await journal.openItems();
      expect(items, hasLength(1));
      expect(items.single.checkpointId, last);
      expect(items.single.gapMinor, kes(5000));

      final g = gap(
        bank,
        entry(first, bank, a, kes(9900)),
        entry(last, bank, c, kes(14800)),
      );
      await controls.keepException(
        g,
        currency: 'KES',
        choice: ExceptionChoice.stillWaiting,
        reason: 'Waiting for the statement',
        at: c,
      );
      expect(await journal.openGaps(), {bank: kes(5000)});

      await controls.keepException(
        g,
        currency: 'KES',
        choice: ExceptionChoice.ignored,
        reason: 'Bank interest, not worth chasing',
        at: c,
      );
      expect(await journal.openItems(), isEmpty);
      expect(await journal.openGaps(), isEmpty);
      // Ignoring hides the item; the journal keeps it as it was.
      final diffs = (await journal.entries(live: true))
          .where((e) => e.source == JournalSource.balanceDifference)
          .toList();
      expect(diffs, hasLength(1));
    });

    test('an answer kept before items had one still counts', () async {
      final db = openTestDatabase();
      final controls = LedgerControlsRepository(db);
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 9),
      );
      final a = DateTime.utc(2026, 9, 5, 9);
      final c = DateTime.utc(2026, 10, 1, 9);
      final first = await sms(db, bank, a, kes(100), balance: kes(9900));
      final last = await sms(db, bank, c, kes(100), balance: kes(14800));
      await db
          .into(db.reconciliationExceptions)
          .insert(
            ReconciliationExceptionsCompanion.insert(
              accountId: bank,
              foundAt: c,
              periodStart: a,
              periodEnd: c,
              expectedMinor: kes(9800),
              actualMinor: kes(14800),
              gapMinor: kes(5000),
              currency: 'KES',
              reason: const Value('Waiting for the statement'),
            ),
          );
      final g = gap(
        bank,
        entry(first, bank, a, kes(9900)),
        entry(last, bank, c, kes(14800)),
      );
      expect(
        (await controls.exceptionFor(g))?.reason,
        'Waiting for the statement',
      );
      await controls.keepException(
        g,
        currency: 'KES',
        choice: ExceptionChoice.ignored,
        reason: 'Bank interest',
        at: c,
      );
      final all = await controls.exceptions();
      expect(all, hasLength(1));
      expect(all.single.checkpointId, last);
    });
  });
}
