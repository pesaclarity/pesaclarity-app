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
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';
import 'package:pesaclarity/src/domain/spaces/account_ownership.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/spaces/application/space_accounts.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/spaces/presentation/space_accounts_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/fake_app_lock.dart';
import '../../helpers/test_app.dart';

// Space accounts, the Space sheet, Move preview with Undo, and Not yet
// sorted's question for a new account (P4). Synthetic data only.

const _duka = Space(id: 'duka', name: 'Duka', kind: SpaceKind.business);
final _now = eat(2026, 12, 30);

class _Spaces {
  _Spaces() : personal = openTestDatabase(), duka = openTestDatabase();

  final AppDatabase personal;
  final AppDatabase duka;

  AccountOwnersRepository get owners => AccountOwnersRepository(personal);

  Future<void> close() async {
    await personal.close();
    await duka.close();
  }

  List<Override> overrides() => [
    ...appLockOverrides(),
    appDatabaseProvider.overrideWithValue(personal),
    personalDatabaseProvider.overrideWithValue(personal),
    activeSpaceIdProvider.overrideWith(ActiveSpaceId.new),
    clockProvider.overrideWithValue(() => _now),
    spaceAccountsServiceProvider.overrideWithValue(
      SpaceAccounts(
        owners: owners,
        listed: () async => const [Space.personal, _duka],
        open: (id) async => (id == 'duka' ? duka : personal, false),
        nameOf: (id) async => id == 'duka' ? 'Duka' : 'Personal',
        shareLine: (_, _) async {},
        now: () => _now,
      ),
    ),
  ];

  Future<int> seed() async {
    await DriftAppSettingsRepository(personal).writeJson(
      SpacesController.settingsKey,
      spacesToJson(const [Space.personal, _duka]),
    );
    final pochi = await personal
        .into(personal.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Pochi la Biashara',
            type: AccountType.other,
            openingDate: eat(2026, 1, 1, 0),
            institutionId: const Value('mpesa'),
            reference: const Value('pochi'),
          ),
        );
    for (final (i, (shillings, inflow, source, balance)) in [
      (1000, true, null, null),
      (300, false, null, null),
      (200, true, null, 900),
      (500, true, routeByUser, null),
    ].indexed) {
      await personal
          .into(personal.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: pochi,
              occurredAt: _now.subtract(Duration(days: 9 - i)),
              amountMinor: kes(shillings),
              direction: inflow
                  ? TransactionDirection.inflow
                  : TransactionDirection.outflow,
              kind: Value(
                inflow ? TransactionKind.received : TransactionKind.sent,
              ),
              counterpartyKind: const Value(PayeeIdentifierKind.phone),
              counterpartyValue: const Value('254700000001'),
              counterpartyName: const Value('JOHN DOE'),
              dedupeKey: Value('R$i'),
              source: TransactionSource.sms,
              routeSource: Value(source),
              balanceAfterMinor: Value(balance == null ? null : kes(balance)),
            ),
          );
    }
    return pochi;
  }
}

Future<void> _show(WidgetTester tester, _Spaces s, Widget home) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: s.overrides(),
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await settleFrames(tester);
}

/// Lets the database work a tap started finish, until [done].
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 50 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  await settleFrames(tester);
}

void main() {
  testAppWidgets('a move that stopped is listed under Moves to check, and '
      'Keep in Personal settles it (D-41)', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    Future<(AppDatabase, bool)> open(String id) async =>
        (id == 'duka' ? s.duka : s.personal, false);
    final recovery = SpaceMoveRecovery(open);
    await tester.runAsync(() async {
      await s.seed();
      final first = await s.personal.select(s.personal.transactions).get();
      await s.personal.customStatement(
        'CREATE TEMP TRIGGER stop_delete BEFORE DELETE ON transactions '
        "BEGIN SELECT RAISE(ABORT, 'stopped'); END",
      );
      try {
        await DriftSpaceMoveRepository(
          s.personal,
          open,
        ).move(first.first.id, 'duka');
      } on Object {
        // Cut short after the copy, as the test means.
      }
      await s.personal.customStatement('DROP TRIGGER stop_delete');
      await s.duka.customStatement('DELETE FROM transactions');
      await recovery.run([personalSpaceId, 'duka']);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...s.overrides(),
          spaceMoveRecoveryProvider.overrideWithValue(recovery),
          stoppedMovesProvider.overrideWith(
            (ref) => ref.watch(spaceMoveRecoveryProvider).stopped(['duka']),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SpaceAccountsScreen(),
        ),
      ),
    );
    await _until(
      tester,
      () => find.text('Moves to check').evaluate().isNotEmpty,
    );

    expect(find.text('Moves to check'), findsOneWidget);
    expect(find.text('JOHN DOE'), findsOneWidget);
    expect(
      find.text('The copy in Duka is gone. It counts in Personal.'),
      findsOneWidget,
    );
    expect(find.text('Use the copy'), findsNothing, reason: 'no copy left');
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Keep in Personal'));
    await _until(tester, () => find.text('Moves to check').evaluate().isEmpty);

    expect(find.text('Moves to check'), findsNothing);
    final kept = await tester.runAsync(
      () => s.personal.select(s.personal.transactions).get(),
    );
    expect(kept, hasLength(4), reason: 'nothing removed');
  });

  testAppWidgets('lists the account under Personal; the sheet and preview '
      'move it to Duka, and Undo brings it back', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    await tester.runAsync(s.seed);
    await _show(tester, s, const SpaceAccountsScreen());

    expect(find.text('Account ownership'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Pochi la Biashara'), findsOneWidget);

    await tester.tap(find.text('Pochi la Biashara'));
    await settleFrames(tester);
    expect(find.text('Space'), findsOneWidget);
    expect(find.text('No space yet'), findsOneWidget);
    // A Pochi is one space's: it cannot be shared by the rules.
    expect(find.text('Shared'), findsNothing);
    final preview = find.byKey(const Key('space-sheet-preview'));
    expect(tester.widget<FilledButton>(preview).onPressed, isNull);
    await tester.tap(find.text('Duka'));
    await tester.pump();
    await tester.tap(preview);
    await settleFrames(tester);

    expect(find.text('Move to Duka'), findsOneWidget);
    expect(find.text('From Personal'), findsOneWidget);
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('1,200.00'), findsOneWidget);
    expect(find.text('-300.00'), findsOneWidget);
    expect(find.text('Your earlier choices'), findsOneWidget);
    expect(find.text('KES 900.00'), findsOneWidget);
    expect(find.text('Matches'), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('preview-move')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('preview-move')));
    await _until(tester, () => find.text('Undo').evaluate().isNotEmpty);
    expect(find.text('Move to Duka'), findsNothing);
    expect(find.text('Pochi la Biashara now counts in Duka.'), findsOneWidget);
    final moved = await tester.runAsync(
      () => s.duka.select(s.duka.transactions).get(),
    );
    expect(moved, hasLength(3));
    expect(find.text('Duka · Business'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    // Nothing on screen says it is done: give the work its time.
    await _until(tester, () => false);
    final back = await tester.runAsync(
      () => s.personal.select(s.personal.transactions).get(),
    );
    expect(back, hasLength(4));
    expect(await tester.runAsync(() => s.owners.ownerOf(_pochi)), isNull);
  });

  testAppWidgets('an account Duka keeps moves to Personal from Duka, with '
      "the preview counting Duka's payments (HX-4)", (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    await tester.runAsync(() async {
      await s.seed();
      final kcb = await s.duka
          .into(s.duka.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'KCB',
              type: AccountType.bank,
              openingDate: eat(2026, 1, 1, 0),
              institutionId: const Value('kcb'),
              reference: const Value('7001'),
            ),
          );
      for (final (i, (shillings, inflow)) in [
        (2500, true),
        (400, false),
      ].indexed) {
        await s.duka
            .into(s.duka.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: kcb,
                occurredAt: _now.subtract(Duration(days: 5 - i)),
                amountMinor: kes(shillings),
                direction: inflow
                    ? TransactionDirection.inflow
                    : TransactionDirection.outflow,
                dedupeKey: Value('K$i'),
                source: TransactionSource.sms,
                balanceAfterMinor: Value(i == 1 ? kes(2100) : null),
              ),
            );
      }
    });
    await _show(tester, s, const SpaceAccountsScreen());

    await tester.tap(find.text('KCB'));
    await settleFrames(tester);
    await tester.tap(
      find.byKey(const Key('space-choice-exclusive-$personalSpaceId')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('space-sheet-preview')));
    await settleFrames(tester);

    expect(find.text('Move to Personal'), findsOneWidget);
    expect(find.text('From Duka'), findsOneWidget);
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('2,500.00'), findsOneWidget);
    expect(find.text('-400.00'), findsOneWidget);
    expect(find.text('KES 2,100.00'), findsOneWidget);
    expect(find.text('Move 2'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('preview-move')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('preview-move')));
    await _until(tester, () => find.text('Undo').evaluate().isNotEmpty);
    expect(find.text('KCB now counts in Personal.'), findsOneWidget);
    final moved = await tester.runAsync(
      () => s.personal.select(s.personal.transactions).get(),
    );
    // Pochi's four, and KCB's two from Duka.
    expect(moved, hasLength(6));
    final left = await tester.runAsync(
      () => s.duka.select(s.duka.transactions).get(),
    );
    expect(left, isEmpty);
  });

  testAppWidgets('a new account is asked about once: Duka moves its money '
      'in there', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    await tester.runAsync(() async {
      await s.seed();
      await s.owners.set(
        const AccountOwner(
          identity: _pochi,
          state: OwnerState.unassigned,
          source: OwnerSource.inferred,
        ),
        at: eat(2026, 12, 2),
      );
    });
    await _show(
      tester,
      s,
      const Scaffold(body: SingleChildScrollView(child: NewAccountsAsk())),
    );
    await _until(tester, () => find.text('New account').evaluate().isNotEmpty);

    expect(find.text('New account'), findsOneWidget);
    expect(find.text('3 payments in'), findsOneWidget);
    expect(find.text('1,700.00'), findsOneWidget);
    await tester.tap(find.byKey(Key('new-account-$_pochi-business')));
    await _until(tester, () => find.text('New account').evaluate().isEmpty);

    expect(find.text('New account'), findsNothing);
    final owner = await tester.runAsync(() => s.owners.ownerOf(_pochi));
    expect((owner!.spaceId, owner.source), ('duka', OwnerSource.user));
    final moved = await tester.runAsync(
      () => s.duka.select(s.duka.transactions).get(),
    );
    expect(moved, hasLength(3));
  });

  testAppWidgets('a send from Personal to the Pochi shows under Between '
      'spaces as Put money in (P5)', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    await tester.runAsync(() async {
      final pochi = await s.seed();
      final wallet = await s.personal
          .into(s.personal.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa line 1',
              type: AccountType.mpesa,
              openingDate: eat(2026, 1, 1, 0),
              institutionId: const Value('mpesa'),
              reference: const Value('line:1'),
            ),
          );
      Future<int> side(int account, TransactionDirection direction) => s
          .personal
          .into(s.personal.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: _now.subtract(const Duration(days: 2)),
              amountMinor: kes(1500),
              direction: direction,
              dedupeKey: Value('S${direction.name}'),
              source: TransactionSource.sms,
            ),
          );
      final out = await side(wallet, TransactionDirection.outflow);
      final into = await side(pochi, TransactionDirection.inflow);
      await DriftTransactionsRepository(s.personal)
          .saveTransferPairs([TransferPair(out, into)], evidence: .code);
    });
    await _show(tester, s, const SpaceAccountsScreen());

    await tester.tap(find.text('Pochi la Biashara'));
    await settleFrames(tester);
    await tester.tap(find.text('Duka'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('space-sheet-preview')));
    await settleFrames(tester);

    expect(find.text('Between spaces'), findsOneWidget);
    expect(find.text('Put money in'), findsOneWidget);
    expect(find.text('1 send from Personal'), findsOneWidget);
    expect(find.text('1,500.00'), findsOneWidget);
    // Three payments plus the send: never counted twice.
    expect(find.text('Move 4'), findsOneWidget);
  });

  testAppWidgets('a payment on an account with no space says Owner not '
      'confirmed, and Choose opens the Space sheet', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    late int pochi;
    await tester.runAsync(() async {
      pochi = await s.seed();
      await s.owners.set(
        const AccountOwner(
          identity: _pochi,
          state: OwnerState.unassigned,
          source: OwnerSource.inferred,
        ),
        at: eat(2026, 12, 2),
      );
    });
    await _show(tester, s, Scaffold(body: OwnerNotConfirmed(accountId: pochi)));
    await _until(
      tester,
      () => find.text('Owner not confirmed').evaluate().isNotEmpty,
    );

    expect(find.text('Owner not confirmed'), findsOneWidget);
    expect(
      find.text('Pochi la Biashara counts in Personal for now'),
      findsOneWidget,
    );
    await tester.tap(find.text('Choose'));
    await settleFrames(tester);
    expect(find.text('No space yet'), findsOneWidget);
    expect(find.text('Duka'), findsOneWidget);
  });

  testAppWidgets('an owner change not confirmed says how far it got, with '
      'the note', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    await tester.runAsync(() async {
      await s.seed();
      await s.owners.set(
        AccountOwner(
          identity: _pochi,
          state: OwnerState.exclusive,
          spaceId: 'duka',
          source: OwnerSource.user,
          confirmedAt: _now,
        ),
        at: _now,
      );
      await s.owners.setPending(_pochi, pending: true);
      // Cut short after two of five moved: three are still in Personal.
      await DriftAppSettingsRepository(s.personal).writeJson(movingKey, {
        'accounts': [
          {
            'kind': _pochi.kindName,
            'value': _pochi.value,
            'to': 'duka',
            'total': 5,
          },
        ],
      });
    });
    await _show(tester, s, const SpaceAccountsScreen());
    await _until(
      tester,
      () => find.text('Not confirmed').evaluate().isNotEmpty,
    );

    expect(find.text('Duka · Business'), findsOneWidget);
    expect(find.text('Not confirmed'), findsOneWidget);
    expect(find.text('Moving 2 of 5 transactions'), findsOneWidget);
    expect(find.byKey(const Key('ownership-confirmed-note')), findsOneWidget);
  });

  testAppWidgets('with every owner confirmed there is no note', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    await tester.runAsync(s.seed);
    await _show(tester, s, const SpaceAccountsScreen());
    expect(find.text('Pochi la Biashara'), findsOneWidget);
    expect(find.text('Not confirmed'), findsNothing);
    expect(find.byKey(const Key('ownership-confirmed-note')), findsNothing);
  });

  test('how far a move got is said in full', () {
    expect(movingNote(12, 40), 'Moving 12 of 40 transactions');
    expect(movingNote(0, 1), 'Moving 0 of 1 transaction');
  });

  testAppWidgets('an account with its space says nothing', (tester) async {
    final s = _Spaces();
    addTearDown(s.close);
    late int pochi;
    await tester.runAsync(() async => pochi = await s.seed());
    await _show(tester, s, Scaffold(body: OwnerNotConfirmed(accountId: pochi)));
    await _until(tester, () => false);

    expect(find.text('Owner not confirmed'), findsNothing);
  });

  group('Move preview wording', () {
    test('what holds a payment, and Unlink only where the person can', () {
      expect(
        heldNote(['an invoice payment']),
        'Held by an invoice. Unlink it first.',
      );
      expect(
        heldNote([
          'an invoice payment',
          "a client's receipt",
          'an invoice payment',
        ]),
        "Held by an invoice or a client's receipt. Unlink them first.",
      );
      expect(heldNote(['a savings account']), 'Held by a savings account.');
    });

    test('categories not in the space, by name up to three', () {
      expect(
        missingCategoryNote(['Stall rent', 'Stall rent'], 'Duka'),
        'Your category Stall rent is not in Duka',
      );
      expect(
        missingCategoryNote(['A', 'B', 'C'], 'Duka'),
        'Your categories A, B and C are not in Duka',
      );
      expect(
        missingCategoryNote(['A', 'B', 'C', 'D'], 'Duka'),
        '4 of your categories are not in Duka',
      );
    });
  });
}

const _pochi = AccountIdentity(IdentityKind.pochi, '1');
