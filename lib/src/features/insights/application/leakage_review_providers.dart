import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/leakage_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/insights/leakage_assessment.dart';
import '../../../domain/insights/leakage_rules.dart';

/// The leakage rules run over the last four months (R5 needs them) and the
/// findings still waiting for review (12-leakage-rules.md §4). Reads only
/// recent rows, so a long history costs nothing extra. Reading writes
/// nothing: [raiseLeakage], a job, records the findings (DB-17).
final leakageReviewProvider = FutureProvider<List<LeakageFinding>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final repository = ref.watch(leakageRepositoryProvider);
  final now = ref.watch(clockProvider)();
  return repository.waiting(await _findings(repository, now));
});

/// What the rules find over the last four months.
Future<List<LeakageFinding>> _findings(
  LeakageRepository repository,
  DateTime now,
) async {
  final local = now.toLocal();
  final rows = await repository.evidence(
    since: DateTime(local.year, local.month - 3),
  );
  return detectLeakage(rows, now: now);
}

/// Runs the rules over the last four months and records their findings as
/// potential; returns those waiting for review. Idempotent: an unchanged
/// finding writes nothing.
///
/// A job (`LedgerJobs`): it runs when the app opens a space, after
/// messages are read and after each change to the ledger, never while
/// Insights reads (DB-17).
Future<List<LeakageFinding>> raiseLeakage(
  LeakageRepository repository, {
  required DateTime now,
}) async => repository.raise(await _findings(repository, now), at: now);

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
