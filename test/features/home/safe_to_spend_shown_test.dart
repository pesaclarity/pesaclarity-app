// 0.8.0 took Safe to spend off Home for most people: the card read "Needs
// your messages and a budget in Plan." with no figure. Since E13 both of
// its figures start from one On hand, so one failure there took both, and
// `.value` hid it. Cases (a) to (e) show each figure with nothing failing.
//
// Phase 1, SB-11 (doc 23): a failure in what On hand reads (here, the lines
// not tracked) used to be swallowed, and On hand went on as if no line were
// left out, so Safe to spend showed a figure that could count money the
// person left out. Cases (a) to (e) used to run with that failure and
// expect a figure; they now run without it, and the last tests show that
// with it there is no figure: the balance reads as not known, and the
// failure is reported. Synthetic data only; amounts worked by hand in
// minor units.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/lifecycle/app_resumed.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/database/space_databases.dart';
import 'package:pesaclarity/src/domain/income/income_sources.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_safe_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

import '../../data/old_schema.dart';
import '../../helpers/spaces_harness.dart';

/// Monday 26 October 2026, 08:00 EAT.
final _now = DateTime.utc(2026, 10, 26, 5);

/// 00:00 EAT on [day] October 2026.
DateTime _oct(int day) => DateTime.utc(2026, 10, day - 1, 21);

/// A read that fails, standing for any failure in what On hand reads only
/// since 0.8.0.
final _failingUntracked = untrackedAccountIdsProvider.overrideWith(
  (ref) async => throw StateError('synthetic: lines not tracked unreadable'),
);

Future<int> _mpesa(AppDatabase db, {required int day, required int kes}) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: 'M-Pesa',
        type: AccountType.mpesa,
        openingDate: _oct(day),
        openingBalanceMinor: Value(kes * 100),
      ),
    );

/// A day-to-day budget of [kes] a month in Plan.
Future<void> _budget(AppDatabase db, int kes) async {
  final food = await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: 'Food',
          type: CategoryType.expense,
          isDailySpending: const Value(true),
        ),
      );
  await db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: 'Food',
          categoryId: Value(food),
          amountMinor: kes * 100,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026),
        ),
      );
}

ProviderContainer _container(AppDatabase db, {bool failing = false}) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
      if (failing) _failingUntracked,
    ],
    retry: (_, _) => null,
  );
  addTearDown(c.dispose);
  return c;
}

/// Home's Safe to spend once every figure behind it has settled.
Future<HomeSafe> _homeSafe(ProviderContainer c, IncomeSources sources) async {
  await c.read(incomeSourcesProvider.notifier).choose(sources.picked);
  c.listen(homeSafeProvider, (_, _) {});
  await Future.wait([
    c.read(untilNextMoneyProvider.future).then<void>((_) {}, onError: (_) {}),
  ]);
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return c.read(homeSafeProvider);
}

void main() {
  late List<FlutterErrorDetails> reported;
  late FlutterExceptionHandler? before;

  setUp(() {
    UserTimeZone.set(nairobiUtcOffset);
    reported = [];
    before = FlutterError.onError;
    FlutterError.onError = reported.add;
  });

  tearDown(() {
    FlutterError.onError = before;
    UserTimeZone.resetToDevice();
  });

  void expectReportedOnce() {
    expect(reported, hasLength(1));
    expect(reported.single.exception, isA<StateError>());
  }

  test(
    '(a) salary and a day-to-day budget: the monthly figure shows',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _mpesa(db, day: 1, kes: 50000);
      await _budget(db, 30000);

      final safe = await _homeSafe(
        _container(db),
        const IncomeSources({IncomeSource.salary}),
      );
      // No payday learnt, so the calendar month: KES 30,000 left over Monday
      // 26 to Saturday 31 October, 5 weekdays and 1 weekend day weighted
      // evenly with no history: KES 5,000 a day. KES 50,000 on hand does not
      // limit it.
      expect(safe.monthly, isNotNull);
      expect(safe.monthly!.leftTodayMinor, 500000);
      expect(safe.monthly!.onHandMinor, 5000000);
      expect(reported, isEmpty);
    },
  );

  test('(b) irregular income, no budget: until the next money shows', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _mpesa(db, day: 20, kes: 9000);

    final safe = await _homeSafe(
      _container(db),
      const IncomeSources({IncomeSource.business}),
    );
    // KES 9,000 on hand, 10% kept back (KES 900), over 30 days as six days
    // of history cannot give a usual day: KES 8,100 / 30 = KES 270.
    expect(safe.monthly, isNull);
    expect(safe.untilNext, isNotNull);
    expect(safe.untilNext!.onHandMinor, 900000);
    expect(safe.untilNext!.leftTodayMinor, 27000);
    expect(reported, isEmpty);
  });

  test(
    '(c) M-Pesa with Fuliza owed and a bank: until the next money shows',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final mpesa = await _mpesa(db, day: 20, kes: 2000);
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Bank',
              type: AccountType.bank,
              openingDate: _oct(20),
              openingBalanceMinor: const Value(400000),
              openingBalanceSource: const Value(BalanceSource.userSet),
            ),
          );
      // On 22 October KES 3,000 paid with KES 2,000 in M-Pesa: Fuliza lent
      // KES 1,000 and charged a KES 10 access fee, so KES 1,010 is owed.
      final paidAt = _oct(22).add(const Duration(hours: 13));
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: mpesa,
              occurredAt: paidAt,
              amountMinor: 300000,
              direction: TransactionDirection.outflow,
              source: TransactionSource.sms,
              receiptNo: const Value('TJA0000001'),
              balanceAfterMinor: const Value(0),
            ),
          );
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: mpesa,
              occurredAt: paidAt.add(const Duration(seconds: 20)),
              amountMinor: 100000,
              direction: TransactionDirection.inflow,
              kind: const Value(TransactionKind.fulizaDraw),
              feeMinor: const Value(1000),
              source: TransactionSource.sms,
              receiptNo: const Value('TJA0000001'),
              owedAfterMinor: const Value(101000),
            ),
          );

      final safe = await _homeSafe(
        _container(db),
        const IncomeSources({IncomeSource.business}),
      );
      // M-Pesa KES 0, less KES 1,010 owed, plus the bank's KES 4,000: KES
      // 2,990. 10% kept back (KES 299), over 30 days: KES 2,691 / 30 =
      // KES 89.70.
      expect(safe.untilNext, isNotNull);
      expect(safe.untilNext!.fulizaOwedMinor, 101000);
      expect(safe.untilNext!.onHandMinor, 299000);
      expect(safe.untilNext!.leftTodayMinor, 8970);
      expect(reported, isEmpty);
    },
  );

  test(
    '(d) upgraded from an older schema: until the next money shows',
    () async {
      final dir = Directory.systemTemp.createTempSync('safe_shown');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/space.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      await _mpesa(old, day: 20, kes: 9000);
      await takeBack(old, 92);
      await old.close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);

      final safe = await _homeSafe(
        _container(db),
        const IncomeSources({IncomeSource.business}),
      );
      // As (b), from the records 0.7.0 kept: KES 270.
      expect(safe.untilNext, isNotNull);
      expect(safe.untilNext!.leftTodayMinor, 27000);
      expect(reported, isEmpty);
    },
  );

  test('(e) with a Business space: Personal shows its own figure', () async {
    final personal = AppDatabase(NativeDatabase.memory());
    final business = AppDatabase(NativeDatabase.memory());
    addTearDown(personal.close);
    addTearDown(business.close);
    await _mpesa(personal, day: 20, kes: 9000);
    await _mpesa(business, day: 20, kes: 40000);

    final c = ProviderContainer(
      overrides: [
        activeSpaceIdProvider.overrideWith(ActiveSpaceId.new),
        activeSpaceStoreProvider.overrideWithValue(const NoActiveSpaceStore()),
        personalDatabaseProvider.overrideWithValue(personal),
        appDatabaseProvider.overrideWith(
          (ref) => ref.watch(activeSpaceIdProvider) == personalSpaceId
              ? personal
              : business,
        ),
        spaceDatabasesProvider.overrideWith(
          (ref) => TwoSpaceDatabases(ref, personal, business),
        ),
        clockProvider.overrideWithValue(() => _now),
        appResumedProvider.overrideWithValue(const Stream.empty()),
      ],
      retry: (_, _) => null,
    );
    addTearDown(c.dispose);

    final safe = await _homeSafe(
      c,
      const IncomeSources({IncomeSource.business}),
    );
    // Personal's KES 9,000 alone, as (b): KES 270. The business's
    // KES 40,000 is not Personal's.
    expect(safe.untilNext, isNotNull);
    expect(safe.untilNext!.onHandMinor, 900000);
    expect(safe.untilNext!.leftTodayMinor, 27000);
    expect(reported, isEmpty);
  });

  test('a figure that fails is reported, not hidden', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _mpesa(db, day: 20, kes: 9000);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
        untilNextMoneyProvider.overrideWith(
          (ref) async => throw StateError('synthetic: plan unreadable'),
        ),
      ],
      retry: (_, _) => null,
    );
    addTearDown(c.dispose);

    final safe = await _homeSafe(
      c,
      const IncomeSources({IncomeSource.business}),
    );
    // No figure to show, so the card keeps its caption; the failure goes
    // to crash reports instead of nowhere.
    expect(safe.monthly, isNull);
    expect(safe.untilNext, isNull);
    expectReportedOnce();
  });

  test('nothing failing: the same figure, nothing reported', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _mpesa(db, day: 20, kes: 9000);

    final safe = await _homeSafe(
      _container(db, failing: false),
      const IncomeSources({IncomeSource.business}),
    );
    expect(safe.untilNext!.leftTodayMinor, 27000);
    expect(reported, isEmpty);
  });

  test('the lines not tracked cannot be read: no figure, the balance is not '
      'known, and the failure is reported (SB-11)', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _mpesa(db, day: 20, kes: 9000);
    final c = _container(db, failing: true);

    final onHand = await c.read(onHandProvider.future);
    expect(onHand!.known, isFalse);
    expect(onHand.notRead, {OnHandGap.untrackedLines});

    final safe = await _homeSafe(
      c,
      const IncomeSources({IncomeSource.business}),
    );
    expect(safe.monthly, isNull);
    expect(safe.untilNext?.balanceUnknown ?? true, isTrue);
    expect(reported, isNotEmpty);
    expect(reported.every((r) => r.exception is StateError), isTrue);
  });

  test('a monthly budget waits too while the lines cannot be read', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _mpesa(db, day: 1, kes: 50000);
    await _budget(db, 30000);

    final safe = await _homeSafe(
      _container(db, failing: true),
      const IncomeSources({IncomeSource.salary}),
    );
    expect(safe.monthly?.leftTodayMinor, isNull);
    expect(reported, isNotEmpty);
  });
}
