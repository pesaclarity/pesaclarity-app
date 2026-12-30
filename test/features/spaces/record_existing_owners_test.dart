import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/line_routing.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/spaces/application/ownership_providers.dart';

void main() {
  late AppDatabase personal;
  late AppDatabase duka;
  late AccountOwnersRepository owners;
  late DriftAppSettingsRepository settings;
  const dukaSpace = Space(id: 'duka', name: 'Duka', kind: SpaceKind.business);
  final spaces = [Space.personal, dukaSpace];
  final now = DateTime.utc(2026, 12, 30, 9);

  Future<void> add(
    AppDatabase db,
    String name,
    AccountType type, {
    String? institution,
    String? reference,
  }) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: DateTime.utc(2026),
          institutionId: Value(institution),
          reference: Value(reference),
        ),
      );

  setUp(() async {
    personal = AppDatabase(NativeDatabase.memory());
    duka = AppDatabase(NativeDatabase.memory());
    owners = AccountOwnersRepository(personal);
    settings = DriftAppSettingsRepository(personal);
    await add(personal, 'M-Pesa', AccountType.mpesa, institution: 'mpesa');
    await add(personal, 'Cash', AccountType.cash);
    await add(
      duka,
      'Pochi la Biashara',
      AccountType.other,
      institution: 'mpesa',
      reference: 'pochi',
    );
  });

  tearDown(() async {
    await personal.close();
    await duka.close();
  });

  Future<int> record({bool dukaOpens = true}) => recordExistingOwners(
    owners: owners,
    settings: settings,
    spaces: spaces,
    open: (id) async {
      if (id == 'duka') {
        if (!dukaOpens) throw StateError('locked');
        return (duka, false);
      }
      return (personal, false);
    },
    lines: MpesaLines.empty,
    rules: const RoutingRules(),
    now: now,
  );

  test('each account is recorded as its space\'s, once', () async {
    expect(await record(), 2);
    final all = await owners.all();
    expect(
      {for (final o in all.values) o.identity.toString(): (o.state, o.spaceId)},
      {
        'wallet:mpesa': (OwnerState.exclusive, personalSpaceId),
        'pochi:1': (OwnerState.exclusive, 'duka'),
      },
    );
    // Recorded: not read again.
    expect(await record(), 0);
  });

  test('a space that cannot be opened is tried again next time', () async {
    expect(await record(dukaOpens: false), 1);
    expect(
      await owners.ownerOf(const AccountIdentity(IdentityKind.pochi, '1')),
      isNull,
    );
    expect(await record(), 1);
    expect(
      (await owners.ownerOf(const AccountIdentity(IdentityKind.pochi, '1')))!
          .spaceId,
      'duka',
    );
  });

  test('what the person said stands', () async {
    await owners.set(
      AccountOwner(
        identity: const AccountIdentity(IdentityKind.pochi, '1'),
        state: OwnerState.exclusive,
        spaceId: personalSpaceId,
        source: OwnerSource.user,
        confirmedAt: now,
      ),
      at: now,
    );
    await record();
    final pochi = await owners.ownerOf(
      const AccountIdentity(IdentityKind.pochi, '1'),
    );
    expect((pochi!.spaceId, pochi.source), (personalSpaceId, OwnerSource.user));
  });
}
