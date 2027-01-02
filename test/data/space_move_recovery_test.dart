// A move between spaces cut short at every stage, and the copy or the
// original changed or deleted before it is finished (D-41; doc 29, MV-1 to
// MV-8). Nothing is removed on a doubt: the original stays and counts, a
// copy still there is left out of totals, and the person settles it. Made-up
// data only.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/space_move_journal.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/spaces/move_outcome.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/spaces/application/move_note.dart';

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

  Future<void> stopBeforeTheOriginalLeaves() => personal.customStatement(
    'CREATE TEMP TRIGGER stop_delete BEFORE DELETE ON transactions '
    "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
  );

  Future<void> carryOn() =>
      personal.customStatement('DROP TRIGGER IF EXISTS stop_delete');

  Future<SpaceMoveRow> record() =>
      business.select(business.spaceMoves).getSingle();

  Future<List<TransactionRecord>> inPersonal() =>
      personal.select(personal.transactions).get();

  Future<List<TransactionRecord>> inBusiness() =>
      business.select(business.transactions).get();

  /// What counts: rows not left out of totals, in both spaces.
  Future<int> counted() async => [
    ...await inPersonal(),
    ...await inBusiness(),
  ].where((t) => !t.hiddenFromTotals).length;

  Future<int> recover() =>
      SpaceMoveRecovery(open).run([personalSpaceId, _shop]);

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

  test('a move keeps what the original and its copy held (MV-2)', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());

    expect(await moves.move(id, _shop), MoveOutcome.moved);

    final print = MovePrint.parse((await record()).fingerprint);
    expect(print, isNotNull);
    expect(print!.money, hasLength(32));
    expect(print.filing, hasLength(32));
    expect(print.copy, hasLength(32));
  });

  group('cut short after the copy (MV-1)', () {
    late int id;

    setUp(() async {
      id = await DriftTransactionsRepository(personal).add(sale());
      await stopBeforeTheOriginalLeaves();
      await expectLater(moves.move(id, _shop), throwsA(anything));
      await carryOn();
    });

    test('the copy deleted before the next start: the original is never '
        'removed, and the move stops for the person', () async {
      await business.delete(business.transactions).go();

      expect(await recover(), 0);

      expect(await inPersonal(), hasLength(1), reason: 'nothing lost');
      final r = await record();
      expect(r.state, 'failed');
      expect(r.error, 'the copy is missing');
      expect(await counted(), 1);
    });

    test('the copy changed before the next start: both kept, the copy left '
        'out of totals, counted once', () async {
      final copy = (await inBusiness()).single;
      await (business.update(business.transactions)
            ..where((t) => t.id.equals(copy.id)))
          .write(const TransactionsCompanion(amountMinor: Value(99000)));

      await recover();

      expect(await inPersonal(), hasLength(1));
      expect((await inBusiness()).single.hiddenFromTotals, isTrue);
      expect((await record()).state, 'failed');
      expect(await counted(), 1);
    });

    test('the copy filed again (another category) is still whole: the move '
        'finishes', () async {
      final copy = (await inBusiness()).single;
      final category = await business
          .into(business.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Test stall sales',
              type: CategoryType.income,
            ),
          );
      await (business.update(business.transactions)
            ..where((t) => t.id.equals(copy.id)))
          .write(TransactionsCompanion(categoryOverrideId: Value(category)));

      expect(await recover(), 1);

      expect(await inPersonal(), isEmpty);
      expect((await record()).state, 'verified');
    });

    test('the original filed again (not its amount or date) is detected '
        '(MV-2): it is never removed', () async {
      final category = await personal
          .into(personal.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Test gifts given',
              type: CategoryType.expense,
            ),
          );
      await (personal.update(personal.transactions)
            ..where((t) => t.id.equals(id)))
          .write(TransactionsCompanion(categoryOverrideId: Value(category)));

      await recover();

      expect(await inPersonal(), hasLength(1));
      expect((await record()).error, contains('original changed'));
      expect(await counted(), 1);
    });

    test('the original split after the copy is detected (MV-2)', () async {
      await personal
          .into(personal.transactionParts)
          .insert(
            TransactionPartsCompanion.insert(
              transactionId: id,
              position: 0,
              amountMinor: 50000,
            ),
          );

      await recover();

      expect(await inPersonal(), hasLength(1));
      expect((await record()).state, 'failed');
    });

    test('a move recorded before version 117 is still known by amount and '
        'time', () async {
      await business
          .update(business.spaceMoves)
          .write(const SpaceMovesCompanion(fingerprint: Value(null)));

      expect(await recover(), 1);
      expect(await inPersonal(), isEmpty);
    });

    group('settled by the person (MV-5)', () {
      setUp(() async {
        final copy = (await inBusiness()).single;
        await (business.update(business.transactions)
              ..where((t) => t.id.equals(copy.id)))
            .write(const TransactionsCompanion(amountMinor: Value(99000)));
        await recover();
      });

      Future<StoppedMove> stopped() async =>
          (await SpaceMoveRecovery(open).stopped([_shop])).single;

      test('it is listed with why it stopped', () async {
        final m = await stopped();
        expect(m.fromSpaceId, personalSpaceId);
        expect(m.toSpaceId, _shop);
        expect(m.originalThere, isTrue);
        expect(m.copyThere, isTrue);
        expect(
          stoppedMoveNote(m, 'Personal', 'Duka'),
          'The copy in Duka was changed. It counts in Personal. The copy in '
          'Duka is left out of totals.',
        );
      });

      test('Keep here: nothing removed, the original placed by the person, '
          'no longer listed', () async {
        final done = await SpaceMoveRecovery(open)
            .settle(await stopped(), MoveSettlement.keepHere);

        expect(done, isTrue);
        expect((await record()).resolution, 'kept_here');
        final [original] = await inPersonal();
        expect(original.routeSource, 'user');
        expect(await inBusiness(), hasLength(1));
        expect(await counted(), 1);
        expect(await SpaceMoveRecovery(open).stopped([_shop]), isEmpty);
        expect(await hasOpenMoves(business), isFalse);
      });

      test(
        'moved there again after Keep here, the copy counts again',
        () async {
          await SpaceMoveRecovery(open)
              .settle(await stopped(), MoveSettlement.keepHere);

          await moves.move((await inPersonal()).single.id, _shop);

          expect(await counted(), 1, reason: 'in one space, never none');
        },
      );

      test('Use the copy: the copy counts, the original goes', () async {
        final done = await SpaceMoveRecovery(open)
            .settle(await stopped(), MoveSettlement.useCopy);

        expect(done, isTrue);
        expect((await record()).resolution, 'used_copy');
        expect(await inPersonal(), isEmpty);
        final [copy] = await inBusiness();
        expect(copy.hiddenFromTotals, isFalse);
        expect(copy.amountMinor, 99000);
      });

      test('Try again stops again while the doubt is there, and finishes '
          'once it is gone', () async {
        expect(
          await SpaceMoveRecovery(open)
              .settle(await stopped(), MoveSettlement.tryAgain),
          isFalse,
        );
        expect(await inPersonal(), hasLength(1));
        expect(await counted(), 1);

        final copy = (await inBusiness()).single;
        await (business.update(business.transactions)
              ..where((t) => t.id.equals(copy.id)))
            .write(const TransactionsCompanion(amountMinor: Value(150000)));
        expect(
          await SpaceMoveRecovery(open)
              .settle(await stopped(), MoveSettlement.tryAgain),
          isTrue,
        );
        expect(await inPersonal(), isEmpty);
        expect((await inBusiness()).single.hiddenFromTotals, isFalse);
      });
    });
  });

  test('a split payment stays where it is: a copy could not carry its '
      'parts (D-41)', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());
    await personal
        .into(personal.transactionParts)
        .insert(
          TransactionPartsCompanion.insert(
            transactionId: id,
            position: 0,
            amountMinor: 50000,
          ),
        );

    expect(await heldFromMove(personal, id), 'a split');
    expect(await moves.move(id, _shop), MoveOutcome.unchanged);

    expect(await inPersonal(), hasLength(1));
    expect(
      await personal.select(personal.transactionParts).get(),
      hasLength(1),
    );
    expect(await inBusiness(), isEmpty);
  });

  test('cut short before the copy is written: nothing moves, nothing is '
      'recorded', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());
    await business.customStatement(
      'CREATE TEMP TRIGGER stop_insert BEFORE INSERT ON transactions '
      "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
    );

    await expectLater(moves.move(id, _shop), throwsA(anything));

    expect(await inPersonal(), hasLength(1));
    expect(await inBusiness(), isEmpty);
    expect(await business.select(business.spaceMoves).get(), isEmpty);
  });

  test('cut short after the original left, before the record was marked: '
      'the next start marks it, removing nothing more', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());
    await business.customStatement(
      'CREATE TEMP TRIGGER stop_mark BEFORE UPDATE OF state ON space_moves '
      "WHEN NEW.state = 'verified' BEGIN SELECT RAISE(ABORT, 'stopped'); END",
    );

    await expectLater(moves.move(id, _shop), throwsA(anything));
    expect(await inPersonal(), isEmpty);
    expect((await record()).state, 'copied');

    await business.customStatement('DROP TRIGGER stop_mark');
    expect(await recover(), 1);

    expect(await inBusiness(), hasLength(1));
    expect((await record()).state, 'verified');
  });

  test('a move that finds the original gone and the copy gone stops for the '
      'person: nothing to remove or hide', () async {
    final id = await DriftTransactionsRepository(personal).add(sale());
    await stopBeforeTheOriginalLeaves();
    await expectLater(moves.move(id, _shop), throwsA(anything));
    await carryOn();
    await personal.delete(personal.transactions).go();
    await business.delete(business.transactions).go();

    await recover();

    expect((await record()).state, 'failed');
    expect(
      (await record()).error,
      'the copy is missing and the original is gone',
    );
  });

  group('two connections to one space file (MV-4, MV-7)', () {
    late Directory dir;
    late AppDatabase first;
    late AppDatabase second;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('move_lock');
      final file = File('${dir.path}/personal.sqlite');
      first = AppDatabase(NativeDatabase(file));
      await first.customSelect('SELECT 1').get();
      second = AppDatabase(NativeDatabase(file));
      await first.customStatement('PRAGMA busy_timeout = 0');
      mpesa = await first
          .into(first.accounts)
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
      await first.close();
      await second.close();
      await dir.delete(recursive: true);
    });

    test('moving one payment from both at once makes one copy', () async {
      final id = await DriftTransactionsRepository(first).add(sale());
      Future<(AppDatabase, bool)> openFrom(String spaceId) async =>
          (spaceId == _shop ? business : first, false);

      final outcomes = await Future.wait([
        DriftSpaceMoveRepository(first, openFrom).move(id, _shop),
        DriftSpaceMoveRepository(second, openFrom).move(id, _shop),
      ]);

      expect(outcomes, containsAll([MoveOutcome.moved, MoveOutcome.unchanged]));
      expect(await inBusiness(), hasLength(1));
      expect(await first.select(first.transactions).get(), isEmpty);
    });

    test('a hand-typed payment moved outright from both at once is not '
        'copied twice', () async {
      final cash = await first
          .into(first.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Cash',
              type: AccountType.cash,
              openingDate: DateTime.utc(2026),
            ),
          );
      await business
          .into(business.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Cash',
              type: AccountType.cash,
              openingDate: DateTime.utc(2026),
            ),
          );
      final id = await first
          .into(first.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: cash,
              occurredAt: DateTime.utc(2026, 11, 3, 9),
              amountMinor: 20000,
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
            ),
          );
      Future<(AppDatabase, bool)> openFrom(String spaceId) async =>
          (spaceId == _shop ? business : first, false);

      await Future.wait([
        DriftSpaceMoveRepository(first, openFrom).move(id, _shop),
        DriftSpaceMoveRepository(second, openFrom).move(id, _shop),
      ]);

      expect(await inBusiness(), hasLength(1));
      expect(await first.select(first.transactions).get(), isEmpty);
    });
  });

  group('what the person is told (MV-6)', () {
    test('never "Moved" for one that did not, nor "Nothing moved" once any '
        'has', () {
      expect(oneMoveNote('Duka', MoveOutcome.moved), 'Moved to Duka.');
      expect(
        oneMoveNote('Duka', MoveOutcome.unchanged),
        'Nothing moved: it stays here.',
      );
      expect(
        moveNote('Duka', {
          MoveOutcome.moved: 3,
          MoveOutcome.unchanged: 1,
          MoveOutcome.stopped: 1,
        }),
        '3 moved to Duka. 1 stayed here. 1 stopped: see Account ownership.',
      );
      expect(
        moveNote('Duka', {MoveOutcome.moved: 1, MoveOutcome.waiting: 2}),
        '1 moved to Duka. 2 finish moving when the app opens again.',
      );
    });
  });
}
