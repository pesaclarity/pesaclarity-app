import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/move_outcome.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/spaces/application/space_accounts.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

// Space accounts: who owns each account, a change previewed, made and
// undone (P4). Synthetic accounts and payments: names, numbers and amounts
// are invented.

void main() {
  late AppDatabase personal;
  late AppDatabase duka;
  late AppDatabase consulting;
  late AccountOwnersRepository owners;
  late SpaceAccounts accounts;
  late Map<String, String?> shared;
  final now = eat(2026, 12, 30);
  const spaces = [
    Space.personal,
    Space(id: 'duka', name: 'Duka', kind: SpaceKind.business),
    Space(id: 'consulting', name: 'Consulting', kind: SpaceKind.business),
  ];

  setUp(() {
    personal = openTestDatabase();
    duka = openTestDatabase();
    consulting = openTestDatabase();
    owners = AccountOwnersRepository(personal);
    shared = {};
    final dbs = {
      personalSpaceId: personal,
      'duka': duka,
      'consulting': consulting,
    };
    accounts = SpaceAccounts(
      owners: owners,
      listed: () async => spaces,
      open: (id) async => (dbs[id]!, false),
      nameOf: (id) async => spaces.singleWhere((s) => s.id == id).name,
      shareLine: (key, business) async => shared[key] = business,
      now: () => now,
    );
  });

  tearDown(() async {
    await personal.close();
    await duka.close();
    await consulting.close();
  });

  Future<int> account(
    AppDatabase db,
    String name, {
    String institution = 'mpesa',
    String? reference,
    AccountType type = AccountType.mpesa,
  }) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 1, 1, 0),
          institutionId: Value(institution),
          reference: Value(reference),
        ),
      );

  var receipt = 0;
  Future<int> pay(
    AppDatabase db,
    int accountId, {
    int shillings = 500,
    bool inflow = true,
    String? routeSource,
    int? balance,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: now.subtract(Duration(days: 10 - receipt)),
          amountMinor: kes(shillings),
          direction: inflow
              ? TransactionDirection.inflow
              : TransactionDirection.outflow,
          kind: Value(inflow ? TransactionKind.received : TransactionKind.sent),
          counterpartyKind: const Value(PayeeIdentifierKind.phone),
          counterpartyValue: const Value('254700000001'),
          counterpartyName: const Value('JOHN DOE'),
          dedupeKey: Value('R${receipt++}'),
          source: TransactionSource.sms,
          routeSource: Value(routeSource),
          balanceAfterMinor: Value(balance == null ? null : kes(balance)),
        ),
      );

  Future<List<TransactionRecord>> rows(AppDatabase db) =>
      db.select(db.transactions).get();

  Future<SpaceAccount> listed(AccountIdentity identity) async =>
      (await accounts.list(MpesaLines.empty))
          .singleWhere((a) => a.identity == identity);

  const pochi = AccountIdentity(IdentityKind.pochi, '1');

  Future<void> seedPochi() async {
    final id = await account(
      personal,
      'Pochi la Biashara',
      reference: 'pochi',
      type: AccountType.other,
    );
    await pay(personal, id, shillings: 1000);
    await pay(personal, id, shillings: 300, inflow: false);
    await pay(personal, id, shillings: 200, balance: 900);
    await pay(personal, id, routeSource: routeByUser);
  }

  test('lists each account under its owner, with one nobody owns yet and a '
      'till', () async {
    await seedPochi();
    final ncba = await account(
      personal,
      'NCBA ···1002',
      institution: 'ncba',
      reference: '1002',
      type: AccountType.bank,
    );
    await pay(personal, ncba, shillings: 4000);
    await pay(personal, ncba, shillings: 1000);
    await owners.set(
      const AccountOwner(
        identity: AccountIdentity(IdentityKind.bankAccount, 'ncba:1002'),
        state: OwnerState.unassigned,
        source: OwnerSource.inferred,
      ),
      at: eat(2026, 12, 2),
    );
    await owners.set(
      const AccountOwner(
        identity: AccountIdentity(IdentityKind.till, '521521'),
        state: OwnerState.exclusive,
        spaceId: 'duka',
        source: OwnerSource.existing,
      ),
      at: now,
    );
    await account(
      duka,
      'KCB',
      institution: 'kcb',
      reference: '7001',
      type: AccountType.bank,
    );
    final all = await accounts.list(MpesaLines.empty);
    final byName = {for (final a in all) a.name: a};
    expect(byName.keys, {
      'Pochi la Biashara',
      'NCBA ···1002',
      'KCB',
      'Till 521 *** 1',
    });
    final found = byName['NCBA ···1002']!;
    expect(found.state, OwnerState.unassigned);
    expect(found.detail, 'Bank · found 2 Dec');
    expect((found.paymentsIn.count, found.paymentsIn.inMinor), (2, kes(5000)));
    // With no owner kept, an account is its own space's.
    // HX-4: one a business keeps can follow a change of owner too, from
    // there (was `false`: only Personal's could, the defect HX-4 fixes);
    // its payments have not followed an owner yet.
    expect((byName['KCB']!.spaceId, byName['KCB']!.movable), ('duka', true));
    expect(byName['KCB']!.followsOwner, isFalse);
    expect(byName['Pochi la Biashara']!.spaceId, personalSpaceId);
    expect(byName['Till 521 *** 1']!.spaceId, 'duka');
  });

  test('the preview counts what moves, what stays and the balance; Move '
      'does just that, and Undo puts it all back', () async {
    await seedPochi();
    final account = await listed(pochi);
    const toDuka = OwnerChoice.space('duka');
    final preview = await accounts.preview(account, toDuka);
    expect(preview.moving.count, 3);
    expect(preview.moving.inMinor, kes(1200));
    expect(preview.moving.outMinor, kes(300));
    expect(preview.kept, 1);
    expect(preview.balanceMinor, kes(900));

    final previous = await accounts.apply(account, toDuka);
    expect(previous, isNull);
    expect((await rows(personal)).single.routeSource, routeByUser);
    expect(await rows(duka), hasLength(3));
    final owner = (await owners.ownerOf(pochi))!;
    expect((owner.spaceId, owner.source), ('duka', OwnerSource.user));
    expect(owner.confirmedAt!.isAtSameMomentAs(now), isTrue);

    await accounts.undo(account, toDuka, previous);
    expect(await owners.ownerOf(pochi), isNull);
    expect(await rows(duka), isEmpty);
    final back = await rows(personal);
    expect(back, hasLength(4));
    // Back as nothing decided, but the one the person placed.
    expect(back.where((r) => r.routeSource == null), hasLength(3));
  });

  test('an owner change cut short stays not confirmed, and the next start '
      'finishes it with nothing moved twice (HX-3)', () async {
    await seedPochi();
    final account = await listed(pochi);
    await personal.customStatement(
      'CREATE TEMP TRIGGER stop_delete BEFORE DELETE ON transactions '
      "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
    );

    await expectLater(
      accounts.apply(account, const OwnerChoice.space('duka')),
      throwsA(anything),
    );
    expect(await owners.pending(), {pochi});
    expect(await rows(duka), hasLength(1), reason: 'the first copy only');
    expect(await rows(personal), hasLength(4), reason: 'nothing lost');

    await personal.customStatement('DROP TRIGGER stop_delete');
    await SpaceMoveRecovery(
      (id) async => (
        {
          personalSpaceId: personal,
          'duka': duka,
          'consulting': consulting,
        }[id]!,
        false,
      ),
    ).run([personalSpaceId, 'duka', 'consulting']);
    await accounts.finishPending(MpesaLines.empty);

    expect(await owners.pending(), isEmpty);
    expect(await rows(duka), hasLength(3));
    expect(await rows(personal), hasLength(1));
    expect((await owners.ownerOf(pochi))!.spaceId, 'duka');
  });

  test('a move that stops keeps the owner not confirmed until the person '
      'settles it (D-41)', () async {
    await seedPochi();
    final account = await listed(pochi);
    await personal.customStatement(
      'CREATE TEMP TRIGGER stop_delete BEFORE DELETE ON transactions '
      "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
    );
    await expectLater(
      accounts.apply(account, const OwnerChoice.space('duka')),
      throwsA(anything),
    );
    await personal.customStatement('DROP TRIGGER stop_delete');
    // The copy in Duka is changed before the next start.
    await duka.customStatement('UPDATE transactions SET amount_minor = 1');
    final recovery = SpaceMoveRecovery(
      (id) async => (
        {
          personalSpaceId: personal,
          'duka': duka,
          'consulting': consulting,
        }[id]!,
        false,
      ),
    );
    await recovery.run([personalSpaceId, 'duka', 'consulting']);
    await accounts.finishPending(MpesaLines.empty);

    expect(await owners.pending(), {pochi}, reason: 'a stopped move blocks');
    final [stopped] = await recovery.stopped(['duka']);
    // The other two moved on; the stopped one is in both, counted once.
    expect(await rows(personal), hasLength(2), reason: 'nothing lost');
    final inDuka = await rows(duka);
    expect(inDuka, hasLength(3));
    expect(inDuka.where((r) => r.hiddenFromTotals), hasLength(1));

    await recovery.settle(stopped, MoveSettlement.keepHere);
    await accounts.finishPending(MpesaLines.empty);

    expect(await owners.pending(), isEmpty);
    expect((await owners.ownerOf(pochi))!.spaceId, 'duka');
    expect(await rows(personal), hasLength(2), reason: 'the kept one stays');
  });

  test('the owner and "not confirmed" are written together', () async {
    await seedPochi();
    final account = await listed(pochi);
    await duka.customStatement(
      'CREATE TEMP TRIGGER stop_copy BEFORE INSERT ON transactions '
      "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
    );

    await expectLater(
      accounts.apply(account, const OwnerChoice.space('duka')),
      throwsA(anything),
    );

    expect((await owners.ownerOf(pochi))!.spaceId, 'duka');
    expect(await owners.pending(), {pochi});
  });

  test(
    'from Duka to Consulting, what Duka got goes on to Consulting',
    () async {
      await seedPochi();
      final account = await listed(pochi);
      await accounts.apply(account, const OwnerChoice.space('duka'));
      final moved = await listed(pochi);
      const toConsulting = OwnerChoice.space('consulting');
      expect((await accounts.preview(moved, toConsulting)).moving.count, 3);
      await accounts.apply(moved, toConsulting);
      expect(await rows(duka), isEmpty);
      expect(await rows(consulting), hasLength(3));
      // Back to Personal: they all come home.
      await accounts.apply(
        await listed(pochi),
        const OwnerChoice.space(personalSpaceId),
      );
      expect(await rows(consulting), isEmpty);
      expect(await rows(personal), hasLength(4));
    },
  );

  test('Shared names the line in the rules; Undo takes it out', () async {
    final line = await account(personal, 'M-Pesa', reference: 'line:2');
    await pay(personal, line);
    const identity = AccountIdentity(IdentityKind.line, '2');
    final lineAccount = await listed(identity);
    expect(lineAccount.ruleKey, 'mpesa#2');
    const share = OwnerChoice.shared('duka');
    expect((await accounts.preview(lineAccount, share)).moving.count, 0);
    final previous = await accounts.apply(lineAccount, share);
    expect(shared, {'mpesa#2': 'duka'});
    expect(await rows(duka), isEmpty);
    await accounts.undo(lineAccount, share, previous);
    expect(shared, {'mpesa#2': null});
  });

  // HX-4: this replaces "an account read in a business keeps its payments
  // there: only its owner changes", which expected 0 moving, 1 staying and
  // the payment left in Duka (`MovePreview.staying` is gone with it: no
  // payment stays behind for being read in another space). That was the defect: an ownership change
  // worked only for accounts Personal keeps.
  group('an account a business keeps (HX-4)', () {
    const kcbIdentity = AccountIdentity(IdentityKind.bankAccount, 'kcb:7001');
    late int kcb;

    Future<void> seedKcb() async {
      kcb = await account(
        duka,
        'KCB',
        institution: 'kcb',
        reference: '7001',
        type: AccountType.bank,
      );
      await pay(duka, kcb, shillings: 1000);
      await pay(duka, kcb, shillings: 300, inflow: false);
      await pay(duka, kcb, shillings: 200, balance: 900);
      await pay(duka, kcb, routeSource: routeByUser);
    }

    Future<List<BalanceRecord>> records(AppDatabase db) =>
        db.select(db.balanceRecords).get();

    Future<List<Account>> ownersAccounts(AppDatabase db) => (db.select(
      db.accounts,
    )..where((a) => a.type.equalsValue(AccountType.ownersAccount))).get();

    test('the preview counts from Duka, where it is kept', () async {
      await seedKcb();
      // Personal has payments of its own that must not be counted.
      final pochiId = await account(
        personal,
        'Pochi la Biashara',
        reference: 'pochi',
        type: AccountType.other,
      );
      await pay(personal, pochiId, shillings: 7000, balance: 7000);
      final listedKcb = await listed(kcbIdentity);
      expect(listedKcb.homeSpaceId, 'duka');

      final preview = await accounts.preview(
        listedKcb,
        const OwnerChoice.space(personalSpaceId),
      );
      expect(preview.moving.count, 3);
      expect(preview.moving.inMinor, kes(1200));
      expect(preview.moving.outMinor, kes(300));
      expect(preview.kept, 1);
      expect(preview.balanceMinor, kes(900));
      expect(preview.total, 3);
      // Kept where it is: nothing moves.
      final stay = await accounts.preview(
        listedKcb,
        const OwnerChoice.space('duka'),
      );
      expect(stay.total, 0);
    });

    test('not confirmed: how many have moved, of the count it started with, '
        'until it finishes', () async {
      await seedKcb();
      await owners.set(
        AccountOwner(
          identity: kcbIdentity,
          state: OwnerState.exclusive,
          spaceId: personalSpaceId,
          source: OwnerSource.user,
          confirmedAt: DateTime.utc(2026),
        ),
        at: DateTime.utc(2026),
      );
      await owners.setPending(kcbIdentity, pending: true);
      // Cut short after two of five moved: three are still in Duka.
      await DriftAppSettingsRepository(personal).writeJson(movingKey, {
        'accounts': [
          {
            'kind': kcbIdentity.kindName,
            'value': kcbIdentity.value,
            'to': personalSpaceId,
            'total': 5,
          },
        ],
      });
      expect((await listed(kcbIdentity)).moving, (done: 2, total: 5));

      await accounts.finishPending(MpesaLines.empty);
      expect((await listed(kcbIdentity)).moving, isNull);
      expect(await owners.pending(), isEmpty);
      expect(
        (await DriftAppSettingsRepository(personal)
            .readJson(movingKey))?['accounts'],
        isEmpty,
      );
    });

    test('Shared or with no space yet, its payments stay in Duka (owner '
        'decision)', () async {
      await seedKcb();
      final listedKcb = await listed(kcbIdentity);
      for (final choice in const [
        OwnerChoice.shared('duka'),
        OwnerChoice.noSpace(),
      ]) {
        expect(paymentsGoTo(listedKcb, choice.state, choice.countsIn), 'duka');
        expect((await accounts.preview(listedKcb, choice)).total, 0);
      }

      await accounts.apply(listedKcb, const OwnerChoice.shared('duka'));
      expect(await rows(duka), hasLength(4));
      expect(await rows(personal), isEmpty);
      expect(await owners.pending(), isEmpty);

      // Moved to Personal first, then Shared: they come back to Duka.
      await accounts.apply(
        await listed(kcbIdentity),
        const OwnerChoice.space(personalSpaceId),
      );
      expect(await rows(duka), hasLength(1), reason: 'only the one placed');
      await accounts.apply(
        await listed(kcbIdentity),
        const OwnerChoice.noSpace(),
      );
      expect(await rows(duka), hasLength(4));
      expect(await rows(personal), isEmpty);
    });

    test('to Personal: its payments move from Duka, money out included, '
        'and Undo puts them back', () async {
      await seedKcb();
      final listedKcb = await listed(kcbIdentity);
      const toPersonal = OwnerChoice.space(personalSpaceId);

      final previous = await accounts.apply(listedKcb, toPersonal);
      expect(previous, isNull);
      final moved = await rows(personal);
      expect(moved, hasLength(3));
      expect(moved.map((r) => r.routeSource).toSet(), {routeByAccount});
      // On the owner's account for Duka's KCB, money out as money out:
      // never "This was for me".
      final owners_ = await ownersAccounts(personal);
      expect(owners_.single.name, "Duka's KCB");
      expect(owners_.single.linkedSpaceId, 'duka');
      expect(moved.every((r) => r.accountId == owners_.single.id), isTrue);
      expect(
        moved.where((r) => r.direction == TransactionDirection.outflow),
        hasLength(1),
      );
      // Duka keeps what the person placed, and a balance record for each
      // one that left, so KCB still adds up there.
      final left = await rows(duka);
      expect(left.single.routeSource, routeByUser);
      expect(await records(duka), hasLength(3));
      final owner = (await owners.ownerOf(kcbIdentity))!;
      expect(owner.spaceId, personalSpaceId);
      expect(await owners.pending(), isEmpty);
      expect((await listed(kcbIdentity)).followsOwner, isTrue);

      await accounts.undo(listedKcb, toPersonal, previous);
      expect(await owners.ownerOf(kcbIdentity), isNull);
      expect(await rows(personal), isEmpty);
      final back = await rows(duka);
      expect(back, hasLength(4));
      expect(back.where((r) => r.routeSource == null), hasLength(3));
      expect(await records(duka), isEmpty);
      // Back to how it was: its payments no longer follow an owner.
      expect((await listed(kcbIdentity)).followsOwner, isFalse);
    });

    test('to Consulting, then Personal, then home to Duka', () async {
      await seedKcb();
      const toConsulting = OwnerChoice.space('consulting');
      final first = await listed(kcbIdentity);
      expect((await accounts.preview(first, toConsulting)).moving.count, 3);
      await accounts.apply(first, toConsulting);
      expect(await rows(consulting), hasLength(3));
      expect((await ownersAccounts(consulting)).single.name, "Duka's KCB");
      expect(await rows(duka), hasLength(1));
      expect(await rows(personal), isEmpty);

      // On to Personal: what Consulting got comes back through Duka.
      final second = await listed(kcbIdentity);
      const toPersonal = OwnerChoice.space(personalSpaceId);
      expect((await accounts.preview(second, toPersonal)).moving.count, 3);
      await accounts.apply(second, toPersonal);
      expect(await rows(consulting), isEmpty);
      expect(await rows(personal), hasLength(3));
      expect(await rows(duka), hasLength(1));

      // Home again: every payment is back where it was read.
      await accounts.apply(
        await listed(kcbIdentity),
        const OwnerChoice.space('duka'),
      );
      expect(await rows(personal), isEmpty);
      expect(await rows(consulting), isEmpty);
      expect(await rows(duka), hasLength(4));
      expect(await records(duka), isEmpty);
      expect(await owners.pending(), isEmpty);
    });

    test('a move cut short stays not confirmed, and the next start finishes '
        'it from Duka with nothing moved twice', () async {
      await seedKcb();
      final listedKcb = await listed(kcbIdentity);
      await duka.customStatement(
        'CREATE TEMP TRIGGER stop_delete BEFORE DELETE ON transactions '
        "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
      );

      await expectLater(
        accounts.apply(listedKcb, const OwnerChoice.space('consulting')),
        throwsA(anything),
      );
      expect(await owners.pending(), {kcbIdentity});
      expect(await rows(consulting), hasLength(1), reason: 'first copy only');
      expect(await rows(duka), hasLength(4), reason: 'nothing lost');

      await duka.customStatement('DROP TRIGGER stop_delete');
      await SpaceMoveRecovery(
        (id) async => (
          {
            personalSpaceId: personal,
            'duka': duka,
            'consulting': consulting,
          }[id]!,
          false,
        ),
      ).run([personalSpaceId, 'duka', 'consulting']);
      await accounts.finishPending(MpesaLines.empty);

      expect(await owners.pending(), isEmpty);
      expect(await rows(consulting), hasLength(3));
      expect(await rows(duka), hasLength(1));
      expect(await records(duka), hasLength(3));
      expect((await owners.ownerOf(kcbIdentity))!.spaceId, 'consulting');
    });

    test('what arrives later in Duka follows its owner; an owner kept '
        'before, whose payments stayed, moves nothing by itself', () async {
      await seedKcb();
      // Kept before HX-4: Consulting's, its payments left in Duka.
      await owners.set(
        AccountOwner(
          identity: kcbIdentity,
          state: OwnerState.exclusive,
          spaceId: 'consulting',
          source: OwnerSource.user,
          confirmedAt: now,
        ),
        at: now,
      );
      await accounts.followOwners(MpesaLines.empty);
      expect(await rows(duka), hasLength(4));
      expect(await rows(consulting), isEmpty);
      final legacy = await listed(kcbIdentity);
      expect(legacy.followsOwner, isFalse);

      // Changed here, its payments follow.
      final previous = await accounts.apply(
        legacy,
        const OwnerChoice.space(personalSpaceId),
      );
      expect(await rows(personal), hasLength(3));
      await pay(duka, kcb, shillings: 50);
      await accounts.followOwners(MpesaLines.empty, from: 'consulting');
      expect(await rows(personal), hasLength(3), reason: 'Duka not asked');
      await accounts.followOwners(MpesaLines.empty, from: 'duka');
      expect(await rows(personal), hasLength(4));
      expect(await rows(duka), hasLength(1));

      // Undo puts the owner kept before back, and its payments where they
      // were: in Duka, not Consulting.
      await accounts.undo(
        legacy,
        const OwnerChoice.space(personalSpaceId),
        previous,
      );
      expect((await owners.ownerOf(kcbIdentity))!.spaceId, 'consulting');
      expect(await rows(personal), isEmpty);
      expect(await rows(consulting), isEmpty);
      expect(await rows(duka), hasLength(5));
      expect(await owners.pending(), isEmpty);
      await accounts.followOwners(MpesaLines.empty);
      expect(await rows(duka), hasLength(5));
    });

    test('an M-Pesa line a business keeps moves to Personal', () async {
      final line = await account(duka, 'M-Pesa', reference: 'line:2');
      await pay(duka, line, shillings: 800);
      await pay(duka, line, shillings: 120, inflow: false);
      const identity = AccountIdentity(IdentityKind.line, '2');
      final lineAccount = await listed(identity);
      expect(lineAccount.homeSpaceId, 'duka');
      const toPersonal = OwnerChoice.space(personalSpaceId);
      expect((await accounts.preview(lineAccount, toPersonal)).total, 2);
      await accounts.apply(lineAccount, toPersonal);
      expect(await rows(duka), isEmpty);
      expect(await rows(personal), hasLength(2));
      expect(shared, isEmpty);
    });
  });

  test('the Move preview says what stays, what needs a category and money '
      'in with none, as the move then does', () async {
    final id = await account(
      personal,
      'Pochi la Biashara',
      reference: 'pochi',
      type: AccountType.other,
    );
    Future<int> category(AppDatabase db, String name, {String? key}) => db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: name,
            type: CategoryType.expense,
            key: Value(key),
          ),
        );
    final stallRent = await category(personal, 'Stall rent');
    final mine = await category(personal, 'Stock', key: 'hx_stock');
    await category(duka, 'Stock', key: 'hx_stock');

    await pay(personal, id, shillings: 1000);
    final rent = await pay(personal, id, shillings: 300, inflow: false);
    final stock = await pay(personal, id, shillings: 200, inflow: false);
    final held = await pay(personal, id, shillings: 50, inflow: false);
    for (final (row, c) in [(rent, stallRent), (stock, mine)]) {
      await (personal.update(personal.transactions)
            ..where((t) => t.id.equals(row)))
          .write(TransactionsCompanion(categoryOverrideId: Value(c)));
    }
    await personal.customStatement(
      'INSERT INTO reimbursable_expenses (supplier, spent_on, amount_minor, '
      'created_at, '
      "currency, transaction_id) VALUES ('TEST SUPPLIER', 20261220, 5000, 0, "
      "'KES', $held)",
    );

    final pochiAccount = await listed(pochi);
    const choice = OwnerChoice.space('duka');
    final p = await accounts.preview(pochiAccount, choice);

    expect(p.moving.count, 3);
    expect(p.held, ['a reimbursable expense']);
    expect(p.needsCategory, ['Stall rent']);
    expect(p.noCategoryIn, 1);
    expect(p.total, 3);

    await accounts.apply(pochiAccount, choice);

    expect((await rows(personal)).map((r) => r.id), [held]);
    final there = {for (final r in await rows(duka)) r.amountMinor: r};
    expect(there.keys.toSet(), {kes(1000), kes(300), kes(200)});
    expect(there[kes(1000)]!.categoryOverrideId, isNull);
    expect(there[kes(300)]!.categoryOverrideId, isNull);
    final stockThere = await (duka.select(
      duka.categories,
    )..where((c) => c.key.equals('hx_stock'))).getSingle();
    expect(there[kes(200)]!.categoryOverrideId, stockThere.id);
  });
}
