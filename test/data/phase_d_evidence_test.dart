// Phase D, D1 (DB-41, A13, C1), version 103: one evidence record of what
// keeps a message, a statement line or a pair from coming back. The five
// tables it folds (set-aside messages, moved transactions, tombstones,
// Recently deleted and declined transfers) stay and are still written;
// triggers keep `evidence` in step and the readers read it. Nothing moves:
// the expected difference is none. Synthetic messages only.
//
// M-Pesa sends 700 to a KCB paybill on 4 Nov (moved to the shop the way
// moves once went, by its key), 12,000 on 5 Nov (moved to the shop) and
// 1,000 on 6 Nov (deleted). 2,500 typed by hand leaves the bank and lands
// in M-Pesa on 7 Nov; the person matched the two, then unmatched them.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_capture_providers.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:ujumbe/ujumbe.dart';

import '../helpers/sms_samples.dart';
import '../helpers/spaces_harness.dart';
import '../helpers/test_app.dart';
import 'old_schema.dart';

final _mpesa = [institutionCatalogue.singleWhere((i) => i.id == 'mpesa')];

final _moved = mpesaSms(
  'TJA0000020 Confirmed. Ksh12,000.00 sent to KCB Money Transfer for '
  'account 1234567890 on 5/11/26 at 7:45 PM New M-PESA balance is '
  'Ksh3,000.00. Transaction cost, Ksh50.00.',
  DateTime.utc(2026, 11, 5, 16, 45, 10),
);

final _deleted = mpesaSms(
  'TJA0000021 Confirmed. Ksh1,000.00 sent to KCB Money Transfer for '
  'account 1234567890 on 6/11/26 at 8:00 PM New M-PESA balance is '
  'Ksh2,000.00. Transaction cost, Ksh0.00.',
  DateTime.utc(2026, 11, 6, 17, 0, 10),
);

/// Moved before decision 0027, when a move was remembered by its dedupe
/// key alone (`moved_transactions`).
final _movedLongAgo = mpesaSms(
  'TJA0000022 Confirmed. Ksh700.00 sent to KCB Money Transfer for '
  'account 1234567890 on 4/11/26 at 9:00 AM New M-PESA balance is '
  'Ksh15,050.00. Transaction cost, Ksh0.00.',
  DateTime.utc(2026, 11, 4, 6, 0, 10),
);

final _messages = <SmsMessage>[_movedLongAgo, _moved, _deleted];

/// The evidence, without ids.
Future<List<String>> _evidence(AppDatabase db) async => [
  for (final r
      in await db
          .customSelect(
            'SELECT kind, key, transaction_id, pair_transaction_id, '
            'account_id, message_hash, twin_message_hash, dedupe_key, '
            'receipt_no, amount_minor, direction, transaction_kind, '
            'occurred_at, space_id, snapshot_json IS NOT NULL AS kept, '
            'recorded_at FROM evidence ORDER BY key',
          )
          .get())
    r.data.values.join(' '),
];

Future<List<String>> _rows(AppDatabase db) async => [
  for (final t in await (db.select(
    db.transactions,
  )..orderBy([(t) => OrderingTerm.asc(t.id)])).get())
    '${t.id} ${t.accountId} ${t.amountMinor} ${t.direction.name} '
        '${t.transferPairId}',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  late File file;
  late AppDatabase shop;
  late int out;
  late int into;

  ProviderContainer spaces(AppDatabase personal) => twoSpaces(
    personal: personal,
    other: shop,
    clock: () => DateTime.utc(2026, 11, 20),
  );

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('v103_d1');
    file = File('${dir.path}/personal.sqlite');
    shop = openTestDatabase();
    await shop.becomeSpace(SpaceKind.business);
    final personal = AppDatabase(NativeDatabase(file));
    final container = spaces(personal);
    await container.read(smsIngestorProvider).ingest(_messages, _mpesa);
    final read = await (personal.select(
      personal.transactions,
    )..orderBy([(t) => OrderingTerm.asc(t.occurredAt)])).get();
    expect(read, hasLength(3));
    // The oldest went to the shop the way moves once went: gone from here,
    // remembered by its key.
    final longAgo = read.first;
    await personal.customStatement(
      'INSERT INTO moved_transactions (account_id, dedupe_key, space_id) '
      "VALUES (?, ?, 'shop1')",
      [longAgo.accountId, longAgo.dedupeKey],
    );
    await personal.customStatement('DELETE FROM transactions WHERE id = ?', [
      longAgo.id,
    ]);
    read.removeAt(0);
    await DriftSpaceMoveRepository(
      personal,
      (id) async => (shop, false),
    ).move(read.first.id, 'shop1');
    final transactions = DriftTransactionsRepository(personal);
    await TransactionEdits(personal, transactions).delete(read.last.id);
    final mpesa = read.last.accountId;
    final bank = await personal
        .into(personal.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Example Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    Future<int> typed(int account, TransactionDirection way) => personal
        .into(personal.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 11, 7, 9),
            amountMinor: 250000,
            direction: way,
            source: TransactionSource.manual,
          ),
        );
    out = await typed(bank, TransactionDirection.outflow);
    into = await typed(mpesa, TransactionDirection.inflow);
    await transactions.match(out, into);
    await transactions.unmatch(out);
    container.dispose();
    await personal.close();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the evidence holds what each of the five tables keeps', () async {
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final kinds = [for (final r in await db.select(db.evidence).get()) r.kind]
      ..sort();
    expect(kinds, [
      'declined_pair',
      'deleted',
      'moved',
      'set_aside',
      'tombstone',
    ]);
    expect(await DriftTransactionsRepository(db).declinedTransfers(), {
      TransferPair(out, into),
    });
  });

  test('deleted, moved and declined never come back on a rescan, across '
      'the version 103 step (expected difference: none)', () async {
    var db = AppDatabase(NativeDatabase(file));
    final before = await _evidence(db);
    final rows = await _rows(db);
    // As version 102 left it: no evidence table.
    await takeBack(db, 102);
    await db.close();
    final s = raw.sqlite3.open(file.path);
    expect(
      s.select("SELECT name FROM sqlite_master WHERE name = 'evidence'"),
      isEmpty,
    );
    s.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await _evidence(db), before);
    final container = spaces(db);
    final summary = await container
        .read(smsIngestorProvider)
        .ingest(_messages, _mpesa, again: true);
    expect(summary.added, 0);
    await DriftTransactionsRepository(db).pairOwnTransfers(
      from: DateTime.utc(2026, 11),
      to: DateTime.utc(2026, 12),
    );
    expect(await _rows(db), rows);
    expect(await _evidence(db), before);
  });

  test('running the step again changes nothing (idempotent)', () async {
    var db = AppDatabase(NativeDatabase(file));
    final first = await db.select(db.evidence).get();
    await db.customStatement('PRAGMA user_version = 102');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await db.select(db.evidence).get(), first);
  });

  test('a step that fails part way leaves the file at version 102; a run '
      'after succeeds', () async {
    var db = AppDatabase(NativeDatabase(file));
    // A debt with a stated balance: the step copies it after the evidence,
    // where the failure is injected.
    final debts = DriftDebtsRepository(db);
    final loan = await debts.add(
      DebtsCompanion.insert(
        lender: 'Example lender',
        type: DebtType.bankLoan,
        startingBalanceMinor: 100000,
      ),
    );
    await debts.confirmBalance(loan, 50000, DateTime.utc(2026, 11, 10));
    final before = await _evidence(db);
    await takeBack(db, 102);
    await db.close();
    final s = raw.sqlite3.open(file.path);
    s.execute(
      'CREATE TRIGGER fail_once BEFORE INSERT ON balance_observations '
      "BEGIN SELECT RAISE(ABORT, 'injected'); END",
    );
    s.close();
    final failed = AppDatabase(NativeDatabase(file));
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();
    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 102);
    expect(
      check.select("SELECT name FROM sqlite_master WHERE name = 'evidence'"),
      isEmpty,
    );
    check
      ..execute('DROP TRIGGER fail_once')
      ..close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await _evidence(db), before);
  });
}
