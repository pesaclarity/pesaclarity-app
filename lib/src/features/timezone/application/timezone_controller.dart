import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/app_settings_repository.dart';
import '../../../domain/time/calendar.dart';
import '../../security/application/app_lock_controller.dart';
import '../../security/data/secure_store.dart';
import '../../spaces/data/space_files.dart';

/// Predefined common timezones for user selection.
class TimeZoneOption {
  const TimeZoneOption({
    required this.name,
    required this.label,
    required this.offsetMinutes,
  });

  final String name;
  final String label;
  final int offsetMinutes;

  Duration get offset => Duration(minutes: offsetMinutes);
}

const commonTimeZones = <TimeZoneOption>[
  TimeZoneOption(
    name: 'EAT',
    label: 'East Africa Time (Nairobi, Kampala, Dar es Salaam)',
    offsetMinutes: 180,
  ),
  TimeZoneOption(
    name: 'CAT',
    label: 'Central Africa Time (Kigali, Harare, Lusaka, Maputo)',
    offsetMinutes: 120,
  ),
  TimeZoneOption(
    name: 'WAT',
    label: 'West Africa Time (Lagos, Kinshasa, Luanda, Yaoundé)',
    offsetMinutes: 60,
  ),
  TimeZoneOption(
    name: 'GMT',
    label: 'Greenwich Mean Time (Accra, Dakar, London)',
    offsetMinutes: 0,
  ),
  TimeZoneOption(
    name: 'CET',
    label: 'Central European Time (Paris, Berlin, Rome)',
    offsetMinutes: 60,
  ),
  TimeZoneOption(
    name: 'SAST',
    label: 'South Africa Standard Time (Johannesburg, Cape Town)',
    offsetMinutes: 120,
  ),
  TimeZoneOption(
    name: 'GST',
    label: 'Gulf Standard Time (Dubai, Abu Dhabi, Muscat)',
    offsetMinutes: 240,
  ),
  TimeZoneOption(
    name: 'IST',
    label: 'India Standard Time (New Delhi, Mumbai)',
    offsetMinutes: 330,
  ),
  TimeZoneOption(
    name: 'EST',
    label: 'Eastern Time (New York, Toronto)',
    offsetMinutes: -300,
  ),
  TimeZoneOption(
    name: 'CST',
    label: 'Central Time (Chicago, Mexico City)',
    offsetMinutes: -360,
  ),
  TimeZoneOption(
    name: 'PST',
    label: 'Pacific Time (Los Angeles, Vancouver)',
    offsetMinutes: -480,
  ),
];

@immutable
class TimeZoneSettings {
  const TimeZoneSettings({
    required this.offsetMinutes,
    this.name,
    this.isAuto = true,
  });

  factory TimeZoneSettings.fromJson(Map<String, Object?> json) {
    return TimeZoneSettings(
      offsetMinutes:
          json['offsetMinutes'] as int? ??
          DateTime.now().timeZoneOffset.inMinutes,
      name: json['name'] as String?,
      isAuto: json['isAuto'] as bool? ?? true,
    );
  }

  final int offsetMinutes;
  final String? name;
  final bool isAuto;

  Duration get offset => Duration(minutes: offsetMinutes);

  String get displayName {
    final formatted = UserTimeZone.formatOffset(offset);
    if (isAuto) {
      return name != null && name!.isNotEmpty
          ? '$name ($formatted) · Device location'
          : '$formatted · Device location';
    }
    return name != null && name!.isNotEmpty ? '$name ($formatted)' : formatted;
  }

  Map<String, Object?> toJson() => {
    'offsetMinutes': offsetMinutes,
    'name': name,
    'isAuto': isAuto,
  };
}

/// Where a copy of the time zone is kept for the start of each session,
/// before the database is unlocked: the lock's own store, as the look's.
const timeZoneStartupKey = 'timezone.startup';

/// The phone's own time zone, as Device location follows it.
TimeZoneSettings deviceTimeZone() {
  final now = DateTime.now();
  return TimeZoneSettings(
    offsetMinutes: now.timeZoneOffset.inMinutes,
    name: now.timeZoneName,
  );
}

/// The copy of the time zone kept for startup; null when there is none or it
/// cannot be read.
Future<TimeZoneSettings?> readStartupTimeZone(SecureStore store) async {
  try {
    final raw = await store.read(timeZoneStartupKey);
    if (raw == null) return null;
    final json = jsonDecode(raw);
    return json is Map<String, Object?>
        ? TimeZoneSettings.fromJson(json)
        : null;
  } on Object {
    return null;
  }
}

/// Puts [settings] in force before the first frame, so nothing is ever
/// worked out at another offset; with none, or with Device location, the
/// phone's own. Called on every start, as [UserTimeZone] outlives a
/// restart.
void applyStartupTimeZone(TimeZoneSettings? settings) {
  if (settings == null) {
    UserTimeZone.resetToDevice();
    return;
  }
  final zone = settings.isAuto ? deviceTimeZone() : settings;
  UserTimeZone.set(zone.offset, name: zone.name);
}

/// The copy read before the first frame (null when there was none); `main`
/// overrides it.
final startupTimeZoneProvider = Provider<TimeZoneSettings?>((ref) => null);

/// Controller managing the user's location-based or manually selected timezone.
/// Persists the active timezone in the local SQLite db (`app_settings`), the
/// source of truth, and keeps a copy for the start of the next session
/// ([readStartupTimeZone]).
///
/// Days, months and periods are worked out from [UserTimeZone] everywhere,
/// so when the offset in force changes, the app starts again in a new
/// provider scope and every figure is worked out afresh.
class TimeZoneController extends AsyncNotifier<TimeZoneSettings> {
  static const settingsKey = 'timezone.settings';

  AppSettingsRepository get _settings =>
      ref.read(mainSettingsRepositoryProvider);

  @override
  Future<TimeZoneSettings> build() async {
    final released = ref.watch(
      appLockControllerProvider.select((s) => s.keyReleased),
    );
    // A read while the app is locked would wait for the key; until then the
    // time zone put in force at startup stands.
    if (!released) {
      final early = ref.watch(startupTimeZoneProvider);
      return early == null || early.isAuto ? deviceTimeZone() : early;
    }
    final saved = await _settings.readJson(settingsKey);
    var settings = saved == null
        ? deviceTimeZone()
        : TimeZoneSettings.fromJson(saved);
    // Device location follows the phone, which may have moved since.
    if (settings.isAuto) settings = deviceTimeZone();
    if (saved == null || jsonEncode(saved) != jsonEncode(settings.toJson())) {
      await _settings.writeJson(settingsKey, settings.toJson());
    }
    await _put(settings, kept: ref.read(startupTimeZoneProvider));
    return settings;
  }

  Future<void> setTimeZone(
    Duration offset, {
    String? name,
    bool isAuto = false,
  }) async {
    final updated = TimeZoneSettings(
      offsetMinutes: offset.inMinutes,
      name: name,
      isAuto: isAuto,
    );
    await _settings.writeJson(settingsKey, updated.toJson());
    state = AsyncData(updated);
    await _put(updated);
  }

  Future<void> useDeviceLocation() async {
    final now = DateTime.now();
    await setTimeZone(now.timeZoneOffset, name: now.timeZoneName, isAuto: true);
  }

  /// Keeps the copy for startup unless it is already [kept], puts
  /// [settings] in force, and starts the app again when that changed the
  /// offset.
  Future<void> _put(TimeZoneSettings settings, {TimeZoneSettings? kept}) async {
    if (kept == null ||
        jsonEncode(kept.toJson()) != jsonEncode(settings.toJson())) {
      await _keepStartupCopy(settings);
    }
    final changed = UserTimeZone.currentOffset != settings.offset;
    UserTimeZone.set(settings.offset, name: settings.name);
    if (!changed) return;
    final restarter = ref.read(appRestarterProvider);
    // After this build or write has finished, not inside it.
    unawaited(Future(restarter.restart));
  }

  /// The copy is a convenience: without it the next session starts at the
  /// phone's offset and starts again once the settings are read.
  Future<void> _keepStartupCopy(TimeZoneSettings settings) async {
    try {
      await ref
          .read(secureStoreProvider)
          .write(timeZoneStartupKey, jsonEncode(settings.toJson()));
    } on Object {
      // Kept in the database either way.
    }
  }
}

final timeZoneControllerProvider =
    AsyncNotifierProvider<TimeZoneController, TimeZoneSettings>(
      TimeZoneController.new,
    );

final userTimeZoneProvider = Provider<TimeZoneSettings>((ref) {
  return ref.watch(timeZoneControllerProvider).value ??
      TimeZoneSettings(
        offsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
        name: DateTime.now().timeZoneName,
      );
});
