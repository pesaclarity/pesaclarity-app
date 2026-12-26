// Phase D, D5 (DB-25), version 102: each typed savings balance that shows
// something the records do not becomes a reconciliation item, resolved by
// the evidence or the person, or open while nobody has said whether a rise
// was interest. The interest and correction entries still carry the
// postings, so no figure moves: the expected difference is none.
// Synthetic data.
//
// 10,000 a month is paid into a Chumz account from M-Pesa (Aug to Oct).
// The person types 30,000 on 1 Nov (the first balance, as the records
// say), 30,150 on 20 Nov saying the 150 is interest, and 30,250 on 30 Nov
// saying nothing about the 100 more.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_links.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'old_schema.dart';

final _first = DateTime.utc(2026, 11, 1, 6);
final _second = DateTime.utc(2026, 11, 20, 6);
final _third = DateTime.utc(2026, 11, 30, 6);

/// The account, with the three balances typed.
Future<int> _seed(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026, 8),
          institutionId: const Value('mpesa'),
        ),
      );
  await DriftTransactionsRepository(db).addNew([
    for (final month in [8, 9, 10])
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: DateTime.utc(2026, month, 26, 6),
        amountMinor: 1000000,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        source: TransactionSource.sms,
        counterpartyKind: const Value(PayeeIdentifierKind.paybill),
        counterpartyValue: const Value('NABO CAPITAL LTD C2B#CH12345'),
        counterpartyName: const Value('NABO CAPITAL LTD C2B'),
        receiptNo: Value('TKX000000$month'),
        dedupeKey: Value('TKX000000$month|1000000'),
      ),
  ]);
  final savings = DriftSavingsRepository(db);
  try {
    final account = (await savings.add(
      chumz,
      at: DateTime.utc(2026, 11),
    )).accountId;
    final pocket = (await savings.account(account))!.pockets.single.id;
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3000000},
      at: _first,
    );
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3015000},
      at: _second,
      gapIsInterest: true,
    );
    await savings.updateBalances(
      account,
      balanceByPocket: {pocket: 3025000},
      at: _third,
    );
    return account;
  } finally {
    await savings.dispose();
  }
}

/// What an item says, without its id and times of writing.
typedef _Item = (
  int? from,
  int to,
  int amount,
  String status,
  String? resolution,
  String? by,
);

Future<List<_Item>> _items(AppDatabase db, int account) async => [
  for (final r in await savingsItemsOf(db, account))
    (
      r.fromAt?.millisecondsSinceEpoch,
      r.toAt.millisecondsSinceEpoch,
      r.amountMinor,
      r.status,
      r.resolution,
      r.resolvedBy,
    ),
];

/// November's income, the journal's balances and the savings entries:
/// what the step must leave as they were.
Future<Object> _figures(AppDatabase db) async {
  final journal = JournalRepository(db);
  await journal.sync();
  final entries = await DriftTransactionsRepository(db)
      .ledgerEntries(from: DateTime.utc(2026), to: DateTime.utc(2027));
  final november = YearMonth(2026, 11);
  final income = LedgerTotals.of(
    entries,
    from: november.startInstant,
    to: november.endInstant,
    currency: 'KES',
    journal: await journal.read(),
  ).incomeMinor;
  final derived = await db
      .customSelect(
        'SELECT e.kind AS k, t.amount_minor AS a FROM savings_entries e '
        'JOIN transactions t ON t.id = e.transaction_id ORDER BY t.id',
      )
      .get();
  return (
    income,
    {
      for (final MapEntry(:key, :value) in (await journal.balances()).entries)
        '${key.$1.key}/${key.$2}': value,
    }.toString(),
    [for (final r in derived) '${r.read<String>('k')} ${r.read<int>('a')}']
        .join(', '),
  );
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final expected = <_Item>[
    // The 150 the person said was interest.
    (
      _first.millisecondsSinceEpoch,
      _second.millisecondsSinceEpoch,
      15000,
      'resolved',
      'interest',
      'person',
    ),
    // The 100 nobody has explained: open, never income.
    (
      _second.millisecondsSinceEpoch,
      _third.millisecondsSinceEpoch,
      10000,
      'open',
      null,
      null,
    ),
  ];

  group('kept in step with the balances', () {
    late AppDatabase db;
    late int account;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      account = await _seed(db);
    });
    tearDown(() => db.close());

    test('one item per gap: 150 interest by the person, 100 open', () async {
      expect(await _items(db, account), expected);
      final (income, _, derived) = await _figures(db) as (int, String, String);
      // Only the confirmed 150 is income; the 100 stays a correction.
      expect(income, 15000);
      expect(derived, endsWith('interest 15000, correction 10000'));
    });

    test('No resolves the 100 as a correction by the person; Yes as '
        'interest', () async {
      final savings = DriftSavingsRepository(db);
      addTearDown(savings.dispose);
      await savings.confirmGap(account, _third, false);
      expect((await _items(db, account)).last, (
        _second.millisecondsSinceEpoch,
        _third.millisecondsSinceEpoch,
        10000,
        'resolved',
        'correction',
        'person',
      ));
      await savings.confirmGap(account, _third, true);
      expect((await _items(db, account)).last.$5, 'interest');
    });

    test(
      'a balance taken back leaves its item dismissed, never deleted',
      () async {
        final savings = DriftSavingsRepository(db);
        addTearDown(savings.dispose);
        await savings.undoUpdate(account, _third);
        final items = await _items(db, account);
        expect(items, hasLength(2));
        expect(items.first, expected.first);
        expect(items.last.$4, 'dismissed');
        expect(items.last.$3, 10000);
      },
    );
  });

  group('the version 102 step', () {
    late Directory dir;
    late File file;
    late int account;
    late Object before;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('v102_d5');
      file = File('${dir.path}/space.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      account = await _seed(db);
      before = await _figures(db);
      // As version 101 left it: no items.
      await takeBack(db, 101);
      await db.close();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a version-101 file gets the items; every figure is as before '
        '(expected difference: none)', () async {
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await _items(db, account), expected);
      expect(await _figures(db), before);
    });

    test('running the step again changes nothing (idempotent)', () async {
      var db = AppDatabase(NativeDatabase(file));
      final first = await db.select(db.reconciliationItems).get();
      await db.customStatement('PRAGMA user_version = 101');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await db.select(db.reconciliationItems).get(), first);
      expect(await _figures(db), before);
    });

    test('a step that fails part way leaves the file at version 101; a run '
        'after succeeds', () async {
      final s = raw.sqlite3.open(file.path);
      s.execute(
        'CREATE TRIGGER fail_once BEFORE INSERT ON reconciliation_items '
        "BEGIN SELECT RAISE(ABORT, 'injected'); END",
      );
      s.close();
      final db = AppDatabase(NativeDatabase(file));
      await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
      await db.close();
      final check = raw.sqlite3.open(file.path);
      expect(check.select('PRAGMA user_version').first.values.first, 101);
      expect(check.select('SELECT id FROM reconciliation_items'), isEmpty);
      // D4's tables went back with it: the whole step is one transaction.
      expect(
        check.select("SELECT name FROM sqlite_master WHERE name = 'own_rates'"),
        isEmpty,
      );
      check.execute('DROP TRIGGER fail_once');
      check.close();
      final retried = AppDatabase(NativeDatabase(file));
      addTearDown(retried.close);
      expect(await _items(retried, account), expected);
      expect(await _figures(retried), before);
    });
  });
}
