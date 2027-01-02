// Moves between spaces are recorded, and finished after the app stops part
// way (D-29; doc 27, HX-1, HX-2, HX-7, HX-8, HX-12). Made-up data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/space_move_journal.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';

const _shop = 'abc123';

void main() {
  late AppDatabase personal;
  late AppDatabase business;
  late DriftSpaceMoveRepository moves;
  late int mpesa;

  Future<(AppDatabase, bool)> open(String spaceId) async =>
      (spaceId == _shop ? business : personal, false);

  TransactionsCompanion sale({String key = 'QK1|150000|t'}) =>
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: DateTime.utc(2026, 11, 3, 9),
        amountMinor: 150000,
        direction: TransactionDirection.inflow,
        kind: const Value(TransactionKind.received),
        source: TransactionSource.sms,
        counterpartyName: const Value('TEST CUSTOMER'),
        receiptNo: const Value('QK1'),
        dedupeKey: Value(key),
      );

  /// Personal refuses to delete transactions, as if the app stopped after
  /// the copy was written and before the original left.
  Future<void> stopBeforeTheOriginalLeaves() => personal.customStatement(
    'CREATE TEMP TRIGGER stop_delete BEFORE DELETE ON transactions '
    "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
  );

  Future<void> carryOn() =>
      personal.customStatement('DROP TRIGGER IF EXISTS stop_delete');

  Future<List<SpaceMoveRow>> records() =>
      business.select(business.spaceMoves).get();

  Future<int> inPersonal() async =>
      (await personal.select(personal.transactions).get()).length;

  Future<int> inBusiness() async =>
      (await business.select(business.transactions).get()).length;

  setUp(() async {
    personal = AppDatabase(NativeDatabase.memory());
    business = AppDatabase(NativeDatabase.memory());
    await business.becomeSpace(SpaceKind.business);
    moves = DriftSpaceMoveRepository(personal, open);
    mpesa = await personal
        .into(personal.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
            institutionId: const Value('mpesa'),
          ),
        );
  });

  tearDown(() async {
    await personal.close();
    await business.close();
  });

  test('a finished move is recorded where it went, checked', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());

    await moves.move(id, _shop);

    final [record] = await records();
    expect(record.state, 'verified');
    expect(record.kind, MoveKind.switchAway);
    expect(record.sourceSpaceId, personalSpaceId);
    expect(record.sourceTransactionId, id);
    expect(record.amountMinor, 150000);
    expect(record.attempts, 0);
    expect(record.operationId, hasLength(32));
    final moved = await business.select(business.transactions).getSingle();
    expect(record.targetTransactionId, moved.id);
    expect(await inPersonal(), 0);
  });

  group('cut short after the copy', () {
    late int id;

    setUp(() async {
      id = await DriftTransactionsRepository(personal).add(sale());
      await stopBeforeTheOriginalLeaves();
      await expectLater(moves.move(id, _shop), throwsA(anything));
    });

    test('keeps the original and one copy, and says so', () async {
      expect(await inPersonal(), 1, reason: 'nothing lost');
      expect(await inBusiness(), 1);
      final [record] = await records();
      expect(record.state, 'copied');
      expect(record.attempts, 1);
      expect(record.error, contains('stopped'));
    });

    test('the next start finishes it: one copy, the original gone, no '
        'second balance record', () async {
      await carryOn();

      final finished = await SpaceMoveRecovery(open)
          .run([personalSpaceId, _shop]);

      expect(finished, 1);
      expect(await inPersonal(), 0);
      expect(await inBusiness(), 1);
      expect((await records()).single.state, 'verified');
      final kept = await personal.select(personal.balanceRecords).get();
      expect(kept, hasLength(1));
      expect(kept.single.amountMinor, 150000);
    });

    test('moving it again finishes it without a second copy', () async {
      await carryOn();

      await moves.move(id, _shop);

      expect(await inPersonal(), 0);
      expect(await inBusiness(), 1);
      final [record] = await records();
      expect(record.state, 'verified');
    });

    test('a finished start runs again without changing anything', () async {
      await carryOn();
      final recovery = SpaceMoveRecovery(open);
      await recovery.run([personalSpaceId, _shop]);

      expect(await recovery.run([personalSpaceId, _shop]), 0);
      expect(await inBusiness(), 1);
      expect(await records(), hasLength(1));
    });

    test('after five tries it shows as failed, and keeps both', () async {
      final recovery = SpaceMoveRecovery(open);
      for (var i = 0; i < moveAttemptLimit; i++) {
        await recovery.run([personalSpaceId, _shop]);
      }

      final [record] = await records();
      expect(record.state, 'failed');
      expect(record.attempts, moveAttemptLimit);
      expect(await inPersonal(), 1);
      expect(await inBusiness(), 1);
      // Failed moves wait for the person; the next start leaves them.
      await carryOn();
      await recovery.run([personalSpaceId, _shop]);
      expect(await inPersonal(), 1);
    });

    test('an original changed since the copy is never deleted', () async {
      await carryOn();
      await (personal.update(personal.transactions)
            ..where((t) => t.id.equals(id)))
          .write(const TransactionsCompanion(amountMinor: Value(120000)));

      await SpaceMoveRecovery(open).run([personalSpaceId, _shop]);

      expect(await inPersonal(), 1);
      final [record] = await records();
      // D-41 rule change: was 'copied' (tried again up to five times). A
      // changed original cannot come right by trying again: it stops at
      // once for the person, and the copy is left out of totals.
      expect(record.state, 'failed');
      expect(record.error, contains('changed'));
      final copy = await business.select(business.transactions).getSingle();
      expect(copy.hiddenFromTotals, isTrue);
    });
  });

  test('two moves of one payment at once make one copy (HX-12)', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());

    await Future.wait([moves.move(id, _shop), moves.move(id, _shop)]);

    expect(await inBusiness(), 1);
    expect(await inPersonal(), 0);
    expect((await records()).single.state, 'verified');
  });

  test(
    'a payment a reimbursable expense holds stays where it is (HX-7)',
    () async {
      final id = await DriftTransactionsRepository(personal).add(sale());
      await personal.customStatement(
        'INSERT INTO reimbursable_expenses (supplier, spent_on, amount_minor, '
        'currency, created_at, transaction_id) VALUES '
        "('TEST SUPPLIER', 20261103, 150000, 'KES', 0, ?1)",
        [id],
      );

      expect(await heldFromMove(personal, id), 'a reimbursable expense');
      await moves.move(id, _shop);

      expect(await inPersonal(), 1);
      expect(await inBusiness(), 0);
      expect(await records(), isEmpty);
    },
  );

  test('its tags and edit history move with it (HX-8)', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());
    final tag = await personal
        .into(personal.tags)
        .insert(TagsCompanion.insert(name: 'stall'));
    await personal
        .into(personal.transactionTags)
        .insert(TransactionTagsCompanion.insert(transactionId: id, tagId: tag));
    await personal
        .into(personal.transactionVersions)
        .insert(
          TransactionVersionsCompanion.insert(
            transactionId: id,
            before: '{"amount_minor":140000}',
            changedBy: 'person',
            source: 'edit',
            changedAt: DateTime.utc(2026, 11, 4),
          ),
        );

    await moves.move(id, _shop);

    final moved = await business.select(business.transactions).getSingle();
    final tags = await business
        .customSelect(
          'SELECT t.name FROM transaction_tags x JOIN tags t ON t.id = '
          'x.tag_id WHERE x.transaction_id = ?1',
          variables: [Variable.withInt(moved.id)],
        )
        .map((r) => r.read<String>('name'))
        .get();
    expect(tags, ['stall']);
    final [version] = await business.select(business.transactionVersions).get();
    expect(version.transactionId, moved.id);
    expect(version.before, '{"amount_minor":140000}');
  });
}
