import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/security/application/app_lock_controller.dart';
import 'package:pesaclarity/src/features/security/data/secure_store.dart';
import 'package:pesaclarity/src/features/spaces/data/space_files.dart';
import 'package:pesaclarity/src/features/timezone/application/timezone_controller.dart';

import '../../helpers/fake_app_lock.dart';
import '../../helpers/test_app.dart';

class _Restarter implements AppRestarter {
  int restarts = 0;

  @override
  Future<void> restart() async => restarts++;
}

// A time zone no phone running the tests is in, so the device's own is
// always another.
const _chosen = TimeZoneSettings(
  offsetMinutes: 345,
  name: 'NPT',
  isAuto: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(UserTimeZone.resetToDevice);

  final device = DateTime.now().timeZoneOffset;

  group('before the first frame', () {
    test('the copy kept for startup is read; none, or a broken one, is '
        'none', () async {
      expect(
        await readStartupTimeZone(
          MemorySecureStore({timeZoneStartupKey: jsonEncode(_chosen.toJson())}),
        ),
        isA<TimeZoneSettings>()
            .having((s) => s.offsetMinutes, 'offset', 345)
            .having((s) => s.isAuto, 'isAuto', isFalse),
      );
      expect(await readStartupTimeZone(MemorySecureStore()), isNull);
      expect(
        await readStartupTimeZone(
          MemorySecureStore({timeZoneStartupKey: 'not json'}),
        ),
        isNull,
      );
    });

    test('a chosen time zone is put in force; none, or Device location, '
        'is the phone\'s own', () {
      applyStartupTimeZone(_chosen);
      expect(UserTimeZone.currentOffset, const Duration(minutes: 345));
      expect(UserTimeZone.currentName, 'NPT');

      applyStartupTimeZone(null);
      expect(UserTimeZone.currentOffset, device);

      applyStartupTimeZone(
        const TimeZoneSettings(offsetMinutes: 345, name: 'NPT'),
      );
      expect(UserTimeZone.currentOffset, device);
    });
  });

  group('once the settings are read', () {
    late AppDatabase db;
    late MemorySecureStore store;
    late _Restarter restarter;
    late ProviderContainer container;

    setUp(() {
      db = openTestDatabase();
      store = MemorySecureStore();
      restarter = _Restarter();
      container = ProviderContainer(
        overrides: [
          mainSettingsRepositoryProvider.overrideWithValue(
            DriftAppSettingsRepository(db),
          ),
          ...appLockOverrides(store: store),
          appRestarterProvider.overrideWithValue(restarter),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    /// The time zone once the app lock has released the key, as the app
    /// reads it after unlock.
    Future<TimeZoneSettings> afterUnlock() async {
      final released = Completer<void>();
      final sub = container.listen(
        appLockControllerProvider.select((s) => s.keyReleased),
        (_, keyReleased) {
          if (keyReleased && !released.isCompleted) released.complete();
        },
        fireImmediately: true,
      );
      await released.future;
      sub.close();
      return container.read(timeZoneControllerProvider.future);
    }

    test('a chosen time zone already in force is kept for the next start, '
        'with no restart', () async {
      await DriftAppSettingsRepository(db)
          .writeJson(TimeZoneController.settingsKey, _chosen.toJson());
      applyStartupTimeZone(_chosen);

      await afterUnlock();
      await settle();

      expect(restarter.restarts, 0);
      expect(
        (await readStartupTimeZone(store))?.offsetMinutes,
        _chosen.offsetMinutes,
      );
    });

    test('a copy kept at the last start that still matches is not written '
        'again', () async {
      container.dispose();
      container = ProviderContainer(
        overrides: [
          mainSettingsRepositoryProvider.overrideWithValue(
            DriftAppSettingsRepository(db),
          ),
          ...appLockOverrides(store: store),
          appRestarterProvider.overrideWithValue(restarter),
          startupTimeZoneProvider.overrideWithValue(_chosen),
        ],
      );
      await DriftAppSettingsRepository(db)
          .writeJson(TimeZoneController.settingsKey, _chosen.toJson());
      applyStartupTimeZone(_chosen);

      await afterUnlock();
      await settle();

      expect(restarter.restarts, 0);
      expect(store.values[timeZoneStartupKey], isNull);
    });

    test('a chosen time zone not yet in force (no copy at the last start) '
        'starts the app again, once', () async {
      await DriftAppSettingsRepository(db)
          .writeJson(TimeZoneController.settingsKey, _chosen.toJson());
      applyStartupTimeZone(null);

      await afterUnlock();
      await settle();

      expect(restarter.restarts, 1);
      expect(UserTimeZone.currentOffset, const Duration(minutes: 345));
      expect(await readStartupTimeZone(store), isNotNull);
    });

    test('Device location follows the phone, not the offset saved at first '
        'run', () async {
      await DriftAppSettingsRepository(db).writeJson(
        TimeZoneController.settingsKey,
        const TimeZoneSettings(offsetMinutes: 345, name: 'NPT').toJson(),
      );
      applyStartupTimeZone(null);

      final settings = await afterUnlock();
      await settle();

      expect(settings.offset, device);
      expect(restarter.restarts, 0);
      final saved = await DriftAppSettingsRepository(db)
          .readJson(TimeZoneController.settingsKey);
      expect(saved?['offsetMinutes'], device.inMinutes);
    });

    test('choosing another time zone starts the app again', () async {
      applyStartupTimeZone(null);
      await afterUnlock();
      await settle();
      expect(restarter.restarts, 0);

      await container
          .read(timeZoneControllerProvider.notifier)
          .setTimeZone(const Duration(minutes: 345), name: 'NPT');
      await settle();

      expect(restarter.restarts, 1);
      expect(
        (await readStartupTimeZone(store))?.offsetMinutes,
        _chosen.offsetMinutes,
      );
    });
  });
}
