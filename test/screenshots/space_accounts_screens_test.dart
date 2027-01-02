// Space accounts (Phase 3, P4 and P5), for the accessibility check
// (tool/accessibility.sh): Space accounts grouped by space, the Space
// sheet, Move preview with money between spaces, Moves to check, the
// "Owner not confirmed" mark on a payment and Not yet sorted's new-account
// question; each at
// every text size, in light, dark and high contrast. Not marketing
// screenshots. Made-up accounts and payments: names, numbers and amounts
// are invented.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/account_owners_repository.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/move_outcome.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/spaces/application/space_accounts.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/spaces/presentation/space_accounts_screen.dart';

import '../domain/fixtures.dart';
import '../helpers/fake_app_lock.dart';
import '../helpers/test_app.dart';
import 'harness.dart';

final _now = eat(2026, 12, 30, 9, 41);
const _duka = Space(id: 'duka', name: 'Mama Duka', kind: SpaceKind.business);
const _pochi = AccountIdentity(IdentityKind.pochi, '1');
const _kcb = AccountIdentity(IdentityKind.bankAccount, 'kcb:0042');

class _Seeded {
  _Seeded() : personal = openTestDatabase(), duka = openTestDatabase();

  final AppDatabase personal;
  final AppDatabase duka;
  late int pochi;
  late int kcb;

  AccountOwnersRepository get owners => AccountOwnersRepository(personal);

  SpaceAccounts get service => SpaceAccounts(
    owners: owners,
    listed: () async => const [Space.personal, _duka],
    open: (id) async => (id == _duka.id ? duka : personal, false),
    nameOf: (id) async => id == _duka.id ? _duka.name : 'Personal',
    shareLine: (_, _) async {},
    now: () => _now,
  );

  Future<int> _account(String name, AccountType type, String reference) =>
      personal
          .into(personal.accounts)
          .insert(
            AccountsCompanion.insert(
              name: name,
              type: type,
              openingDate: eat(2026, 1, 1),
              institutionId: Value(type == AccountType.bank ? 'kcb' : 'mpesa'),
              reference: Value(reference),
            ),
          );

  var _receipt = 0;
  Future<int> _pay(
    int account,
    int shillings, {
    bool inflow = true,
    String? routeSource,
    int? balance,
    String name = 'JANE AKINYI',
  }) {
    _receipt++;
    return personal
        .into(personal.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: _now.subtract(Duration(days: 12 - _receipt)),
            amountMinor: kes(shillings),
            direction: inflow
                ? TransactionDirection.inflow
                : TransactionDirection.outflow,
            kind: Value(
              inflow ? TransactionKind.received : TransactionKind.sent,
            ),
            counterpartyName: Value(name),
            dedupeKey: Value('TQX00000$_receipt'),
            source: TransactionSource.sms,
            routeSource: Value(routeSource),
            balanceAfterMinor: Value(balance == null ? null : kes(balance)),
          ),
        );
  }

  Future<void> seed() async {
    await DriftAppSettingsRepository(personal).writeJson(
      SpacesController.settingsKey,
      spacesToJson(const [Space.personal, _duka]),
    );
    final wallet = await _account('M-Pesa', AccountType.mpesa, 'line:1');
    pochi = await _account('Pochi la Biashara', AccountType.other, 'pochi');
    kcb = await _account('KCB 0042', AccountType.bank, '0042');
    await _pay(pochi, 1200);
    await _pay(pochi, 350, inflow: false, name: 'WHOLESALE SUPPLIES');
    await _pay(pochi, 800, balance: 4650);
    await _pay(pochi, 500, routeSource: routeByUser);
    final out = await _pay(wallet, 2000, inflow: false, name: 'MAMA DUKA');
    final into = await _pay(pochi, 2000, name: 'DAN MWANGI');
    await DriftTransactionsRepository(personal)
        .saveTransferPairs([TransferPair(out, into)], evidence: .code);
    await _pay(kcb, 1700);
    await owners.set(
      const AccountOwner(
        identity: _kcb,
        state: OwnerState.unassigned,
        source: OwnerSource.inferred,
      ),
      at: eat(2026, 12, 2),
    );
  }

  List<Override> overrides() => [
    ...appLockOverrides(),
    appDatabaseProvider.overrideWithValue(personal),
    personalDatabaseProvider.overrideWithValue(personal),
    activeSpaceIdProvider.overrideWith(ActiveSpaceId.new),
    clockProvider.overrideWithValue(() => _now),
    spaceAccountsServiceProvider.overrideWithValue(service),
  ];
}

/// Lets database work started by a screen finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
  await settleFrames(tester);
}

void _shot(
  String name,
  Widget Function(_Seeded s) screen, {
  Future<void> Function(WidgetTester tester)? then,
}) {
  screenshot(name, (tester) async {
    final s = _Seeded();
    addTearDown(() async {
      await s.personal.close();
      await s.duka.close();
    });
    await tester.runAsync(s.seed);
    await tester.pumpWidget(
      ProviderScope(overrides: s.overrides(), child: shotApp(screen(s))),
    );
    await _settle(tester);
    await then?.call(tester);
    await snap(tester);
  });
}

Future<SpaceAccount> _listed(_Seeded s, AccountIdentity identity) async =>
    (await s.service.list(MpesaLines.empty))
        .singleWhere((a) => a.identity == identity);

void main() {
  _shot('space-accounts', (_) => const SpaceAccountsScreen());

  // Moves to check (D-41): one stopped with its copy changed, one with its
  // copy gone.
  screenshot('moves-to-check', (tester) async {
    final s = _Seeded();
    addTearDown(() async {
      await s.personal.close();
      await s.duka.close();
    });
    await tester.runAsync(s.seed);
    final moves = [
      StoppedMove(
        operationId: 'a1',
        fromSpaceId: personalSpaceId,
        toSpaceId: _duka.id,
        amountMinor: kes(4860),
        currency: 'KES',
        occurredAt: eat(2026, 12, 18, 10),
        name: 'JANE WANJIKU',
        reason: 'the copy changed since it was written',
        originalThere: true,
        copyThere: true,
      ),
      StoppedMove(
        operationId: 'a2',
        fromSpaceId: personalSpaceId,
        toSpaceId: _duka.id,
        amountMinor: kes(1200),
        currency: 'KES',
        occurredAt: eat(2026, 12, 21, 16),
        name: 'KAMAU SUPPLIES',
        reason: 'the copy is missing',
        originalThere: true,
        copyThere: false,
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...s.overrides(),
          stoppedMovesProvider.overrideWith((ref) async => moves),
        ],
        child: shotApp(const SpaceAccountsScreen()),
      ),
    );
    await _settle(tester);
    await snap(tester);
  });

  // An owner change cut short: not confirmed, with how far it got.
  screenshot('account-ownership-not-confirmed', (tester) async {
    final s = _Seeded();
    addTearDown(() async {
      await s.personal.close();
      await s.duka.close();
    });
    await tester.runAsync(() async {
      await s.seed();
      await s.owners.set(
        AccountOwner(
          identity: _pochi,
          state: OwnerState.exclusive,
          spaceId: _duka.id,
          source: OwnerSource.user,
          confirmedAt: _now,
        ),
        at: _now,
      );
      await s.owners.setPending(_pochi, pending: true);
      await DriftAppSettingsRepository(s.personal).writeJson(movingKey, {
        'accounts': [
          {
            'kind': _pochi.kindName,
            'value': _pochi.value,
            'to': _duka.id,
            'total': 9,
          },
        ],
      });
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: s.overrides(),
        child: shotApp(const SpaceAccountsScreen()),
      ),
    );
    await _settle(tester);
    expect(find.text('Not confirmed'), findsOneWidget);
    await snap(tester);
  });

  _shot(
    'space-sheet',
    (_) => const SpaceAccountsScreen(),
    then: (tester) async {
      await tester.tap(find.text('Pochi la Biashara'));
      await _settle(tester);
    },
  );

  screenshot('move-preview', (tester) async {
    final s = _Seeded();
    addTearDown(() async {
      await s.personal.close();
      await s.duka.close();
    });
    final account = (await tester.runAsync(() async {
      await s.seed();
      return _listed(s, _pochi);
    }))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: s.overrides(),
        child: shotApp(
          MovePreviewScreen(
            account: account,
            choice: const OwnerChoice.space('duka'),
            spaces: const [Space.personal, _duka],
          ),
        ),
      ),
    );
    await _settle(tester);
    await snap(tester);
  });

  _shot(
    'owner-not-confirmed',
    (s) => Scaffold(
      appBar: AppBar(title: const Text('Transaction')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [OwnerNotConfirmed(accountId: s.kcb)],
      ),
    ),
  );

  _shot(
    'new-account-ask',
    (_) => Scaffold(
      appBar: AppBar(title: const Text('Unclassified transactions')),
      body: ListView(children: const [NewAccountsAsk()]),
    ),
  );
}
