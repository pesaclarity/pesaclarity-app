import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/between_own_spaces.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';
import 'package:pesaclarity/src/domain/ledger/transaction_changes.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/line_routing.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/features/spaces/application/routing_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/space_accounts.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

// Money between own spaces (P5: R-17, D-28): a send from an account
// Personal owns to one a business owns is Put money in there, and the
// reverse is Pay yourself. Synthetic accounts and payments: names, numbers
// and amounts are invented.

void main() {
  late AppDatabase personal;
  late AppDatabase duka;
  late AppDatabase consulting;
  late AccountOwnersRepository owners;
  late SharedLineRouter router;
  late SpaceAccounts spaceAccounts;
  late Future<(AppDatabase, bool)> Function(String) openSpace;
  final now = eat(2026, 12, 30);
  const spaces = [
    Space.personal,
    Space(id: 'duka', name: 'Duka', kind: SpaceKind.business),
    Space(id: 'consulting', name: 'Consulting', kind: SpaceKind.business),
  ];
  const line2 = AccountIdentity(IdentityKind.line, '2');
  const pochi = AccountIdentity(IdentityKind.pochi, '1');

  setUp(() {
    personal = openTestDatabase();
    duka = openTestDatabase();
    consulting = openTestDatabase();
    owners = AccountOwnersRepository(personal);
    final dbs = {
      personalSpaceId: personal,
      'duka': duka,
      'consulting': consulting,
    };
    Future<(AppDatabase, bool)> open(String id) async => (dbs[id]!, false);
    openSpace = open;
    Future<String> nameOf(String id) async =>
        spaces.singleWhere((s) => s.id == id).name;
    router = SharedLineRouter(
      personal: personal,
      moveFromPersonal: DriftSpaceMoveRepository(
        personal,
        open,
        nameOf: nameOf,
      ),
      rules: () async => const RoutingRules(),
      remember: (_, _) async {},
      spaces: () async => spaces,
      owners: owners.all,
      between: BetweenOwnSpaces(personal, open: open, nameOf: nameOf),
      now: () => now,
    );
    spaceAccounts = SpaceAccounts(
      owners: owners,
      listed: () async => spaces,
      open: open,
      nameOf: nameOf,
      shareLine: (_, _) async {},
      now: () => now,
    );
  });

  tearDown(() async {
    await personal.close();
    await duka.close();
    await consulting.close();
  });

  Future<int> account(String name, String reference, AccountType type) =>
      personal
          .into(personal.accounts)
          .insert(
            AccountsCompanion.insert(
              name: name,
              type: type,
              openingDate: eat(2026, 1, 1, 0),
              institutionId: const Value('mpesa'),
              reference: Value(reference),
            ),
          );

  var receipt = 0;
  Future<int> row(
    int accountId, {
    required bool inflow,
    int shillings = 2000,
    String? routeSource,
  }) {
    receipt++;
    return personal
        .into(personal.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: accountId,
            occurredAt: now.subtract(Duration(days: 20 - receipt)),
            amountMinor: kes(shillings),
            direction: inflow
                ? TransactionDirection.inflow
                : TransactionDirection.outflow,
            kind: Value(
              inflow ? TransactionKind.received : TransactionKind.sent,
            ),
            dedupeKey: Value('TST000000$receipt'),
            source: TransactionSource.sms,
            routeSource: Value(routeSource),
          ),
        );
  }

  /// A send from [from] to [to], proven by [evidence]: its two sides.
  Future<(int, int)> send(
    int from,
    int to, {
    PairEvidence evidence = PairEvidence.code,
    int shillings = 2000,
  }) async {
    final out = await row(from, inflow: false, shillings: shillings);
    final into = await row(to, inflow: true, shillings: shillings);
    await DriftTransactionsRepository(personal)
        .saveTransferPairs([TransferPair(out, into)], evidence: evidence);
    return (out, into);
  }

  Future<void> own(AccountIdentity identity, String to) => owners.set(
    AccountOwner(
      identity: identity,
      state: OwnerState.exclusive,
      spaceId: to,
      source: OwnerSource.user,
      confirmedAt: now,
    ),
    at: now,
  );

  Future<TransactionRecord?> byId(AppDatabase db, int id) => (db.select(
    db.transactions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<TransactionRecord>> rows(AppDatabase db) =>
      db.select(db.transactions).get();

  Future<SpaceAccount> listed(AccountIdentity identity) async =>
      (await spaceAccounts.list(MpesaLines.empty))
          .singleWhere((a) => a.identity == identity);

  late int wallet1;
  late int wallet2;
  late int pochiId;
  Future<void> seed() async {
    wallet1 = await account('M-Pesa line 1', lineReference('1'), .mpesa);
    wallet2 = await account('M-Pesa line 2', lineReference('2'), .mpesa);
    pochiId = await account('Pochi la Biashara', 'pochi', .other);
  }

  test('two lines and two businesses: Put money in, Pay yourself, and a '
      'send between businesses left as it is', () async {
    await seed();
    await own(pochi, 'duka');
    await own(line2, 'consulting');
    final (putOut, putIn) = await send(wallet1, pochiId);
    final (payOut, payIn) = await send(
      wallet2,
      wallet1,
      evidence: PairEvidence.number,
      shillings: 3000,
    );
    final (bizOut, bizIn) = await send(wallet2, pochiId, shillings: 700);

    await router.applyOwners();

    // Put money in: Duka has it on Personal's account, as Put money in.
    final inDuka = (await rows(duka)).single;
    expect(inDuka.direction, TransactionDirection.inflow);
    expect(inDuka.amountMinor, kes(2000));
    expect(
      inDuka.categoryOverrideId,
      await ensureCategory(duka, ownerCapitalSeed),
    );
    expect(inDuka.routeSource, routeByAccount);
    final dukaAccount = await (duka.select(
      duka.accounts,
    )..where((a) => a.id.equals(inDuka.accountId))).getSingle();
    expect(dukaAccount.type, AccountType.ownersAccount);
    expect(await byId(personal, putIn), isNull);
    final sent = (await byId(personal, putOut))!;
    expect(sent.transferPairId, isNull);
    expect(
      sent.categoryOverrideId,
      await ensureCategory(personal, putIntoBusinessSeed),
    );

    // Pay yourself: Consulting has the send out as Paid yourself, and
    // Personal's side is pay from the business, not new income.
    final inConsulting = (await rows(consulting)).single;
    expect(inConsulting.direction, TransactionDirection.outflow);
    expect(inConsulting.amountMinor, kes(3000));
    expect(
      inConsulting.categoryOverrideId,
      await ensureCategory(consulting, ownerPaySeed),
    );
    expect(await byId(personal, payOut), isNull);
    expect(
      (await byId(personal, payIn))!.categoryOverrideId,
      await ensureCategory(personal, payFromBusinessSeed),
    );

    // Between two businesses: not P5's, still one own transfer.
    expect((await byId(personal, bizOut))!.transferPairId, bizIn);
    expect((await byId(personal, bizIn))!.transferPairId, bizOut);

    // Run again: nothing more moves, nothing doubles.
    expect(await router.applyOwners(), 0);
    expect(await rows(duka), hasLength(1));
    expect(await rows(consulting), hasLength(1));
  });

  test('pairing own transfers again leaves Put money in alone', () async {
    await seed();
    await own(pochi, 'duka');
    final (out, _) = await send(wallet1, pochiId);
    await router.applyOwners();

    await DriftTransactionsRepository(personal).pairOwnTransfers();
    await router.applyOwners();

    expect((await byId(personal, out))!.transferPairId, isNull);
    expect(await rows(duka), hasLength(1));
  });

  test('a guess kept from before is never made money between spaces', () async {
    await seed();
    await own(pochi, 'duka');
    final (out, into) = await send(
      wallet1,
      pochiId,
      evidence: PairEvidence.legacy,
    );

    await router.applyOwners();

    expect(await rows(duka), isEmpty);
    expect((await byId(personal, out))!.transferPairId, into);
    expect((await byId(personal, out))!.categoryOverrideId, isNull);
  });

  test('an owner change puts the transfer back, then reroutes it', () async {
    await seed();
    await own(pochi, 'duka');
    final (out, into) = await send(wallet1, pochiId);
    await router.applyOwners();
    expect(await rows(duka), hasLength(1));

    // The Pochi is Personal's again: the transfer is back as it was.
    var account = await listed(pochi);
    final previous = await spaceAccounts.apply(
      account,
      const OwnerChoice.space(personalSpaceId),
    );
    expect(await rows(duka), isEmpty);
    final back = (await rows(personal))
        .singleWhere((r) => r.accountId == pochiId);
    final sent = (await byId(personal, out))!;
    expect(sent.transferPairId, back.id);
    expect(back.transferPairId, out);
    expect(sent.categoryOverrideId, isNull);
    expect(sent.routeSource, isNull);
    expect(back.categoryOverrideId, isNull);
    final evidence = await readPairEvidence(personal);
    expect(evidence[TransferPair(out, back.id)], PairEvidence.code);
    expect(
      await BetweenOwnSpaces(
        personal,
        open: (_) async => (personal, false),
        nameOf: (_) async => '',
      ).entries(),
      isEmpty,
    );
    expect(into, isNot(back.id), reason: 'it came back as a new row');

    // Undo: Duka's again, Put money in again.
    account = await listed(pochi);
    await spaceAccounts.undo(
      account,
      const OwnerChoice.space(personalSpaceId),
      previous,
    );
    expect(await rows(duka), hasLength(1));

    // Duka to Consulting: the money goes to Consulting, never as Sales.
    account = await listed(pochi);
    await spaceAccounts.apply(account, const OwnerChoice.space('consulting'));
    expect(await rows(duka), isEmpty);
    final moved = (await rows(consulting)).single;
    expect(
      moved.categoryOverrideId,
      await ensureCategory(consulting, ownerCapitalSeed),
    );
    expect(
      (await byId(personal, out))!.categoryOverrideId,
      await ensureCategory(personal, putIntoBusinessSeed),
    );
  });

  test('the Move preview counts Put money in under Between spaces', () async {
    await seed();
    await send(wallet1, pochiId, shillings: 1500);
    await send(wallet1, pochiId, shillings: 500);
    await send(wallet1, pochiId, evidence: PairEvidence.legacy);

    final preview = await spaceAccounts.preview(
      await listed(pochi),
      const OwnerChoice.space('duka'),
    );

    expect(preview.putIn.count, 2);
    expect(preview.putIn.inMinor, kes(2000));
    expect(preview.paidYourself.count, 0);
    expect(preview.moving.count, 0);
    expect(preview.total, 2);
    // A preview moves nothing.
    expect(await rows(duka), isEmpty);
  });

  test('an edit to Personal\'s side is kept when the owner changes', () async {
    await seed();
    await own(pochi, 'duka');
    final (out, _) = await send(wallet1, pochiId);
    await router.applyOwners();

    final chosen = await ensureCategory(personal, ownerCapitalSeed);
    final sent = (await byId(personal, out))!;
    await TransactionEdits(
      personal,
      DriftTransactionsRepository(personal),
    ).edit(
      out,
      TransactionChanges(
        accountId: sent.accountId,
        occurredAt: sent.occurredAt,
        amountMinor: sent.amountMinor,
        currency: sent.currency,
        direction: sent.direction,
        categoryId: chosen,
      ),
    );
    await spaceAccounts.apply(
      await listed(pochi),
      const OwnerChoice.space(personalSpaceId),
    );

    expect((await byId(personal, out))!.categoryOverrideId, chosen);
    expect((await byId(personal, out))!.transferPairId, isNotNull);
  });

  test('deleted in the business and restored, it still goes back as the '
      'transfer it was', () async {
    await seed();
    await own(pochi, 'duka');
    final (out, _) = await send(wallet1, pochiId);
    await router.applyOwners();
    final moved = (await rows(duka)).single;

    final edits = TransactionEdits(duka, DriftTransactionsRepository(duka));
    final deleted = await edits.delete(moved.id);
    expect(await rows(duka), isEmpty);
    // A run with it deleted makes nothing new.
    expect(await router.applyOwners(), 0);
    expect(await rows(duka), isEmpty);
    expect(await edits.restore(deleted!), isTrue);

    await spaceAccounts.apply(
      await listed(pochi),
      const OwnerChoice.space(personalSpaceId),
    );
    expect(await rows(duka), isEmpty);
    expect((await byId(personal, out))!.transferPairId, isNotNull);
  });

  test('deleted in the business for good, Personal\'s side stays as the '
      'person left it', () async {
    await seed();
    await own(pochi, 'duka');
    final (out, _) = await send(wallet1, pochiId);
    await router.applyOwners();
    final moved = (await rows(duka)).single;
    await TransactionEdits(
      duka,
      DriftTransactionsRepository(duka),
    ).delete(moved.id);

    await spaceAccounts.apply(
      await listed(pochi),
      const OwnerChoice.space(personalSpaceId),
    );

    final sent = (await byId(personal, out))!;
    expect(sent.transferPairId, isNull);
    expect(
      sent.categoryOverrideId,
      await ensureCategory(personal, putIntoBusinessSeed),
    );
    expect(
      (await rows(personal)).where((r) => r.accountId == pochiId),
      isEmpty,
      reason: 'nothing is made up in its place',
    );
  });

  group('one business owns both accounts', () {
    test('the transfer moves there whole and stays one transfer', () async {
      await seed();
      await own(pochi, 'duka');
      await own(line2, 'duka');
      final (out, into) = await send(wallet2, pochiId, shillings: 900);

      await router.applyOwners();

      expect(await byId(personal, out), isNull);
      expect(await byId(personal, into), isNull);
      final moved = await rows(duka);
      expect(moved, hasLength(2));
      final o = moved.singleWhere(
        (r) => r.direction == TransactionDirection.outflow,
      );
      final i = moved.singleWhere(
        (r) => r.direction == TransactionDirection.inflow,
      );
      expect(o.transferPairId, i.id);
      expect(i.transferPairId, o.id);
      expect(i.categoryOverrideId, isNull, reason: 'not a sale');
      expect(
        (await readPairEvidence(duka))[TransferPair(o.id, i.id)],
        PairEvidence.code,
      );
      // Run again: nothing more.
      expect(await router.applyOwners(), 0);
      expect(await rows(duka), hasLength(2));
    });

    test('the Pochi going back to Personal makes it Pay yourself', () async {
      await seed();
      await own(pochi, 'duka');
      await own(line2, 'duka');
      final (_, _) = await send(wallet2, pochiId, shillings: 900);
      await router.applyOwners();

      final preview = await spaceAccounts.preview(
        await listed(pochi),
        const OwnerChoice.space(personalSpaceId),
      );
      expect(preview.paidYourself.count, 1);
      expect(preview.paidYourself.inMinor, kes(900));
      expect(preview.moving.count, 0);
      expect(preview.total, 1);

      await spaceAccounts.apply(
        await listed(pochi),
        const OwnerChoice.space(personalSpaceId),
      );

      final inDuka = (await rows(duka)).single;
      expect(inDuka.direction, TransactionDirection.outflow);
      expect(inDuka.transferPairId, isNull);
      expect(
        inDuka.categoryOverrideId,
        await ensureCategory(duka, ownerPaySeed),
      );
      final back = (await rows(personal))
          .singleWhere((r) => r.accountId == pochiId);
      expect(
        back.categoryOverrideId,
        await ensureCategory(personal, payFromBusinessSeed),
      );
    });

    test('Undo puts it back whole in the business', () async {
      await seed();
      await own(pochi, 'duka');
      await own(line2, 'duka');
      await send(wallet2, pochiId, shillings: 900);
      await router.applyOwners();
      final account = await listed(pochi);
      const toPersonal = OwnerChoice.space(personalSpaceId);
      final previous = await spaceAccounts.apply(account, toPersonal);

      await spaceAccounts.undo(await listed(pochi), toPersonal, previous);

      final moved = await rows(duka);
      expect(moved, hasLength(2));
      expect(moved.every((r) => r.transferPairId != null), isTrue);
      expect(
        (await rows(personal))
            .where((r) => r.accountId == pochiId || r.accountId == wallet2),
        isEmpty,
      );
    });
  });

  test('from one business to another, Put money in is previewed as Put '
      'money in, not as moving', () async {
    await seed();
    await own(pochi, 'duka');
    await send(wallet1, pochiId);
    await router.applyOwners();

    final preview = await spaceAccounts.preview(
      await listed(pochi),
      const OwnerChoice.space('consulting'),
    );

    expect(preview.putIn.count, 1);
    expect(preview.putIn.inMinor, kes(2000));
    expect(preview.moving.count, 0);
    expect(preview.total, 1);
  });

  test('a rule\'s answer comes back with the payment on Undo, and on a '
      'later owner change', () async {
    await seed();
    final ruled = await row(pochiId, inflow: true, routeSource: routeByRule);
    final key = (await byId(personal, ruled))!.dedupeKey;
    const toDuka = OwnerChoice.space('duka');
    final previous = await spaceAccounts.apply(await listed(pochi), toDuka);
    expect((await rows(duka)).single.routeSource, routeByAccount);

    await spaceAccounts.undo(await listed(pochi), toDuka, previous);
    final back = (await rows(personal)).singleWhere((r) => r.dedupeKey == key);
    expect(back.routeSource, routeByRule);

    // Moved by the background pass, then back by the person's change.
    await own(pochi, 'duka');
    await router.applyOwners();
    expect(await rows(duka), hasLength(1));
    await spaceAccounts.apply(
      await listed(pochi),
      const OwnerChoice.space(personalSpaceId),
    );
    expect(
      (await rows(personal)).singleWhere((r) => r.dedupeKey == key).routeSource,
      routeByRule,
    );
  });

  group('a stop part way (HX-11)', () {
    /// Stops Personal's copy of [id] from leaving: the move into the
    /// business is written and saved there, and the run stops.
    Future<void> stopLeaving(int id) => personal.customStatement(
      'CREATE TEMP TRIGGER stop_leaving BEFORE DELETE ON transactions '
      "WHEN OLD.id = $id BEGIN SELECT RAISE(ABORT, 'stopped'); END",
    );
    Future<void> carryOn() =>
        personal.customStatement('DROP TRIGGER IF EXISTS stop_leaving');

    test('Put money in stopped during the move: Personal\'s side is filed '
        'already, and the next run finishes it once', () async {
      await seed();
      await own(pochi, 'duka');
      final (out, into) = await send(wallet1, pochiId);
      await stopLeaving(into);

      await expectLater(router.applyOwners(), throwsA(anything));

      // Personal's side and the move were saved together, before the
      // business's side moved: never a send left to count as spending.
      final putIn = await ensureCategory(personal, putIntoBusinessSeed);
      expect((await byId(personal, out))!.categoryOverrideId, putIn);
      final between = BetweenOwnSpaces(
        personal,
        open: openSpace,
        nameOf: (_) async => 'Duka',
      );
      expect(await between.entries(), hasLength(1));

      await carryOn();
      await SpaceMoveRecovery(openSpace).run([personalSpaceId, 'duka']);
      await router.applyOwners();

      expect(await byId(personal, into), isNull);
      expect(await rows(duka), hasLength(1));
      expect((await byId(personal, out))!.categoryOverrideId, putIn);
      expect(await between.entries(), hasLength(1));
      // Run again: nothing more.
      expect(await router.applyOwners(), 0);
      expect(await rows(duka), hasLength(1));
    });

    test('Put money in stopped before the move: the next run moves it, '
        'and the move is saved once', () async {
      await seed();
      await own(pochi, 'duka');
      final (out, into) = await send(wallet1, pochiId);
      // The business cannot be written: the run stops before anything
      // there changes.
      await duka.customStatement(
        'CREATE TEMP TRIGGER stop_in BEFORE INSERT ON transactions '
        "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
      );

      await expectLater(router.applyOwners(), throwsA(anything));
      expect(await byId(personal, into), isNotNull);
      expect(await rows(duka), isEmpty);

      await duka.customStatement('DROP TRIGGER IF EXISTS stop_in');
      await router.applyOwners();

      expect(await byId(personal, into), isNull);
      expect(await rows(duka), hasLength(1));
      expect(
        (await byId(personal, out))!.categoryOverrideId,
        await ensureCategory(personal, putIntoBusinessSeed),
      );
      final between = BetweenOwnSpaces(
        personal,
        open: openSpace,
        nameOf: (_) async => 'Duka',
      );
      expect(await between.entries(), hasLength(1), reason: 'saved once');
    });

    test('a transfer one business owns, stopped between its two sides: the '
        'next run moves the other side and pairs them there', () async {
      await seed();
      await own(pochi, 'duka');
      await own(line2, 'duka');
      final (out, into) = await send(wallet2, pochiId, shillings: 900);
      await stopLeaving(into);

      await expectLater(router.applyOwners(), throwsA(anything));
      expect(await byId(personal, out), isNull, reason: 'out moved');

      await carryOn();
      await SpaceMoveRecovery(openSpace).run([personalSpaceId, 'duka']);
      await router.applyOwners();

      expect(await byId(personal, into), isNull);
      final moved = await rows(duka);
      expect(moved, hasLength(2));
      final o = moved.singleWhere(
        (r) => r.direction == TransactionDirection.outflow,
      );
      final i = moved.singleWhere(
        (r) => r.direction == TransactionDirection.inflow,
      );
      expect(o.transferPairId, i.id, reason: 'one transfer there');
      expect(i.transferPairId, o.id);
      expect(
        (await readPairEvidence(duka))[TransferPair(o.id, i.id)],
        PairEvidence.code,
      );
      final between = BetweenOwnSpaces(
        personal,
        open: openSpace,
        nameOf: (_) async => 'Duka',
      );
      expect(await between.together(), hasLength(1));
      // Run again: nothing more.
      expect(await router.applyOwners(), 0);
      expect(await rows(duka), hasLength(2));
    });
  });
}
