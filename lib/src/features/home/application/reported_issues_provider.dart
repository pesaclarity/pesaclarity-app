import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/ledger_history.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/home/reported_issue.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';

/// Where reported issues are kept: one JSON document in the space's own
/// encrypted database (doc 10 §2). It travels with the encrypted backup,
/// as every app setting does, and nothing leaves the device.
const reportedIssuesKey = 'reported_issues.v1';

/// Every issue reported in the open space, newest first. Issues on an
/// account that no longer exists are left out.
final reportedIssuesProvider = FutureProvider<List<ReportedIssue>>((ref) async {
  final json = await ref
      .watch(appSettingsRepositoryProvider)
      .readJson(reportedIssuesKey);
  final accounts = ref.watch(balancesOverviewProvider).value;
  final ids = accounts == null
      ? null
      : {for (final a in accounts.accounts) a.account.id};
  final issues = [
    for (final raw in (json?['issues'] as List?) ?? const [])
      if (ReportedIssue.fromJson(raw) case final i?)
        if (i.accountId == null || ids == null || ids.contains(i.accountId)) i,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return issues;
});

/// Open issues, and those still shown on Home.
final openIssuesProvider = Provider<List<ReportedIssue>>(
  (ref) => [
    for (final i
        in ref.watch(reportedIssuesProvider).value ?? const <ReportedIssue>[])
      if (i.open) i,
  ],
);

/// The re-check of one issue: whether records in its scope changed since
/// it was reported (by fingerprint), and whether the engine reconciles its
/// account now. Re-runs whenever the ledger changes.
final issueCheckProvider = FutureProvider.family<IssueCheck?, String>((
  ref,
  id,
) async {
  ref.watch(ledgerChangesProvider);
  final issues = await ref.watch(reportedIssuesProvider.future);
  final issue = issues.where((i) => i.id == id).firstOrNull;
  if (issue == null) return null;
  final entries = await readLedgerHistory(
    ref,
    from: DateTime.utc(1970),
    to: DateTime.utc(3000),
  );
  final now = ledgerFingerprint(
    issueScope(
      entries,
      accountId: issue.accountId,
      from: issue.from,
      to: issue.to,
    ),
  );
  final overview = await ref.watch(balancesOverviewProvider.future);
  final account = issue.accountId == null
      ? null
      : overview.byId(issue.accountId!);
  return IssueCheck(
    changed: now != issue.fingerprint,
    verified:
        account != null &&
        account.check.lastReported != null &&
        account.check.currentGap == null,
  );
});

/// The fingerprint of the records an issue about [accountId] from [from]
/// to [to] would cover now.
Future<String> fingerprintNow(
  WidgetRef ref, {
  required int? accountId,
  required CalendarDate from,
  required CalendarDate to,
}) async {
  final entries = await ref
      .read(transactionsRepositoryProvider)
      .ledgerEntries(from: DateTime.utc(1970), to: DateTime.utc(3000));
  return ledgerFingerprint(
    issueScope(entries, accountId: accountId, from: from, to: to),
  );
}

/// Adds, hides or resolves issues, writing the whole document at once.
class ReportedIssues {
  ReportedIssues(this._ref);

  final WidgetRef _ref;

  Future<List<ReportedIssue>> _all() async {
    final json = await _ref
        .read(appSettingsRepositoryProvider)
        .readJson(reportedIssuesKey);
    return [
      for (final raw in (json?['issues'] as List?) ?? const [])
        ?ReportedIssue.fromJson(raw),
    ];
  }

  Future<void> _save(List<ReportedIssue> issues) async {
    await _ref.read(appSettingsRepositoryProvider).writeJson(
      reportedIssuesKey,
      {
        'issues': [for (final i in issues) i.toJson()],
      },
    );
    _ref.invalidate(reportedIssuesProvider);
  }

  Future<void> add(ReportedIssue issue) async =>
      _save([...await _all(), issue]);

  Future<void> _change(
    String id,
    ReportedIssue Function(ReportedIssue) change,
  ) async => _save([for (final i in await _all()) i.id == id ? change(i) : i]);

  /// Hides [id] from Home's banner; it stays open in Financial health.
  Future<void> hideFromHome(String id) =>
      _change(id, (i) => i.copyWith(hiddenFromHome: true));

  /// The person marks [id] resolved; the engine's check is shown apart.
  Future<void> resolve(String id) {
    final now = _ref.read(clockProvider)();
    return _change(
      id,
      (i) => i.copyWith(status: IssueStatus.resolved, resolvedAt: () => now),
    );
  }

  /// Opens [id] again ("Still wrong"), shown on Home again.
  Future<void> reopen(String id) => _change(
    id,
    (i) => i.copyWith(
      status: IssueStatus.open,
      hiddenFromHome: false,
      resolvedAt: () => null,
    ),
  );
}
