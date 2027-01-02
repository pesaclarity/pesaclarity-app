// Version 116: each day's rates, the latest rates, the person's own rates,
// own-move answers and dismissed matches, in their tables since version
// 102 and written to settings beside them, are kept in the tables alone,
// as version 115 did for goals kept aside and carried arrears. A setting
// gives its table what the table lacks, never replacing a row, and leaves
// only once both say the same; one that differs stays, unread. No table or
// column changes. Synthetic data.
@Tags(['db'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/currency/currency_service.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_answers.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/rate_store.dart';
import 'package:pesaclarity/src/data/repositories/stored_currency.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// Version 116 changes no table or column: nothing to undo.
const v116Downgrades = <String>[];

const _pay = LedgerAnswers.planPayment;
const _repay = LedgerAnswers.handRepayment;
const _payKey = LedgerAnswers.notSamePaymentKey;
const _repayKey = LedgerAnswers.notSameRepaymentKey;

final _dec1 = CalendarDate(2026, 12, 1);
final _dec2 = CalendarDate(2026, 12, 2);

ExchangeRates _rates(double kes, {int day = 1, int hour = 6}) => ExchangeRates(
  base: 'USD',
  // As the rates service's reader makes them: the base at 1.
  rates: {'KES': kes, 'UGX': 3700.5, 'USD': 1.0},
  fetchedAt: DateTime.utc(2026, 12, day, hour),
);

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('retire_rate_settings');
    file = File('${dir.path}/space.sqlite');
  });

  tearDown(() => dir.delete(recursive: true));

  /// A current file holding what [tables] writes into the tables, and the
  /// settings and `rate_snapshots` rows given, stamped 115.
  Future<void> seed({
    Future<void> Function(AppDatabase db)? tables,
    Map<CalendarDate, ExchangeRates> snapshots = const {},
    ExchangeRates? latestSetting,
    Map<String, Object?>? currencySetting,
    Map<String, bool>? answersSetting,
    List<String>? paySetting,
    List<String>? repaySetting,
  }) async {
    final db = AppDatabase(NativeDatabase(file));
    // Opens, so the file is a current one before it is stamped.
    await db.customSelect('SELECT 1').get();
    await tables?.call(db);
    final settings = DriftAppSettingsRepository(db);
    for (final MapEntry(key: day, value: rates) in snapshots.entries) {
      await db
          .into(db.rateSnapshots)
          .insert(
            RateSnapshotsCompanion.insert(
              day: day.toString(),
              rates: jsonEncode(rates.toJson()),
            ),
          );
    }
    if (latestSetting != null) {
      await settings.writeJson(currencyRatesKey, latestSetting.toJson());
    }
    if (currencySetting != null) {
      await settings.writeJson(currencySettingsKey, currencySetting);
    }
    if (answersSetting != null) {
      await settings.writeJson(ownMoveAnswersKey, answersSetting);
    }
    if (paySetting != null) {
      await settings.writeJson(_payKey, {'pairs': paySetting});
    }
    if (repaySetting != null) {
      await settings.writeJson(_repayKey, {'pairs': repaySetting});
    }
    await db.close();
    raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 115')
      ..close();
  }

  Future<T> read<T>(Future<T> Function(AppDatabase db) f) async {
    final db = AppDatabase(NativeDatabase(file));
    try {
      return await f(db);
    } finally {
      await db.close();
    }
  }

  Future<Map<String, Object?>?> setting(AppDatabase db, String key) =>
      DriftAppSettingsRepository(db).readJson(key);

  Future<List<String>> snapshotDays(AppDatabase db) async => [
    for (final r in await db.select(db.rateSnapshots).get()) r.day,
  ];

  Future<void> bothAgree(AppDatabase db) async {
    await RateStore.copyDay(db, _dec1, _rates(129.2));
    await RateStore.copyDay(db, _dec2, _rates(129.4, day: 2));
    await RateStore.copyLatest(db, _rates(129.4, day: 2));
    await RateStore.setOwn(db, 'USD', {'KES': 130.0});
    await rememberOwnMoveAnswer(db, 'accounts:5>6', yes: true);
    await rememberOwnMoveAnswer(db, 'accounts:7>8', yes: false);
    await LedgerAnswers.dismiss(db, _pay, 4, 9);
    await LedgerAnswers.dismiss(db, _pay, 6, 12);
    await LedgerAnswers.dismiss(db, _repay, 2, 7);
  }

  test('where tables and settings agree, the settings leave and the tables '
      'stay as they were', () async {
    await seed(
      tables: bothAgree,
      snapshots: {_dec1: _rates(129.2), _dec2: _rates(129.4, day: 2)},
      latestSetting: _rates(129.4, day: 2),
      currencySetting: {
        'base': 'USD',
        'chosen': true,
        'secondary': 'KES',
        'ownRates': {'KES': 130.0},
      },
      answersSetting: {'accounts:5>6': true, 'accounts:7>8': false},
      paySetting: ['4:9', '6:12'],
      repaySetting: ['2:7'],
    );

    await read((db) async {
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.single, AppDatabase.latestSchemaVersion);

      expect(await snapshotDays(db), isEmpty);
      expect(await setting(db, currencyRatesKey), isNull);
      // Own rates leave; the base, chosen and second currency stay.
      expect(await setting(db, currencySettingsKey), {
        'base': 'USD',
        'chosen': true,
        'secondary': 'KES',
      });
      expect(await setting(db, ownMoveAnswersKey), isNull);
      expect(await setting(db, _payKey), isNull);
      expect(await setting(db, _repayKey), isNull);

      final days = await RateStore.days(db);
      expect(days.on(_dec1)?.rates.rates['KES'], 129.2);
      expect(days.on(_dec2)?.rates.rates['KES'], 129.4);
      expect((await RateStore.latest(db))?.rates['KES'], 129.4);
      expect(await RateStore.own(db), {'KES': 130.0});
      expect(await readOwnMoveAnswers(db), {
        'accounts:5>6': true,
        'accounts:7>8': false,
      });
      expect(await LedgerAnswers.dismissed(db, _pay), [(4, 9), (6, 12)]);
      expect(await LedgerAnswers.dismissed(db, _repay), [(2, 7)]);
    });
  });

  test('a setting with nothing in its table gives the table its values, '
      'then leaves', () async {
    await seed(
      snapshots: {_dec1: _rates(129.2)},
      latestSetting: _rates(129.2),
      currencySetting: {
        'base': 'USD',
        'chosen': true,
        'ownRates': {'KES': 131.5},
      },
      answersSetting: {'accounts:5>6': true},
      paySetting: ['4:9'],
      repaySetting: ['2:7'],
    );

    await read((db) async {
      expect((await RateStore.days(db)).on(_dec1)?.rates.rates, {
        'KES': 129.2,
        'UGX': 3700.5,
        'USD': 1.0,
      });
      expect((await RateStore.latest(db))?.rates['KES'], 129.2);
      expect(await RateStore.own(db), {'KES': 131.5});
      expect(await readOwnMoveAnswers(db), {'accounts:5>6': true});
      expect(await LedgerAnswers.dismissed(db, _pay), [(4, 9)]);
      expect(await LedgerAnswers.dismissed(db, _repay), [(2, 7)]);

      expect(await snapshotDays(db), isEmpty);
      expect(await setting(db, currencyRatesKey), isNull);
      expect(await setting(db, currencySettingsKey), {
        'base': 'USD',
        'chosen': true,
      });
      expect(await setting(db, ownMoveAnswersKey), isNull);
      expect(await setting(db, _payKey), isNull);
      expect(await setting(db, _repayKey), isNull);
    });
  });

  test('a setting that says otherwise stays, unread, and the table is what '
      'the app goes by', () async {
    await seed(
      tables: bothAgree,
      // Day 1 agrees; day 2 was kept with another rate.
      snapshots: {_dec1: _rates(129.2), _dec2: _rates(128.0, day: 2)},
      latestSetting: _rates(128.0, day: 2),
      currencySetting: {
        'base': 'USD',
        'chosen': true,
        'ownRates': {'KES': 125.0},
      },
      answersSetting: {'accounts:5>6': false, 'accounts:7>8': false},
      paySetting: ['4:9', '6:12'],
      repaySetting: ['2:7'],
    );

    await read((db) async {
      expect(await snapshotDays(db), [_dec2.toString()]);
      expect(await setting(db, currencyRatesKey), isNotNull);
      expect((await setting(db, currencySettingsKey))?['ownRates'], {
        'KES': 125.0,
      });
      expect(await setting(db, ownMoveAnswersKey), isNotNull);
      // The dismissed matches agree, so they leave.
      expect(await setting(db, _payKey), isNull);
      expect(await setting(db, _repayKey), isNull);

      // No table row was replaced.
      expect((await RateStore.days(db)).on(_dec2)?.rates.rates['KES'], 129.4);
      expect((await RateStore.latest(db))?.rates['KES'], 129.4);
      expect(await RateStore.own(db), {'KES': 130.0});
      expect((await readOwnMoveAnswers(db))['accounts:5>6'], isTrue);
    });
  });

  test('a table holding more than its setting keeps the setting', () async {
    await seed(
      tables: bothAgree,
      currencySetting: {'base': 'USD', 'ownRates': <String, Object?>{}},
      answersSetting: {'accounts:5>6': true},
      paySetting: ['4:9'],
      repaySetting: ['2:7'],
    );

    await read((db) async {
      expect((await setting(db, currencySettingsKey))?['ownRates'], isEmpty);
      expect(await setting(db, ownMoveAnswersKey), {'accounts:5>6': true});
      expect(await setting(db, _payKey), {
        'pairs': ['4:9'],
      });
      expect(await setting(db, _repayKey), isNull);
      expect(await readOwnMoveAnswers(db), hasLength(2));
      expect(await LedgerAnswers.dismissed(db, _pay), hasLength(2));
    });
  });

  test('with no settings and no snapshots, nothing changes', () async {
    await seed(tables: bothAgree);

    await read((db) async {
      expect(await setting(db, currencySettingsKey), isNull);
      expect(await RateStore.own(db), {'KES': 130.0});
      expect(await readOwnMoveAnswers(db), hasLength(2));
      expect(await LedgerAnswers.dismissed(db, _pay), hasLength(2));
    });
  });

  test('running the step again changes nothing (idempotent)', () async {
    await seed(
      tables: bothAgree,
      snapshots: {_dec1: _rates(129.2), _dec2: _rates(128.0, day: 2)},
      latestSetting: _rates(128.0, day: 2),
      answersSetting: {'accounts:5>6': false, 'accounts:7>8': false},
      paySetting: ['4:9', '6:12'],
    );

    Future<String> state() => read(
      (db) async => jsonEncode([
        await snapshotDays(db),
        [
          for (final r in await (db.select(
            db.appSettings,
          )..orderBy([(s) => OrderingTerm.asc(s.key)])).get())
            [r.key, r.value],
        ],
        (await RateStore.days(db)).days.length,
        await readOwnMoveAnswers(db),
        [for (final (r, t) in await LedgerAnswers.dismissed(db, _pay)) '$r:$t'],
      ]),
    );

    final first = await state();
    raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 115')
      ..close();
    expect(await state(), first);
  });

  test('after version 116 the app writes the tables alone', () async {
    await seed();

    await read((db) async {
      await rememberOwnMoveAnswer(db, 'accounts:5>6', yes: true);
      await LedgerAnswers.dismiss(db, _pay, 4, 9);
      await LedgerAnswers.dismiss(db, _repay, 2, 7);
      await RateStore.keepDay(db, _dec1, _rates(129.2));

      expect(await readOwnMoveAnswers(db), {'accounts:5>6': true});
      expect(await LedgerAnswers.dismissed(db, _pay), [(4, 9)]);
      expect((await RateStore.days(db)).on(_dec1), isNotNull);

      expect(await setting(db, ownMoveAnswersKey), isNull);
      expect(await setting(db, _payKey), isNull);
      expect(await setting(db, _repayKey), isNull);
      expect(await snapshotDays(db), isEmpty);
    });

    // The currency settings saved carry no own rates.
    final saved = const CurrencySettings(
      base: 'USD',
      chosen: true,
      ownRates: {'KES': 130.0},
    ).toJson();
    expect(saved.containsKey('ownRates'), isFalse);
  });
}
