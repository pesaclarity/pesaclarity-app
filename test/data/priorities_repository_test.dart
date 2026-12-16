// SC-6 spending priorities: one rule per target, cleared with null.
// Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/priorities_repository.dart';
import 'package:pesaclarity/src/domain/priorities/spending_priorities.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  test('set, change and clear a category priority', () async {
    final repo = PrioritiesRepository(db);
    final at = DateTime.utc(2026, 12, 16);
    await repo.set(
      PriorityTarget.category,
      4,
      SpendingPriority.basic,
      at: at,
      effectiveFrom: at,
    );
    await repo.set(PriorityTarget.category, 4, SpendingPriority.luxury, at: at);
    final rules = await repo.all();
    expect(rules, hasLength(1));
    expect(rules.single.priority, SpendingPriority.luxury);
    expect(rules.single.effectiveFrom, isNull);
    await repo.set(PriorityTarget.category, 4, null, at: at);
    expect(await repo.all(), isEmpty);
  });
}
