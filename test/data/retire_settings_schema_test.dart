// Version 115 (HX-40): goals kept aside and carried arrears, in their
// tables since version 102 and written to settings beside them, are kept
// in the tables alone. A setting gives its table what the table lacks,
// never replacing a row, and leaves only once both say the same; one that
// differs stays, unread. No table or column changes. Synthetic data.
@Tags(['db'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_answers.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/goals/goals_aside.dart';
import 'package:pesaclarity/src/domain/plan/month_snapshot.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// Version 115 changes no table or column: nothing to undo.
const v115Downgrades = <String>[];

const _keptKey = LedgerAnswers.keptAsideKey;
const _arrearsKey = DriftPlanRepository.carriedArrearsKey;

CarriedArrear _arrear(String name, int left, {int? item}) => CarriedArrear(
  itemId: item,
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
    dir = await Directory.systemTemp.createTemp('retire_settings');
    file = File('${dir.path}/space.sqlite');
  });

  tearDown(() => dir.delete(recursive: true));

  /// A current file holding [kept] and [arrears] in their tables and
  /// [keptSetting] and [arrearsSetting] as settings, stamped 114.
  Future<void> seed({
    Map<int, KeptAside> kept = const {},
    Map<int, KeptAside>? keptSetting,
    List<CarriedArrear> arrears = const [],
    List<CarriedArrear>? arrearsSetting,
  }) async {
    final db = AppDatabase(NativeDatabase(file));
    await LedgerAnswers.copyKeptAside(db, KeptAsideSettings(kept));
    await writeCarriedArrears(db, arrears);
    if (keptSetting != null) {
      await DriftAppSettingsRepository(db)
          .writeJson(_keptKey, KeptAsideSettings(keptSetting).toJson());
    }
    if (arrearsSetting != null) {
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: _arrearsKey,
              value: jsonEncode([for (final a in arrearsSetting) a.toJson()]),
            ),
          );
    }
    await db.close();
    raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 114')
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

  Future<Set<String>> settingKeys() => read(
    (db) async => {
      for (final r in await db.select(db.appSettings).get())
        if (r.key == _keptKey || r.key == _arrearsKey) r.key,
    },
  );

  Map<int, (int, int)> plain(KeptAsideSettings s) => {
    for (final e in s.byGoal.entries)
      e.key: (e.value.gapMinor, e.value.seenDipMinor),
  };

  List<String> names(List<CarriedArrear> list) => [
    for (final a in list) '${a.name} ${a.leftMinor}',
  ];

  test('where table and setting agree, the setting leaves and the table '
      'stays as it was', () async {
    final kept = {3: KeptAside(gapMinor: 700000, seenDipMinor: 50000)};
    final arrears = [_arrear('Rent', 1000000, item: 11), _arrear('Fees', 0)];
    await seed(
      kept: kept,
      keptSetting: kept,
      arrears: arrears,
      arrearsSetting: arrears,
    );

    final after = await read((db) async {
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.single, AppDatabase.latestSchemaVersion);
      return (
        await LedgerAnswers.keptAside(db),
        await DriftPlanRepository(db).carriedArrears(),
      );
    });
    expect(plain(after.$1), {3: (700000, 50000)});
    expect(names(after.$2), ['Rent 1000000', 'Fees 0']);
    expect(after.$2.first.itemId, 11);
    expect(await settingKeys(), isEmpty);
  });

  test('what only the setting holds reaches the table first', () async {
    await seed(
      keptSetting: {5: KeptAside(gapMinor: 100)},
      arrearsSetting: [_arrear('Rent', 1000000, item: 11)],
    );

    final after = await read(
      (db) async => (
        await LedgerAnswers.keptAside(db),
        await DriftPlanRepository(db).carriedArrears(),
      ),
    );
    expect(plain(after.$1), {5: (100, 0)});
    expect(names(after.$2), ['Rent 1000000']);
    expect(await settingKeys(), isEmpty);
  });

  test(
    'a setting that differs stays, and the table is never replaced',
    () async {
      await seed(
        kept: {3: KeptAside(gapMinor: 500)},
        keptSetting: {3: KeptAside(gapMinor: 700)},
        arrears: [_arrear('Rent', 400000, item: 11)],
        arrearsSetting: [
          _arrear('Rent', 1000000, item: 11),
          _arrear('Fees', 0),
        ],
      );

      final after = await read(
        (db) async => (
          await LedgerAnswers.keptAside(db),
          await DriftPlanRepository(db).carriedArrears(),
        ),
      );
      expect(plain(after.$1), {3: (500, 0)});
      expect(names(after.$2), ['Rent 400000']);
      expect(await settingKeys(), {_keptKey, _arrearsKey});
    },
  );

  test('a goal the table has and the setting does not is kept, and the '
      'setting stays', () async {
    await seed(
      kept: {3: KeptAside(), 4: KeptAside(gapMinor: 9)},
      keptSetting: {3: KeptAside()},
    );
    final after = await read(LedgerAnswers.keptAside);
    expect(plain(after), {3: (0, 0), 4: (9, 0)});
    expect(await settingKeys(), {_keptKey});
  });

  test('a file with neither setting upgrades untouched', () async {
    await seed(kept: {3: KeptAside()}, arrears: [_arrear('Rent', 1, item: 2)]);
    final after = await read(
      (db) async => (
        await LedgerAnswers.keptAside(db),
        await DriftPlanRepository(db).carriedArrears(),
      ),
    );
    expect(plain(after.$1), {3: (0, 0)});
    expect(names(after.$2), ['Rent 1']);
  });

  test('running again changes nothing', () async {
    await seed(
      kept: {3: KeptAside(gapMinor: 500)},
      keptSetting: {3: KeptAside(gapMinor: 700)},
    );
    await read((db) => db.customSelect('SELECT 1').get());
    raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 114')
      ..close();
    final after = await read(LedgerAnswers.keptAside);
    expect(plain(after), {3: (500, 0)});
    expect(await settingKeys(), {_keptKey});
  });

  test('after the upgrade, saving writes the tables alone', () async {
    await seed();
    await read((db) async {
      await LedgerAnswers.saveKeptAside(
        db,
        KeptAsideSettings({7: KeptAside(gapMinor: 300)}),
      );
      await DriftPlanRepository(db)
          .saveCarriedArrears([_arrear('Rent', 5, item: 1)]);
      expect(plain(await LedgerAnswers.keptAside(db)), {7: (300, 0)});
      expect(names(await DriftPlanRepository(db).carriedArrears()), ['Rent 5']);
    });
    expect(await settingKeys(), isEmpty);
  });
}
