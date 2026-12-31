import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';

void main() {
  AccountIdentity? identity(
    String? institution,
    String? reference, {
    String? product,
    AccountType type = AccountType.mpesa,
  }) => identityOfAccount(
    institutionId: institution,
    reference: reference,
    product: product,
    type: type,
  );

  test('each account read from messages has one identity', () {
    expect(
      identity('mpesa', 'line:2'),
      const AccountIdentity(IdentityKind.line, '2'),
    );
    expect(
      identity('mpesa', null),
      const AccountIdentity(IdentityKind.wallet, 'mpesa'),
    );
    // The old Pochi is line 1's (D-27).
    expect(
      identity('mpesa', 'pochi'),
      const AccountIdentity(IdentityKind.pochi, '1'),
    );
    expect(
      identity('mpesa', 'pochi:2'),
      const AccountIdentity(IdentityKind.pochi, '2'),
    );
    expect(
      identity(
        'mpesa',
        null,
        product: 'mshwari',
        type: AccountType.moneyMarket,
      ),
      const AccountIdentity(IdentityKind.product, 'mshwari'),
    );
    // A savings product is its product and line (HX-20, D-31): line 2's
    // M-Shwari is its own; the account with no line keeps `mshwari`.
    expect(
      identity(
        null,
        'mshwari:2',
        product: 'mshwari',
        type: AccountType.moneyMarket,
      ),
      const AccountIdentity(IdentityKind.product, 'mshwari:2'),
    );
    expect(
      identity('equity', '4821', type: AccountType.bank),
      const AccountIdentity(IdentityKind.bankAccount, 'equity:4821'),
    );
    expect(
      identity('airtel', null, type: AccountType.other),
      const AccountIdentity(IdentityKind.wallet, 'airtel'),
    );
    // Cash, or an account added by hand, is its space's alone.
    expect(identity(null, null, type: AccountType.cash), isNull);
  });

  group('existingOwners', () {
    const duka = Space(
      id: 'duka',
      name: 'Duka',
      kind: SpaceKind.business,
      tills: ['521521'],
    );
    const consulting = Space(
      id: 'consulting',
      name: 'Consulting',
      kind: SpaceKind.business,
    );
    final spaces = [Space.personal, duka, consulting];

    AccountOwner? of(List<AccountOwner> owners, IdentityKind kind, String v) =>
        owners.where((o) => o.identity == AccountIdentity(kind, v)).firstOrNull;

    test('every account stays with the space it is in; nothing moves', () {
      final owners = existingOwners(
        lines: const [
          ('1', personalSpaceId, null),
          ('2', personalSpaceId, 'duka'),
        ],
        shared: const {'equity': 'consulting'},
        channels: const {
          'mpesa#1': ({'paybill:400700': 'consulting'}, 'duka'),
        },
        spaces: spaces,
        accountsBySpace: {
          personalSpaceId: const [
            (
              institutionId: 'mpesa',
              reference: 'line:1',
              product: null,
              type: AccountType.mpesa,
            ),
            (
              institutionId: 'mpesa',
              reference: 'line:2',
              product: null,
              type: AccountType.mpesa,
            ),
            (
              institutionId: 'mpesa',
              reference: 'pochi',
              product: null,
              type: AccountType.other,
            ),
            (
              institutionId: 'equity',
              reference: '4821',
              product: null,
              type: AccountType.bank,
            ),
            (
              institutionId: 'mpesa',
              reference: null,
              product: 'ziidi',
              type: AccountType.moneyMarket,
            ),
            (
              institutionId: null,
              reference: null,
              product: null,
              type: AccountType.cash,
            ),
          ],
          'consulting': const [
            (
              institutionId: 'ncba',
              reference: '1002',
              product: null,
              type: AccountType.bank,
            ),
          ],
        },
      );
      OwnerState? state(IdentityKind k, String v) => of(owners, k, v)?.state;
      String? space(IdentityKind k, String v) => of(owners, k, v)?.spaceId;

      expect(
        (state(IdentityKind.line, '1'), space(IdentityKind.line, '1')),
        (OwnerState.exclusive, personalSpaceId),
      );
      // Line 2 is read in Personal and its business asks about it.
      expect(
        (state(IdentityKind.line, '2'), space(IdentityKind.line, '2')),
        (OwnerState.shared, 'duka'),
      );
      // Named on a space, or on a line, before the account: the space's.
      expect(space(IdentityKind.till, '521521'), 'duka');
      expect(space(IdentityKind.paybill, '400700'), 'consulting');
      expect(space(IdentityKind.pochi, '1'), 'duka');
      // Equity is shared with Consulting by the rules.
      expect(
        (
          state(IdentityKind.bankAccount, 'equity:4821'),
          space(IdentityKind.bankAccount, 'equity:4821'),
        ),
        (OwnerState.shared, 'consulting'),
      );
      expect(space(IdentityKind.product, 'ziidi'), personalSpaceId);
      expect(space(IdentityKind.bankAccount, 'ncba:1002'), 'consulting');
      expect(owners.every((o) => o.source == OwnerSource.existing), isTrue);
      // Cash has no identity; one owner per identity.
      expect(owners.length, 8);
      expect(owners.map((o) => o.identity).toSet().length, owners.length);
    });

    test('a space no longer on the phone owns nothing', () {
      final owners = existingOwners(
        lines: const [('1', 'gone', null)],
        shared: const {},
        channels: const {
          'mpesa': ({'till:1': 'gone'}, 'gone'),
        },
        spaces: [Space.personal],
        accountsBySpace: const {},
      );
      expect(owners, isEmpty);
    });

    test('a Space marked as having the Pochi owns line 1\'s Pochi', () {
      final owners = existingOwners(
        lines: const [],
        shared: const {},
        channels: const {},
        spaces: [
          Space.personal,
          const Space(
            id: 'duka',
            name: 'Duka',
            kind: SpaceKind.business,
            pochi: true,
          ),
        ],
        accountsBySpace: {
          personalSpaceId: const [
            (
              institutionId: 'mpesa',
              reference: 'pochi',
              product: null,
              type: AccountType.other,
            ),
          ],
        },
      );
      expect(owners.single.spaceId, 'duka');
    });
  });
}
