import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/leakage_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/insights/leakage_assessment.dart';
import '../../../domain/insights/leakage_rules.dart';

/// The leakage rules run over the last four months (R5 needs them), their
/// findings recorded as potential, and the ones still waiting for review
/// (12-leakage-rules.md §4). Reads only recent rows, so a long history
/// costs nothing extra.
final leakageReviewProvider = FutureProvider<List<LeakageFinding>>((ref) {
  ref.watch(ledgerChangesProvider);
  return raiseLeakage(
    ref.watch(leakageRepositoryProvider),
    now: ref.watch(clockProvider)(),
  );
});

/// Runs the rules over the last four months and records their findings;
/// returns those waiting for review. Idempotent.
Future<List<LeakageFinding>> raiseLeakage(
  LeakageRepository repository, {
  required DateTime now,
}) async {
  final local = now.toLocal();
  final rows = await repository.evidence(
    since: DateTime(local.year, local.month - 3),
  );
  return repository.raise(detectLeakage(rows, now: now), at: now);
}

/// Confirms or dismisses [finding]; Insights and the queue then re-read.
Future<void> decideLeakage(
  WidgetRef ref,
  LeakageFinding finding,
  LeakageState state, {
  String? reason,
}) async {
  await ref
      .read(leakageRepositoryProvider)
      .decide(finding, state, at: ref.read(clockProvider)(), reason: reason);
  ref.invalidate(leakageReviewProvider);
}
