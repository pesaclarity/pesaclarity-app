// Phase D, D6 (DB-31), version 102: withholding the earlier app posted as
// a tax expense moves to the Withholding tax credit by a dated correction
// in the open month (owner decision, 23 Dec 2026): a closed or filed month
// is never written into, and nothing is deleted or edited. After it every
// withholding follows one rule; the marker that kept old ones on Tax is
// read no more. Figures worked out by hand. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/data/repositories/withholding_history.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'old_schema.dart';

const _tax = 'tax';
const _wht = 'withholdingTaxCredit';
const _owed = 'owedToYou';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('v102_d6');
    file = File('${dir.path}/space.sqlite');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the posting accounts are the ones the books use', () {
    expect(BookAccount.tax.key, _tax);
    expect(
      const BookAccount.fixed(BookAccountKind.withholdingTaxCredit).key,
      _wht,
    );
    expect(BookAccount.owedToYou.key, _owed);
  });

  /// A version-101 business file: a bank account, and withholding of
  /// [legacy] on 15 October posted as the earlier app did (Dr Tax, Cr Owed
  /// to you), with October closed. With [credit], withholding on 20
  /// November already posted under DB-31's rule (Dr credit).
  Future<void> version101({required int legacy, int? credit}) async {
    final db = AppDatabase(NativeDatabase(file));
    await db.becomeSpace(SpaceKind.business);
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    await JournalRepository(db).sync();
    Future<void> withheld(DateTime at, int minor, String debit) async {
      final id = await db
          .into(db.withheldTaxes)
          .insert(
            WithheldTaxesCompanion.insert(
              person: 'Sample Traders',
              amountMinor: minor,
              at: at,
            ),
          );
      final entry = await db
          .into(db.journalEntries)
          .insert(
            JournalEntriesCompanion.insert(
              occurredAt: at,
              sourceKind: JournalSource.withheld,
              sourceId: id,
              memo: Value('withheld/$id/withheld/KES'),
              recordedAt: at,
            ),
          );
      for (final (account, amount) in [(debit, minor), (_owed, -minor)]) {
        await db
            .into(db.postings)
            .insert(
              PostingsCompanion.insert(
                entryId: entry,
                account: account,
                amountMinor: amount,
                currency: 'KES',
              ),
            );
      }
    }

    await withheld(DateTime.utc(2026, 10, 15, 9), legacy, _tax);
    if (credit != null) {
      await withheld(DateTime.utc(2026, 11, 20, 9), credit, _wht);
    }
    await db
        .into(db.periodCloses)
        .insert(
          PeriodClosesCompanion.insert(
            period: '2026-10',
            closedAt: DateTime.utc(2026, 11, 2),
            snapshotJson: '{}',
          ),
        );
    await takeBack(db, 101);
    await db.close();
  }

  /// Every posting, by local month and account, summed.
  Future<Map<String, int>> byMonth(AppDatabase db) async {
    final j = db.journalEntries;
    final p = db.postings;
    final out = <String, int>{};
    for (final row in await db.select(p).join([
      innerJoin(j, j.id.equalsExp(p.entryId)),
    ]).get()) {
      final month = CalendarDate.local(row.readTable(j).occurredAt).yearMonth;
      final posting = row.readTable(p);
      final key = '${month.key} ${posting.account}';
      out[key] = (out[key] ?? 0) + posting.amountMinor;
    }
    return out..removeWhere((_, v) => v == 0);
  }

  Future<int> lifetime(AppDatabase db, String account) async =>
      (await (db.select(
        db.postings,
      )..where((p) => p.account.equals(account))).get()).fold<int>(
        0,
        (s, p) => s + p.amountMinor,
      );

  final open = CalendarDate.local(DateTime.now()).yearMonth.key;
  final october = CalendarDate(2026, 10, 1).yearMonth.key;

  test('11,500 withheld in a closed October: October unchanged, a correction '
      'of 11,500 in the open month, Tax expense 0 and the credit 11,500 '
      'for good', () async {
    await version101(legacy: 1150000);
    final before = await (() async {
      final db = AppDatabase(NativeDatabase(file));
      try {
        return await byMonth(db);
      } finally {
        await db.close();
      }
    })();
    // Opening the file runs version 102's step.
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final after = await byMonth(db);
    // October reads as it was closed.
    expect(
      {
        for (final e in after.entries)
          if (e.key.startsWith('$october ')) e.key: e.value,
      },
      {
        for (final e in before.entries)
          if (e.key.startsWith('$october ')) e.key: e.value,
      },
    );
    expect(after['$october $_tax'], 1150000);
    // The open month carries the correction, and only it: Tax -11,500,
    // the credit +11,500, Owed to you back where it was.
    expect(
      {
        for (final e in after.entries)
          if (e.key.startsWith('$open ')) e.key: e.value,
      },
      {'$open $_tax': -1150000, '$open $_wht': 1150000},
    );
    expect(await lifetime(db, _tax), 0);
    expect(await lifetime(db, _wht), 1150000);
    expect(await lifetime(db, _owed), -1150000);
    // Both entries name DB-31 and the day the withholding was first posted.
    final corrections = await (db.select(
      db.journalEntries,
    )..where((j) => j.reason.like('DB-31%'))).get();
    expect(corrections, hasLength(2));
    expect(
      corrections.map((c) => c.reason),
      everyElement(contains('2026-10-15')),
    );
    expect(
      corrections.map((c) => CalendarDate.local(c.occurredAt).yearMonth.key),
      everyElement(open),
    );

    // The journal keeps what the step posted: the one rule now asks for
    // exactly that entry, so nothing more is posted or reversed.
    final journal = JournalRepository(db);
    final entriesBefore = (await db.select(db.journalEntries).get()).length;
    await journal.sync();
    expect((await db.select(db.journalEntries).get()).length, entriesBefore);
    expect(await journal.unbalanced(), isEmpty);
    expect(await DriftTaxRepository(db).bookEntries(), hasLength(1));

    // What clients withheld still counts once: 11,500 in October, nothing
    // in the open month, 11,500 for good.
    final books = Books.of(
      const [],
      accounts: const [],
      categories: const {},
      journal: await journal.entries(live: true),
    );
    int withheld(CalendarDate from, CalendarDate to) => taxFigures(
      books,
      from: from.startInstant,
      to: to.startInstant,
      currency: 'KES',
    ).withheldMinor;
    final openMonth = CalendarDate.local(DateTime.now()).yearMonth;
    expect(
      withheld(CalendarDate(2026, 10, 1), CalendarDate(2026, 11, 1)),
      1150000,
    );
    expect(withheld(openMonth.firstDay, openMonth.next.firstDay), 0);
    expect(
      withheld(CalendarDate(2000, 1, 1), CalendarDate(2100, 1, 1)),
      1150000,
    );
  });

  test('withholding already posted as a credit is left as it is', () async {
    await version101(legacy: 300000, credit: 200000);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await lifetime(db, _tax), 0);
    expect(await lifetime(db, _wht), 500000);
    // Only the October withholding was reversed.
    final reversed = await (db.select(
      db.journalEntries,
    )..where((j) => j.reverses.isNotNull())).get();
    expect(reversed, hasLength(1));
    final november = await (db.select(
      db.journalEntries,
    )..where((j) => j.memo.equals('withheld/2/withheld/KES'))).get();
    expect(november, hasLength(1));
  });

  test('running it again adds nothing (idempotent)', () async {
    await version101(legacy: 1150000);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final count = (await db.select(db.journalEntries).get()).length;
    expect(await moveLegacyWithholdingToCredit(db), 0);
    expect((await db.select(db.journalEntries).get()).length, count);
    // The whole step again, from version 101.
    await takeBack(db, 101);
    await db.close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    expect((await again.select(again.journalEntries).get()).length, count);
    expect(await lifetime(again, _tax), 0);
  });

  test('a step that fails leaves the file at version 101, unchanged; a run '
      'after succeeds', () async {
    await version101(legacy: 1150000);
    // The second write of the step is refused, after the first was made.
    final s = raw.sqlite3.open(file.path);
    s.execute(
      'CREATE TRIGGER fail_once BEFORE INSERT ON postings WHEN NEW.account '
      "= '$_wht' BEGIN SELECT RAISE(ABORT, 'injected'); END",
    );
    final rowsBefore = s.select('SELECT count(*) AS n FROM journal_entries');
    s.close();
    final db = AppDatabase(NativeDatabase(file));
    await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
    await db.close();
    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 101);
    expect(
      check.select('SELECT count(*) AS n FROM journal_entries').first['n'],
      rowsBefore.first['n'],
    );
    check.execute('DROP TRIGGER fail_once');
    check.close();
    final retried = AppDatabase(NativeDatabase(file));
    addTearDown(retried.close);
    expect(await lifetime(retried, _tax), 0);
    expect(await lifetime(retried, _wht), 1150000);
    final v = await retried.customSelect('PRAGMA user_version').getSingle();
    // The retry runs every later step too (version 103: D2).
    expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
  });

  test('the correction lands in the first open month when this month is '
      'closed too', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.becomeSpace(SpaceKind.business);
    final id = await db
        .into(db.withheldTaxes)
        .insert(
          WithheldTaxesCompanion.insert(
            person: 'Sample Traders',
            amountMinor: 50000,
            at: DateTime.utc(2026, 10, 15, 9),
          ),
        );
    final entry = await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            occurredAt: DateTime.utc(2026, 10, 15, 9),
            sourceKind: JournalSource.withheld,
            sourceId: id,
            memo: Value('withheld/$id/withheld/KES'),
            recordedAt: DateTime.utc(2026, 10, 15, 9),
          ),
        );
    for (final (a, m) in [(_tax, 50000), (_owed, -50000)]) {
      await db
          .into(db.postings)
          .insert(
            PostingsCompanion.insert(
              entryId: entry,
              account: a,
              amountMinor: m,
              currency: 'KES',
            ),
          );
    }
    for (final period in ['2026-10', '2026-11', '2026-12']) {
      await db
          .into(db.periodCloses)
          .insert(
            PeriodClosesCompanion.insert(
              period: period,
              closedAt: DateTime.utc(2026, 12, 2),
              snapshotJson: '{}',
            ),
          );
    }
    expect(
      await moveLegacyWithholdingToCredit(
        db,
        now: DateTime.utc(2026, 12, 23, 9),
      ),
      1,
    );
    final written = await (db.select(
      db.journalEntries,
    )..where((j) => j.reason.like('DB-31%'))).get();
    expect(written.map((w) => CalendarDate.local(w.occurredAt)), [
      CalendarDate(2027, 1, 1),
      CalendarDate(2027, 1, 1),
    ]);
  });
}
