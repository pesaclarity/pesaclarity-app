// Version 86 (doc 15 §A.6, approved by the owner 2026-12-15): auditable
// tax obligation amendments. A kept obligation is never rewritten; each
// amendment is a row with who, when, why and the figures before and after,
// and the figure owed is the original plus its amendments. Synthetic data:
// Turnover Tax of KES 3,000.00 for September 2026, a KRA payment of
// KES 9,000.00.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// Takes a current file back to version 85.
const v86Downgrades = ['DROP TABLE IF EXISTS tax_obligation_amendments'];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 11, 20);

  Future<int> kraPayment(AppDatabase db) async {
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 11, 18, 9),
            amountMinor: 900000,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
            counterpartyName: const Value('KRA'),
          ),
        );
  }

  Future<int> september(TaxObligationsRepository repo) => repo.record(
    kind: ObligationKind.tot,
    period: '2026-09',
    dueOn: CalendarDate(2026, 10, 20),
    amountMinor: 300000,
    packVersion: '3',
    at: at,
  );

  Future<Map<String, Object?>> row(AppDatabase db, int id) async =>
      (await db
              .customSelect(
                'SELECT * FROM tax_obligations WHERE id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data;

  test(
    'a version-85 file upgrades with balances and obligations unchanged',
    () async {
      final dir = Directory.systemTemp.createTempSync('v86');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/old.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      await kraPayment(db);
      final id = await september(TaxObligationsRepository(db));
      for (final s in v86Downgrades) {
        await db.customStatement(s);
      }
      final balances = (await UpgradeFigures.read(db)).balances;
      final before = await row(db, id);
      await db.customStatement('PRAGMA user_version = 85');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect((await UpgradeFigures.read(db)).balances, balances);
      expect(await row(db, id), before);
      final repo = TaxObligationsRepository(db);
      expect(await repo.history(id), isEmpty);
      expect((await repo.effectiveByObligation())[id], 300000);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    },
  );

  group('amendments', () {
    late AppDatabase db;
    late TaxObligationsRepository repo;
    late int payment;
    late int id;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      repo = TaxObligationsRepository(db);
      payment = await kraPayment(db);
      id = await september(repo);
    });
    tearDown(() => db.close());

    test('a chain of amendments leaves the original untouched', () async {
      final original = await row(db, id);
      final first = await repo.amend(
        id,
        amountMinor: 350000,
        packVersion: '3',
        reason: 'A sale left out of September',
        by: 'Sample owner',
        at: DateTime.utc(2026, 11, 21),
      );
      final second = await repo.amend(
        id,
        amountMinor: 320000,
        packVersion: '4',
        reason: 'A refund in September',
        by: 'Sample owner',
        at: DateTime.utc(2026, 11, 22),
      );
      expect(await row(db, id), original);
      final chain = await repo.history(id);
      expect([for (final a in chain) a.id], [first, second]);
      expect([for (final a in chain) a.previousMinor], [300000, 350000]);
      expect([for (final a in chain) a.amountMinor], [350000, 320000]);
      expect([for (final a in chain) a.supersedesId], [null, first]);
      expect(chain.last.reason, 'A refund in September');
      expect(chain.last.amendedBy, 'Sample owner');
      expect(chain.last.amendedAt.toUtc(), DateTime.utc(2026, 11, 22));
      expect((await repo.effectiveByObligation())[id], 320000);
      expect((await repo.open()).single.leftMinor, 320000);
      // A newer pack still never rewrites the kept period.
      final again = await repo.record(
        kind: ObligationKind.tot,
        period: '2026-09',
        dueOn: CalendarDate(2026, 10, 20),
        amountMinor: 999900,
        packVersion: '5',
        at: at,
      );
      expect(again, id);
      expect(await row(db, id), original);
    });

    test(
      'a reason is required, and a filed one names the amended return',
      () async {
        expect(
          () => repo.amend(
            id,
            amountMinor: 1,
            packVersion: '3',
            reason: '  ',
            by: 'Sample owner',
            at: at,
          ),
          throwsArgumentError,
        );
        await repo.markFiled(id, at);
        expect(
          () => repo.amend(
            id,
            amountMinor: 1,
            packVersion: '3',
            reason: 'Corrected',
            by: 'Sample owner',
            at: at,
          ),
          throwsStateError,
        );
        await repo.amend(
          id,
          amountMinor: 250000,
          packVersion: '3',
          reason: 'Corrected',
          by: 'Sample owner',
          at: at,
          amendedReturn: 'TOT September 2026, amended',
        );
        expect(
          (await repo.history(id)).single.reason,
          'Corrected (amended return TOT September 2026, amended)',
        );
      },
    );

    test('allocations past an amended-down figure become credit', () async {
      await repo.allocate(payment, paymentMinor: 900000, parts: {id: 300000});
      await repo.amend(
        id,
        amountMinor: 200000,
        packVersion: '3',
        reason: 'Over-counted sales',
        by: 'Sample owner',
        at: at,
      );
      expect((await repo.allocatedByObligation())[id], 300000);
      expect(await repo.excessByObligation(), {id: 100000});
      expect(await repo.open(), isEmpty);
    });
  });
}
