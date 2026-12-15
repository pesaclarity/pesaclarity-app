import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/database_providers.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/manual_records.dart';
import '../../../domain/plan/payday.dart';
import 'plan_providers.dart';

/// Files money in [transactionId] as salary, on the person's say (audit
/// N01, mockup 01 B): only then does it start a payday. Nothing is filed
/// for "No"; the money stays as it was.
Future<void> confirmSalary(WidgetRef ref, int transactionId) async {
  final db = ref.read(appDatabaseProvider);
  final salary = await (db.select(
    db.categories,
  )..where((c) => c.key.equals(salaryKey))).getSingleOrNull();
  if (salary == null) throw StateError('No salary category');
  await setCategoryOverride(db, transactionId, salary.id);
  ref.invalidate(paydayProvider);
}

/// Where Home keeps the money in the person said was not salary, by
/// transaction id (mockup 01 B). Kept in the space's settings; nothing is
/// filed and the money stays as it was.
const notSalaryKey = 'home.notSalary';

/// The transactions the person said were not salary.
final notSalaryProvider = FutureProvider<Set<int>>((ref) async {
  final json = await ref
      .watch(appSettingsRepositoryProvider)
      .readJson(notSalaryKey);
  return {for (final id in (json?['ids'] as List?) ?? const []) id as int};
});

/// Remembers "No, not salary" for [transactionId], so Home stops asking.
Future<void> declineSalary(WidgetRef ref, int transactionId) async {
  final settings = ref.read(appSettingsRepositoryProvider);
  final now = await ref.read(notSalaryProvider.future);
  await settings.writeJson(notSalaryKey, {
    'ids': [
      ...{...now, transactionId},
    ],
  });
  ref.invalidate(notSalaryProvider);
}
