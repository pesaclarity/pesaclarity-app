import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/line_routing.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/spaces/application/ownership_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/routing_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

// Routing by who owns each account (P3: R-14, R-16, D-24, D-28).
// Synthetic payments: names, numbers and amounts are invented.

void main() {
  late AppDatabase personal;
  late AppDatabase duka;
  late AccountOwnersRepository owners;
  late RoutingRules rules;
  late SharedLineRouter router;
  const dukaSpace = Space(id: 'duka', name: 'Duka', kind: SpaceKind.business);
  final now = eat(2026, 12, 30);

  setUp(() {
    personal = openTestDatabase();
    duka = openTestDatabase();
    owners = AccountOwnersRepository(personal);
    rules = const RoutingRules();
    router = SharedLineRouter(
      personal: personal,
      moveFromPersonal: DriftSpaceMoveRepository(
        personal,
        (id) async => (duka, false),
      ),
      rules: () async => rules,
      remember: (key, spaceId) async => rules = rules.withPerson(key, spaceId),
      spaces: () async => [Space.personal, dukaSpace],
      owners: owners.all,
      now: () => now,
    );
  });

  tearDown(() async {
    await personal.close();
    await duka.close();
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
  Future<int> received(
    AppDatabase db,
    int accountId, {
    int daysAgo = 1,
    String? routeSource,
    String phone = '254700000001',
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: now.subtract(Duration(days: daysAgo)),
          amountMinor: kes(500),
          direction: TransactionDirection.inflow,
          kind: const Value(TransactionKind.received),
          counterpartyKind: const Value(PayeeIdentifierKind.phone),
          counterpartyValue: Value(phone),
          counterpartyName: const Value('JOHN DOE'),
          dedupeKey: Value('R${receipt++}'),
          source: TransactionSource.sms,
          routeSource: Value(routeSource),
        ),
      );

  Future<void> own(AccountIdentity identity, OwnerState state, String? to) =>
      owners.set(
        AccountOwner(
          identity: identity,
          state: state,
          spaceId: to,
          source: OwnerSource.user,
          confirmedAt: now,
        ),
        at: now,
      );

  Future<List<TransactionRecord>> rows(AppDatabase db) =>
      db.select(db.transactions).get();

  group('money follows its account\'s owner', () {
    test('every payment on a Pochi Duka owns moves there, however old, but '
        'what the person placed', () async {
      final pochi = await account(
        personal,
        'Pochi la Biashara',
        reference: 'pochi',
        type: AccountType.other,
      );
      await received(personal, pochi);
      await received(personal, pochi, daysAgo: 400);
      final placed = await received(personal, pochi, routeSource: 'user');
      await own(
        const AccountIdentity(IdentityKind.pochi, '1'),
        OwnerState.exclusive,
        'duka',
      );

      expect(await router.applyRules(), 2);
      expect((await rows(personal)).map((r) => r.id), [placed]);
      final moved = await rows(duka);
      expect(moved, hasLength(2));
      expect(moved.map((r) => r.routeSource).toSet(), {routeByAccount});
      // Run again: nothing more moves.
      expect(await router.applyRules(), 0);
      expect(await rows(duka), hasLength(2));
    });

    test('one the person moves back to Personal stays there', () async {
      final pochi = await account(
        personal,
        'Pochi la Biashara',
        reference: 'pochi',
        type: AccountType.other,
      );
      await received(personal, pochi);
      await own(
        const AccountIdentity(IdentityKind.pochi, '1'),
        OwnerState.exclusive,
        'duka',
      );
      await router.applyRules();
      final inDuka = (await rows(duka)).single;
      await DriftSpaceMoveRepository(
        duka,
        (id) async => (personal, false),
        sourceSpaceId: 'duka',
      ).move(inDuka.id, personalSpaceId);
      final back = (await rows(personal)).single;
      expect(back.routeSource, routeByUser);
      expect(await router.applyRules(), 0);
      expect((await rows(personal)).single.id, back.id);
    });

    test('nothing moves for an account Personal owns, one shared, one '
        'nobody owns yet, or one owned by a space no longer here', () async {
      final line1 = await account(personal, 'M-Pesa', reference: 'line:1');
      final line2 = await account(personal, 'M-Pesa 2', reference: 'line:2');
      final ncba = await account(
        personal,
        'NCBA',
        institution: 'ncba',
        reference: '1002',
        type: AccountType.bank,
      );
      final pochi = await account(
        personal,
        'Pochi la Biashara',
        reference: 'pochi:2',
        type: AccountType.other,
      );
      for (final id in [line1, line2, ncba, pochi]) {
        await received(personal, id);
      }
      await own(
        const AccountIdentity(IdentityKind.line, '1'),
        OwnerState.exclusive,
        personalSpaceId,
      );
      await own(
        const AccountIdentity(IdentityKind.line, '2'),
        OwnerState.shared,
        'duka',
      );
      await own(
        const AccountIdentity(IdentityKind.bankAccount, 'ncba:1002'),
        OwnerState.unassigned,
        null,
      );
      await own(
        const AccountIdentity(IdentityKind.pochi, '2'),
        OwnerState.exclusive,
        'gone',
      );
      expect(await router.applyOwners(), 0);
      expect(await rows(personal), hasLength(4));
      expect(await rows(duka), isEmpty);
    });
  });

  group('answers are kept on the payment', () {
    setUp(() => rules = const RoutingRules(sharedLines: {'mpesa': 'duka'}));

    test('"Personal" is kept as the person\'s choice; a rule learnt later '
        'never moves it', () async {
      final mpesa = await account(personal, 'M-Pesa');
      final id = await received(personal, mpesa);
      final [question] = await router.pending('duka');
      await router.answer(
        question,
        businessId: 'duka',
        forBusiness: false,
        always: false,
      );
      expect((await rows(personal)).single.routeSource, routeByUser);
      rules = rules.withPerson('phone:254700000001', 'duka');
      expect(await router.applyRules(), 0);
      expect((await rows(personal)).single.id, id);
      expect(await router.pending('duka'), isEmpty);
    });

    test('a rule applies to payments older than 30 days, and says so on '
        'what it keeps', () async {
      final mpesa = await account(personal, 'M-Pesa');
      await received(personal, mpesa, daysAgo: 90);
      await received(personal, mpesa, daysAgo: 90, phone: '254700000002');
      rules = rules
          .withPerson('phone:254700000001', 'duka')
          .withPerson('phone:254700000002', personalSpaceId);
      expect(await router.applyRules(), 2);
      expect((await rows(duka)).single.routeSource, routeByRule);
      expect((await rows(personal)).single.routeSource, routeByRule);
      // Decided: not read again.
      expect(await router.applyRules(), 0);
    });

    test(
      'a business sale the person sends is kept as their choice there',
      () async {
        final mpesa = await account(personal, 'M-Pesa');
        await received(personal, mpesa);
        final [question] = await router.pending('duka');
        await router.answer(
          question,
          businessId: 'duka',
          forBusiness: true,
          always: false,
        );
        expect((await rows(duka)).single.routeSource, routeByUser);
      },
    );
  });

  group('no question on an account the business owns outright (R-16)', () {
    late OwnAccountAsker asker;
    late int till;

    setUp(() async {
      asker = OwnAccountAsker(
        business: duka,
        businessId: 'duka',
        moves: DriftSpaceMoveRepository(duka, (id) async => (personal, false)),
        rules: () async => rules,
        remember: (key, spaceId) async {},
        owners: owners.all,
        now: () => now,
      );
      till = await account(duka, 'M-Pesa', reference: 'line:3');
      await duka
          .into(duka.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: till,
              occurredAt: now.subtract(const Duration(days: 1)),
              amountMinor: kes(800),
              direction: TransactionDirection.outflow,
              kind: const Value(TransactionKind.sent),
              counterpartyKind: const Value(PayeeIdentifierKind.phone),
              counterpartyValue: const Value('254700000005'),
              counterpartyName: const Value('JANE DOE'),
              source: TransactionSource.sms,
            ),
          );
    });

    test('asked while nobody says who owns it', () async {
      expect(await asker.pending(), hasLength(1));
    });

    test('not asked once Duka owns it outright', () async {
      await own(
        const AccountIdentity(IdentityKind.line, '3'),
        OwnerState.exclusive,
        'duka',
      );
      expect(await asker.pending(), isEmpty);
    });
  });

  group('accounts found after the first pass (D-24)', () {
    late DriftAppSettingsRepository settings;

    setUp(() async {
      settings = DriftAppSettingsRepository(personal);
      await settings.writeJson(existingOwnersKey, {
        'spaces': [personalSpaceId, 'duka'],
      });
    });

    Future<int> found(String spaceId, AppDatabase db) => recordFoundOwners(
      owners: owners,
      settings: settings,
      spaces: [Space.personal, dukaSpace],
      spaceId: spaceId,
      db: db,
      lines: MpesaLines.empty,
      rules: const RoutingRules(sharedLines: {'equity': 'duka'}),
      now: now,
    );

    test('one found in Personal is nobody\'s yet; one shared by the rules '
        'is shared; one found in a business is the business\'s', () async {
      await account(
        personal,
        'NCBA',
        institution: 'ncba',
        reference: '1002',
        type: AccountType.bank,
      );
      await account(
        personal,
        'Equity',
        institution: 'equity',
        reference: '4821',
        type: AccountType.bank,
      );
      await account(
        duka,
        'KCB',
        institution: 'kcb',
        reference: '7001',
        type: AccountType.bank,
      );
      expect(await found(personalSpaceId, personal), 2);
      expect(await found('duka', duka), 1);
      final all = await owners.all();
      AccountOwner of(String v) =>
          all[AccountIdentity(IdentityKind.bankAccount, v)]!;
      expect(
        (of('ncba:1002').state, of('ncba:1002').spaceId),
        (OwnerState.unassigned, null),
      );
      expect(of('ncba:1002').countsIn, personalSpaceId);
      expect(
        (of('equity:4821').state, of('equity:4821').spaceId),
        (OwnerState.shared, 'duka'),
      );
      expect(
        (of('kcb:7001').state, of('kcb:7001').spaceId),
        (OwnerState.exclusive, 'duka'),
      );
      expect(all.values.every((o) => o.source == OwnerSource.inferred), isTrue);
      // Once is enough.
      expect(await found(personalSpaceId, personal), 0);
    });

    test(
      'nothing is recorded before the first pass has read the space',
      () async {
        await settings.writeJson(existingOwnersKey, {'spaces': <String>[]});
        await account(personal, 'NCBA', institution: 'ncba', reference: '1');
        expect(await found(personalSpaceId, personal), 0);
      },
    );
  });
}
