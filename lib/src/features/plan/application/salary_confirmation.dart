import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/database_providers.dart';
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
