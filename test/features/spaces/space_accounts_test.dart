import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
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
    expect((byName['KCB']!.spaceId, byName['KCB']!.movable), ('duka', false));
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

  test('an account read in a business keeps its payments there: only its '
      'owner changes', () async {
    final kcb = await account(
      duka,
      'KCB',
      institution: 'kcb',
      reference: '7001',
      type: AccountType.bank,
    );
    await pay(duka, kcb);
    final listedKcb = await listed(
      const AccountIdentity(IdentityKind.bankAccount, 'kcb:7001'),
    );
    const toPersonal = OwnerChoice.space(personalSpaceId);
    final preview = await accounts.preview(listedKcb, toPersonal);
    expect((preview.moving.count, preview.staying), (0, 1));
    await accounts.apply(listedKcb, toPersonal);
    expect(await rows(duka), hasLength(1));
    expect(await rows(personal), isEmpty);
  });
}
