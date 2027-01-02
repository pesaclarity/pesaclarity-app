// Versions 115 and 116 never lose what a setting holds: an entry the app
// could not read, a rate the exact store cannot hold, or own rates kept
// against another base stay where they were (the unread entries alone,
// once the rest is in the table), and `upgrade.leftovers.v1` names them,
// without a value. A day whose rates were partly kept gets the currencies
// it lacked, never a row replaced. Synthetic data.
@Tags(['db'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';
import 'package:pesaclarity/src/data/repositories/ledger_answers.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_store.dart';
import 'package:pesaclarity/src/data/repositories/stored_currency.dart';
import 'package:pesaclarity/src/domain/plan/month_snapshot.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

const _keptKey = LedgerAnswers.keptAsideKey;
const _arrearsKey = DriftPlanRepository.carriedArrearsKey;
const _payKey = LedgerAnswers.notSamePaymentKey;
const _pay = LedgerAnswers.planPayment;
const _own = '$currencySettingsKey ownRates';

/// Past what a 64-bit exact ratio holds to 18 places: rounds to nothing.
const _tiny = 1e-20;

final _dec1 = CalendarDate(2026, 12, 1);

ExchangeRates _rates(Map<String, double> rates, {String base = 'USD'}) =>
    ExchangeRates(
      base: base,
      rates: {...rates, base: 1.0},
      fetchedAt: DateTime.utc(2026, 12, 1, 6),
    );

CarriedArrear _arrear(String name, int left) => CarriedArrear(
  itemId: 11,
  month: YearMonth(2027, 1),
  name: name,
  categoryId: 4,
  frozenMinor: 2500000,
  leftMinor: left,
);

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('settings_leftovers');
    file = File('${dir.path}/space.sqlite');
  });

  tearDown(() => dir.delete(recursive: true));

  void stamp(int version) => raw.sqlite3.open(file.path)
    ..execute('PRAGMA user_version = $version')
    ..close();

  /// A current file with what [tables] writes, [settings] saved as given
  /// (each value JSON-encoded, or as is when a String), [snapshots] in
  /// `rate_snapshots`, stamped [version].
  Future<void> seed({
    int version = 114,
    Future<void> Function(AppDatabase db)? tables,
    Map<String, Object?> settings = const {},
    Map<CalendarDate, ExchangeRates> snapshots = const {},
  }) async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await tables?.call(db);
    for (final MapEntry(:key, :value) in settings.entries) {
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: key,
              value: value is String ? value : jsonEncode(value),
            ),
          );
    }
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
    await db.close();
    stamp(version);
  }

  Future<T> read<T>(Future<T> Function(AppDatabase db) f) async {
    final db = AppDatabase(NativeDatabase(file));
    try {
      return await f(db);
    } finally {
      await db.close();
    }
  }

  Future<Object?> setting(AppDatabase db, String key) async {
    final row = await (db.select(
      db.appSettings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    return row == null ? null : jsonDecode(row.value);
  }

  Future<List<String>?> leftovers(AppDatabase db) async {
    final row = await (db.select(
      db.appSettings,
    )..where((s) => s.key.equals(upgradeLeftoversKey))).getSingleOrNull();
    return row == null ? null : (upgradeLeftovers(row.value).toList()..sort());
  }

  group('an entry the app could not read stays', () {
    test('carried arrears: the rest reaches the table, the setting keeps '
        'the unread entry alone', () async {
      await seed(
        settings: {
          _arrearsKey: [
            _arrear('Rent', 1000000).toJson(),
            {'item': 'twelve'},
          ],
        },
      );
      await read((db) async {
        final inTable = await DriftPlanRepository(db).carriedArrears();
        expect([for (final a in inTable) a.name], ['Rent']);
        expect(await setting(db, _arrearsKey), [
          {'item': 'twelve'},
        ]);
        expect(await leftovers(db), ['$_arrearsKey: unparsable']);
      });
    });

    test('carried arrears that are not a list stay as they were', () async {
      await seed(settings: {_arrearsKey: '{"rent": 1000000}'});
      await read((db) async {
        expect(await setting(db, _arrearsKey), {'rent': 1000000});
        expect(await DriftPlanRepository(db).carriedArrears(), isEmpty);
        expect(await leftovers(db), ['$_arrearsKey: unparsable']);
      });
    });

    test('goals kept aside: an entry with no goal id stays', () async {
      await seed(
        settings: {
          _keptKey: {
            'goals': {
              '3': {'gap': 700, 'seenDip': 0},
              'savings': {'gap': 5},
            },
          },
        },
      );
      await read((db) async {
        final kept = (await LedgerAnswers.keptAside(db)).byGoal;
        expect(kept.keys, [3]);
        expect(kept[3]?.gapMinor, 700);
        expect(await setting(db, _keptKey), {
          'goals': {
            'savings': {'gap': 5},
          },
        });
        expect(await leftovers(db), ['$_keptKey: unparsable']);
      });
    });

    test(
      'own-move answers and dismissed matches keep what was not read',
      () async {
        await seed(
          version: 115,
          settings: {
            ownMoveAnswersKey: {'accounts:5>6': true, 'accounts:7>8': 'yes'},
            _payKey: {
              'pairs': ['4:9', 'x:1', 7],
            },
          },
        );
        await read((db) async {
          expect(await readOwnMoveAnswers(db), {'accounts:5>6': true});
          expect(await setting(db, ownMoveAnswersKey), {'accounts:7>8': 'yes'});
          expect(await LedgerAnswers.dismissed(db, _pay), [(4, 9)]);
          expect(await setting(db, _payKey), {
            'pairs': ['x:1', 7],
          });
          expect(await leftovers(db), [
            '$ownMoveAnswersKey: unparsable',
            '$_payKey: unparsable',
          ]);
        });
      },
    );
  });

  group('a rate the store cannot hold keeps its setting', () {
    test('own rates: the rest reaches the table, the unheld and unread '
        'stay under ownRates', () async {
      await seed(
        version: 115,
        settings: {
          currencySettingsKey: {
            'base': 'USD',
            'chosen': true,
            'ownRates': {'KES': 130.0, 'XAU': _tiny, 'UGX': 'lots'},
          },
        },
      );
      await read((db) async {
        expect(await RateStore.own(db), {'KES': 130.0});
        expect(await setting(db, currencySettingsKey), {
          'base': 'USD',
          'chosen': true,
          'ownRates': {'XAU': _tiny, 'UGX': 'lots'},
        });
        expect(await leftovers(db), ['$_own: unparsable', '$_own: unstorable']);
      });
    });

    test(
      'a day snapshot and the latest rates stay; nothing is made up',
      () async {
        final withTiny = _rates({'KES': 129.2, 'XAU': _tiny});
        await seed(
          version: 115,
          snapshots: {_dec1: withTiny},
          settings: {currencyRatesKey: withTiny.toJson()},
        );
        await read((db) async {
          expect((await RateStore.days(db)).on(_dec1)?.rates.rates, {
            'KES': 129.2,
            'USD': 1.0,
          });
          expect((await RateStore.latest(db))?.rates.keys, ['KES', 'USD']);
          expect(await db.select(db.rateSnapshots).get(), hasLength(1));
          expect(await setting(db, currencyRatesKey), isNotNull);
          expect(await leftovers(db), [
            '$currencyRatesKey: unstorable',
            'rate_snapshots: unstorable',
          ]);
        });
      },
    );
  });

  test('own rates kept against another base are a conflict: the setting '
      'keeps them and the table stays', () async {
    await seed(
      version: 115,
      tables: (db) => RateStore.setOwn(db, 'EUR', {'KES': 130.0}),
      settings: {
        currencySettingsKey: {
          'base': 'USD',
          'ownRates': {'KES': 130.0},
        },
      },
    );
    await read((db) async {
      expect(await setting(db, currencySettingsKey), {
        'base': 'USD',
        'ownRates': {'KES': 130.0},
      });
      final rows = await db.select(db.ownRates).get();
      expect([for (final r in rows) (r.currency, r.base)], [('KES', 'EUR')]);
      // Never read against the base the settings name.
      expect(await RateStore.own(db, base: 'USD'), isEmpty);
      expect(await leftovers(db), ['$_own: conflict']);
    });
  });

  group('a day partly kept', () {
    test('gets the currencies it lacks from its snapshot, then the '
        'snapshot leaves', () async {
      await seed(
        version: 115,
        tables: (db) => RateStore.copyDay(db, _dec1, _rates({'KES': 129.2})),
        snapshots: {
          _dec1: _rates({'KES': 129.2, 'UGX': 3700.5}),
        },
      );
      await read((db) async {
        expect((await RateStore.days(db)).on(_dec1)?.rates.rates, {
          'KES': 129.2,
          'USD': 1.0,
          'UGX': 3700.5,
        });
        expect(await db.select(db.rateSnapshots).get(), isEmpty);
        expect(await leftovers(db), isNull);
      });
    });

    test(
      'never has a kept rate replaced; the snapshot that differs stays',
      () async {
        await seed(
          version: 115,
          tables: (db) => RateStore.copyDay(db, _dec1, _rates({'KES': 129.2})),
          snapshots: {
            _dec1: _rates({'KES': 128.0, 'UGX': 3700.5}),
          },
        );
        await read((db) async {
          expect((await RateStore.days(db)).on(_dec1)?.rates.rates, {
            'KES': 129.2,
            'USD': 1.0,
            'UGX': 3700.5,
          });
          expect(await db.select(db.rateSnapshots).get(), hasLength(1));
          expect(await leftovers(db), ['rate_snapshots: conflict']);
        });
      },
    );

    test('against another base is left as it is', () async {
      await seed(
        version: 115,
        tables: (db) =>
            RateStore.copyDay(db, _dec1, _rates({'KES': 140.0}, base: 'EUR')),
        snapshots: {
          _dec1: _rates({'KES': 129.2, 'UGX': 3700.5}),
        },
      );
      await read((db) async {
        final day = (await RateStore.days(db)).on(_dec1)!.rates;
        expect(day.base, 'EUR');
        expect(day.rates, {'KES': 140.0, 'EUR': 1.0});
        expect(await db.select(db.datedRates).get(), hasLength(2));
        expect(await leftovers(db), ['rate_snapshots: conflict']);
      });
    });
  });

  test('the leftovers name settings and reasons only, never a value', () async {
    await seed(
      settings: {
        _arrearsKey: [
          _arrear('Rent', 1000000).toJson(),
          {'item': 'twelve'},
        ],
        currencySettingsKey: {
          'base': 'USD',
          'ownRates': {'KES': 130.0, 'XAU': _tiny},
        },
        currencyRatesKey: _rates({'KES': 129.2, 'XAU': _tiny}).toJson(),
      },
    );
    await read((db) async {
      final text = (await (db.select(
        db.appSettings,
      )..where((s) => s.key.equals(upgradeLeftoversKey))).getSingle()).value;
      expect(jsonDecode(text), {
        'kept': [
          '$currencyRatesKey: unstorable',
          '$_own: unstorable',
          '$_arrearsKey: unparsable',
        ]..sort(),
      });
      for (final value in ['130', '129', '1000000', 'twelve', 'Rent', 'e-20']) {
        expect(text, isNot(contains(value)));
      }
    });
  });

  test('settings that agree leave no leftovers', () async {
    await seed(
      version: 115,
      tables: (db) => RateStore.setOwn(db, 'USD', {'KES': 130.0}),
      settings: {
        currencySettingsKey: {
          'base': 'USD',
          'ownRates': {'KES': 130.0},
        },
        ownMoveAnswersKey: {'accounts:5>6': true},
      },
    );
    await read((db) async {
      expect(await setting(db, currencySettingsKey), {'base': 'USD'});
      expect(await setting(db, ownMoveAnswersKey), isNull);
      expect(await leftovers(db), isNull);
    });
  });

  test('running the steps again changes nothing (idempotent)', () async {
    await seed(
      tables: (db) async {
        await RateStore.copyDay(db, _dec1, _rates({'KES': 129.2}));
        await RateStore.setOwn(db, 'EUR', {'KES': 130.0});
        await rememberOwnMoveAnswer(db, 'accounts:5>6', yes: true);
        await writeCarriedArrears(db, [_arrear('Rent', 400000)]);
      },
      snapshots: {
        _dec1: _rates({'KES': 128.0, 'UGX': 3700.5, 'XAU': _tiny}),
      },
      settings: {
        _keptKey: {
          'goals': {
            '3': {'gap': 700},
            'x': 1,
          },
        },
        _arrearsKey: [
          _arrear('Rent', 1000000).toJson(),
          {'item': 'twelve'},
        ],
        currencySettingsKey: {
          'base': 'USD',
          'ownRates': {'KES': 130.0, 'XAU': _tiny},
        },
        currencyRatesKey: _rates({'KES': 129.2, 'XAU': _tiny}).toJson(),
        ownMoveAnswersKey: {'accounts:5>6': true, 'accounts:7>8': 'yes'},
        _payKey: {
          'pairs': ['4:9', 'x:1'],
        },
      },
    );

    Future<String> state() => read(
      (db) async => jsonEncode([
        for (final t in [
          'app_settings ORDER BY key',
          'rate_snapshots ORDER BY day',
          'dated_rates ORDER BY id',
          'own_rates ORDER BY currency',
          'own_move_answers ORDER BY sender_key',
          'dismissed_matches ORDER BY record_id',
          'kept_aside_goals ORDER BY goal_id',
          'carried_arrears ORDER BY id',
        ])
          [
            for (final r in await db.customSelect('SELECT * FROM $t').get())
              r.data.values.map((v) => '$v').toList(),
          ],
      ]),
    );

    final first = await state();
    expect(first, contains(upgradeLeftoversKey));
    stamp(114);
    expect(await state(), first);
    stamp(115);
    expect(await state(), first);
  });

  test('the upgrade check names what was kept, and keeps the copy', () async {
    await seed(
      version: 115,
      settings: {
        ownMoveAnswersKey: {'accounts:5>6': 'yes'},
      },
    );
    List<String>? found;
    final guard = UpgradeGuard(onDifferences: (d) => found = d);
    final db = AppDatabase(NativeDatabase(file), upgradeGuard: guard);
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(found, ['kept $ownMoveAnswersKey: unparsable']);
    expect(guard.keepCopy, isTrue);
  });
}
