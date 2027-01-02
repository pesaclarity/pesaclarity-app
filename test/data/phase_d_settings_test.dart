// Phase D, D4 (DB-42, DB-43, C7), version 102: the money facts the
// settings held as JSON move into tables of their own, and every reader
// reads the tables: rates (each day's, the latest and the person's own) as
// exact integer ratios, own-move answers, Plan's carried arrears, goals
// kept aside, and the likely matches the person turned down. The settings
// stayed and were written for a while, so a file taken back to version 101
// read what it always read; version 115 (HX-40) stopped that for carried
// arrears and goals kept aside, and version 116 for the rest. Synthetic
// data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exact_rate.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_answers.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_store.dart';
import 'package:pesaclarity/src/data/repositories/stored_currency.dart';
import 'package:pesaclarity/src/domain/goals/goals_aside.dart';
import 'package:pesaclarity/src/domain/plan/month_snapshot.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'old_schema.dart';
import 'phase_d_schema.dart';

const _currencySettings = {
  'base': 'KES',
  'chosen': true,
  'ownRates': {'GBP': 0.0061},
};

final _latest = {
  'base': 'KES',
  'rates': {'KES': 1, 'USD': 0.0077519, 'EUR': 0.0071, 'UGX': 28.75},
  'fetchedAt': DateTime.utc(2026, 12, 20, 6).toIso8601String(),
};

Map<String, Object?> _day(int day, double usd) => {
  'base': 'KES',
  'rates': {'KES': 1, 'USD': usd, 'EUR': 0.007},
  'fetchedAt': DateTime.utc(2026, 11, day, 6).toIso8601String(),
};

const _answers = {'accounts:1>2': true, 'phone:0700000001': false};

final _arrears = [
  {
    'item': 11,
    'month': 202612,
    'name': 'Rent',
    'category': 4,
    'frozen': 2500000,
    'left': 1000000,
  },
  {
    'item': null,
    'month': 202612,
    'name': 'Water',
    'category': 5,
    'frozen': 150000,
    'left': 0,
  },
];

const _keptAside = {
  'goals': {
    '3': {'gap': 500000, 'seenDip': 0},
    '8': {'gap': 0, 'seenDip': 120000},
  },
};

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('v102_d4');
    file = File('${dir.path}/space.sqlite');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// A version-101 file whose settings hold every money fact D4 moves.
  /// With [keep], those tables are left in place (and [setup] runs on the
  /// raw file before it closes).
  Future<void> version101({void Function(raw.Database)? setup}) async {
    final db = AppDatabase(NativeDatabase(file));
    final settings = DriftAppSettingsRepository(db);
    await settings.writeJson(currencySettingsKey, _currencySettings);
    await settings.writeJson(currencyRatesKey, _latest);
    for (final (day, usd) in [(3, 0.0077), (17, 0.0078125)]) {
      await db
          .into(db.rateSnapshots)
          .insert(
            RateSnapshotsCompanion.insert(
              day: '2026-11-${day.toString().padLeft(2, '0')}',
              rates: jsonEncode(_day(day, usd)),
            ),
          );
    }
    await settings.writeJson(ownMoveAnswersKey, _answers);
    await db
        .into(db.appSettings)
        .insert(
          AppSettingsCompanion.insert(
            key: DriftPlanRepository.carriedArrearsKey,
            value: jsonEncode(_arrears),
          ),
        );
    await settings.writeJson(LedgerAnswers.keptAsideKey, _keptAside);
    await settings.writeJson(LedgerAnswers.notSamePaymentKey, {
      'pairs': ['4:9', '6:12'],
    });
    await settings.writeJson(LedgerAnswers.notSameRepaymentKey, {
      'pairs': ['2:7'],
    });
    await takeBack(db, 101);
    await db.close();
    if (setup != null) {
      final s = raw.sqlite3.open(file.path);
      setup(s);
      s.close();
    }
  }

  /// What the app converted with before version 102, read the way it read
  /// it then: straight from the settings and `rate_snapshots`.
  CurrencyConverter before() => CurrencyConverter(
    base: 'KES',
    rates: ExchangeRates.fromSaved(_latest),
    ownRates: savedOwnRates(_currencySettings),
    history: RateHistory([
      DayRates(
        CalendarDate(2026, 11, 3),
        ExchangeRates.fromSaved(_day(3, 0.0077))!,
      ),
      DayRates(
        CalendarDate(2026, 11, 17),
        ExchangeRates.fromSaved(_day(17, 0.0078125))!,
      ),
    ]),
  );

  test('exact ratios: the decimal a rate prints as, read back to the same '
      'double', () {
    for (final (rate, n, d) in [
      (0.0077519, 77519, 10000000),
      (28.75, 2875, 100),
      (1.0, 1, 1),
      (129.5, 1295, 10),
      (1e-7, 1, 10000000),
    ]) {
      final e = ExactRate.of(rate)!;
      expect((e.numerator, e.denominator), (n, d), reason: '$rate');
      expect(e.value, rate);
    }
    // A rate worked out by division keeps every digit it prints with.
    const divided = 1 / 129.5;
    expect(ExactRate.of(divided)!.value, divided);
    expect(ExactRate.of(0), isNull);
    expect(ExactRate.of(double.nan), isNull);
  });

  test('a version-101 file: every money fact is in its table, as the app '
      'read it, and converts exactly as before', () async {
    await version101();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    // Rates, as exact ratios.
    final usd =
        await (db.select(
              db.datedRates,
            )..where((r) => r.kind.equals('latest') & r.currency.equals('USD')))
            .getSingle();
    expect((usd.rateNumerator, usd.rateDenominator), (77519, 10000000));
    expect(usd.day, '2026-12-20');
    final days = await (db.select(
      db.datedRates,
    )..where((r) => r.kind.equals('day') & r.currency.equals('USD'))).get();
    expect(
      {for (final r in days) r.day: (r.rateNumerator, r.rateDenominator)},
      {'2026-11-03': (77, 10000), '2026-11-17': (78125, 10000000)},
    );
    final own = await db.select(db.ownRates).getSingle();
    expect(
      (own.currency, own.base, own.rateNumerator, own.rateDenominator),
      ('GBP', 'KES', 61, 10000),
    );

    // The same figures before and after, to the minor unit: amounts on
    // each kept day, between them, before the first and after the last,
    // in each currency, by the latest rates and the person's own.
    final now = await storedCurrencyConverter(db);
    final old = before();
    var compared = 0;
    for (final at in [
      DateTime.utc(2026, 10, 1, 12),
      DateTime.utc(2026, 11, 3, 12),
      DateTime.utc(2026, 11, 10, 12),
      DateTime.utc(2026, 11, 17, 12),
      DateTime.utc(2026, 12, 22, 12),
    ]) {
      for (final code in ['USD', 'EUR', 'GBP', 'UGX']) {
        for (final minor in [1, 99, 12345, 987654321]) {
          expect(
            now.convert(minor, code, at)?.baseMinor,
            old.convert(minor, code, at)?.baseMinor,
            reason: '$minor $code $at',
          );
          compared++;
        }
      }
    }
    expect(compared, 80);
    expect(now.rateFor('USD'), old.rateFor('USD'));
    expect(now.rateFor('GBP'), 0.0061);
    // USD 100.00 on 17 November at 0.0078125: KES 12,800.00 exactly.
    expect(
      now.convert(10000, 'USD', DateTime.utc(2026, 11, 17, 12))?.baseMinor,
      1280000,
    );

    // The ledger's answers and notes.
    expect(await readOwnMoveAnswers(db), _answers);
    expect(
      [
        for (final a in await DriftPlanRepository(db).carriedArrears())
          a.toJson(),
      ],
      [for (final a in _arrears) CarriedArrear.fromJson(a)!.toJson()],
    );
    final kept = await LedgerAnswers.keptAside(db);
    expect(kept.toJson(), KeptAsideSettings.fromJson(_keptAside).toJson());
    expect(await LedgerAnswers.dismissed(db, LedgerAnswers.planPayment), [
      (4, 9),
      (6, 12),
    ]);
    expect(await LedgerAnswers.dismissed(db, LedgerAnswers.handRepayment), [
      (2, 7),
    ]);

    // Version 116 then removes each setting its table now matches (were:
    // both settings kept beside the tables, before version 116).
    final settings = DriftAppSettingsRepository(db);
    expect(await settings.readJson(ownMoveAnswersKey), isNull);
    expect(await settings.readJson(currencyRatesKey), isNull);
  });

  test('the tables alone are written, no setting beside them', () async {
    await version101();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final settings = DriftAppSettingsRepository(db);

    // Own-move answers and dismissed matches: the tables alone since
    // version 116 (were: the settings written too).
    await rememberOwnMoveAnswer(db, 'accounts:5>6', yes: true);
    expect((await readOwnMoveAnswers(db))['accounts:5>6'], isTrue);
    expect(await settings.readJson(ownMoveAnswersKey), isNull);

    await LedgerAnswers.dismiss(db, LedgerAnswers.planPayment, 20, 21);
    expect(await LedgerAnswers.dismissed(db, LedgerAnswers.planPayment), [
      (4, 9),
      (6, 12),
      (20, 21),
    ]);
    expect(await settings.readJson(LedgerAnswers.notSamePaymentKey), isNull);

    // Carried arrears and goals kept aside are written to their tables
    // alone since version 115 (HX-40; were: written to the settings too).
    final arrear = CarriedArrear.fromJson(_arrears.first)!;
    await DriftPlanRepository(db).saveCarriedArrears([arrear]);
    expect(await DriftPlanRepository(db).carriedArrears(), hasLength(1));
    final arrearsSetting =
        await (db.select(db.appSettings)..where(
              (s) => s.key.equals(DriftPlanRepository.carriedArrearsKey),
            ))
            .getSingleOrNull();
    expect(arrearsSetting, isNull);

    await LedgerAnswers.saveKeptAside(
      db,
      KeptAsideSettings({3: KeptAside(gapMinor: 700000)}),
    );
    expect((await LedgerAnswers.keptAside(db)).byGoal.keys, [3]);
    expect(await settings.readJson(LedgerAnswers.keptAsideKey), isNull);

    final rates = ExchangeRates.fromSaved({
      ..._latest,
      'fetchedAt': DateTime.utc(2026, 12, 23, 6).toIso8601String(),
    })!;
    // A day's rates: the rate store alone since version 116 (were:
    // `rate_snapshots` written too).
    await RateStore.keepDay(db, CalendarDate(2026, 12, 23), rates);
    final snapshot = await (db.select(
      db.rateSnapshots,
    )..where((r) => r.day.equals('2026-12-23'))).getSingleOrNull();
    expect(snapshot, isNull);
    expect(
      (await RateStore.days(db)).on(CalendarDate(2026, 12, 23))?.day,
      CalendarDate(2026, 12, 23),
    );
  });

  test('running the step again adds nothing (idempotent)', () async {
    await version101();
    var db = AppDatabase(NativeDatabase(file));
    Future<Map<String, int>> counts() async => {
      for (final t in [
        'dated_rates',
        'own_rates',
        'own_move_answers',
        'carried_arrears',
        'kept_aside_goals',
        'dismissed_matches',
      ])
        t: (await db.customSelect('SELECT count(*) AS n FROM $t').getSingle())
            .read<int>('n'),
    };
    final first = await counts();
    expect(first, {
      'dated_rates': 10,
      'own_rates': 1,
      'own_move_answers': 2,
      'carried_arrears': 2,
      'kept_aside_goals': 2,
      'dismissed_matches': 3,
    });
    // Stamped back without taking the tables away: the step runs on them.
    await db.customStatement('PRAGMA user_version = 101');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await counts(), first);
  });

  test('a step that fails part way leaves the file at version 101 with '
      'nothing copied; a run after succeeds', () async {
    // The last table the step fills refuses its first row.
    await version101(
      setup: (s) {
        s.execute(
          'CREATE TABLE "dismissed_matches" ("kind" TEXT NOT NULL, '
          '"record_id" INTEGER NOT NULL, "transaction_id" INTEGER NOT NULL, '
          '"answered_at" INTEGER NULL, PRIMARY KEY ("kind", "record_id", '
          '"transaction_id"), CHECK (kind IN (\'plan_payment\', '
          '\'hand_repayment\')))',
        );
        s.execute(
          'CREATE TRIGGER fail_once BEFORE INSERT ON dismissed_matches '
          "BEGIN SELECT RAISE(ABORT, 'injected'); END",
        );
      },
    );
    final db = AppDatabase(NativeDatabase(file));
    await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
    await db.close();
    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 101);
    expect(
      check.select(
        "SELECT name FROM sqlite_master WHERE name IN ('dated_rates', "
        "'own_move_answers', 'carried_arrears')",
      ),
      isEmpty,
    );
    check.execute('DROP TRIGGER fail_once');
    check.close();
    final retried = AppDatabase(NativeDatabase(file));
    addTearDown(retried.close);
    expect(await readOwnMoveAnswers(retried), _answers);
    expect(await LedgerAnswers.dismissed(retried, LedgerAnswers.planPayment), [
      (4, 9),
      (6, 12),
    ]);
  });

  test('the downgrade fixture takes away exactly what D4 made', () {
    expect(
      v102Downgrades.where((s) => s.startsWith('DROP TABLE')),
      hasLength(6),
    );
  });
}
