import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../core/providers/provider_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/database/financial_tables.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/leakage_repository.dart';
import '../../../data/repositories/ledger_change_gate.dart';
import '../../../data/repositories/transaction_edits.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../books/application/books_providers.dart';
import '../../debts/application/debt_accounts.dart';
import '../../home/application/home_safe_provider.dart';
import '../../insights/application/leakage_review_providers.dart';
import '../../invoices/application/invoice_providers.dart';
import '../../plan/application/plan_providers.dart';
import '../../sales/application/pay_yourself.dart';
import '../../sales/application/sales_providers.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../tax/application/tax_providers.dart';

/// One job: a name for the log, and the work.
typedef LedgerJob = ({
  String name,
  Future<void> Function(ProviderReader read) run,
});

/// The writes reading a screen used to make, in one place (doc 20 Phase 0
/// step 2; DB-17): matching bills marked paid, closing finished months and
/// their arrears, matching invoices and sales to payments, recording
/// leakage findings and today's daily amount, and the repairs and notes
/// made once when a space opens.
///
/// They run when the app opens a space, after messages are read (the
/// [LedgerChangeGate] holds changes until a read ends) and after each
/// change to the money tables ([FinancialTables.updates]), a short while
/// after the last of a burst, one run at a time, never inside a provider's
/// build. A screen only reads what they stored and follows the change.
///
/// Every job is idempotent: run again with nothing new, it writes nothing.
/// What a run writes is a change too, so a run that wrote something runs
/// once more; a job that keeps writing is stopped after a few runs in a
/// row, until the next change from elsewhere.
///
/// A run in which a job failed, such as on "database is locked", runs
/// again a [retryDelay] later, then twice as long, a few times, so what it
/// had to write is not left until some other change comes; after that it
/// waits for the next change, or the next time the space opens. Each job's
/// work is noted on its database ([DatabaseFileLock.working]), so closing a
/// space's connection waits for the job under way (DB-17).
class LedgerJobs {
  LedgerJobs(
    this._ref, {
    this.debounce = defaultDebounce,
    this.retryDelay = defaultRetryDelay,
    List<LedgerJob>? onOpen,
    List<LedgerJob>? onChange,
  }) : _onOpen = onOpen ?? openJobs,
       _onChange = onChange ?? changeJobs;

  final Ref _ref;
  final List<LedgerJob> _onOpen;
  final List<LedgerJob> _onChange;

  /// How long after the last change a run starts.
  final Duration debounce;

  static const defaultDebounce = Duration(milliseconds: 400);

  /// How long after a run in which a job failed it runs again, the first
  /// time; each further time waits twice as long.
  final Duration retryDelay;

  static const defaultRetryDelay = Duration(seconds: 2);

  /// The runs again after failures, before waiting for the next change.
  static const _maxRetries = 5;

  /// How long one job may take before the others go on without it.
  static const _jobTimeout = Duration(minutes: 2);

  /// The runs in a row that changes made by the runs themselves may start.
  static const _maxRunsInARow = 4;

  /// Run once when the app opens a space.
  static final List<LedgerJob> openJobs = [
    (name: 'pairing own transfers', run: pairHistoryOnce),
    (name: 'noting the space kind', run: noteSpaceKind),
    // Phase 1, S4: what Recently deleted kept for 30 days goes, down to a
    // tombstone that stops reimport, whether or not the screen is opened.
    (
      name: 'letting go of old deletions',
      run: (read) => read(transactionEditsProvider).forgetOld(),
    ),
    (
      name: 'the tax upgrade',
      run: (read) => TaxSettingsController.upgradeOnce(
        read(appSettingsRepositoryProvider),
        read(activeSpaceProvider).kind,
        CalendarDate.local(read(clockProvider)()),
      ),
    ),
  ];

  /// Run when the space opens and after each change.
  static final List<LedgerJob> changeJobs = [
    (name: 'matching bills marked paid', run: matchMarkedPaid),
    (name: 'linking debts to their account', run: linkDebtAccounts),
    (name: 'closing finished months', run: keepMonthsClosed),
    (name: 'matching invoices', run: matchInvoicePayments),
    (name: 'matching sales', run: matchWaitingSales),
    (name: 'filing pay from a business', run: matchPayInPersonal),
    (
      name: 'recording leakage',
      run: (read) async {
        await raiseLeakage(
          read(leakageRepositoryProvider),
          now: read(clockProvider)(),
        );
      },
    ),
    (
      name: "keeping today's daily amount",
      run: (read) async {
        if (read(activeSpaceProvider).kind != SpaceKind.personal) return;
        await keepTodaysDailyAmount(read);
      },
    ),
  ];

  StreamSubscription<void>? _changes;
  Timer? _timer;
  Timer? _retryTimer;
  Future<void>? _running;
  var _again = false;
  var _failed = false;
  var _retries = 0;
  var _inARow = 0;
  var _opened = false;
  var _stopped = false;
  final _started = Completer<void>();

  /// Completes once every job has run once since the space opened.
  Future<void> get started => _started.future;

  /// Follows changes and runs the jobs once soon.
  void start() {
    final db = _ref.read(appDatabaseProvider);
    _changes ??= _ref
        .read(ledgerChangeGateProvider)
        .gate(FinancialTables.updates(db))
        .listen((_) => _changed());
    poke();
  }

  void _changed() {
    if (_stopped) return;
    // Written during a run, by the run or by someone else: run once more
    // when it ends.
    if (_running != null) {
      _again = true;
      return;
    }
    // A change from elsewhere gives failing jobs their tries again.
    _retries = 0;
    poke();
  }

  /// Runs every job a [debounce] from now, once however many pokes come
  /// meanwhile.
  void poke() {
    if (_stopped) return;
    _timer?.cancel();
    _timer = Timer(debounce, () {
      _timer = null;
      unawaited(run());
    });
  }

  /// Runs every job now, or once more after the run under way; completes
  /// when no run is under way or due.
  Future<void> run() async {
    if (_stopped) return;
    if (_running != null) {
      _again = true;
    } else {
      _running = _loop().whenComplete(() => _running = null);
    }
    await idle;
  }

  /// Completes once no run is under way and none is waiting to start.
  Future<void> get idle async {
    while (_running != null) {
      await _running;
    }
  }

  Future<void> _loop() async {
    do {
      _again = false;
      _failed = false;
      if (!_opened) {
        _opened = true;
        await _each(_onOpen);
      }
      await _each(_onChange);
      if (!_started.isCompleted) _started.complete();
      // The notices of what the run wrote arrive while it is still under
      // way, so they run it once more rather than start another chain.
      await Future<void>.delayed(Duration.zero);
      // A run that changed nothing ends the chain.
      _inARow = _again ? _inARow + 1 : 0;
    } while (_again && !_stopped && _inARow < _maxRunsInARow);
    if (_again && kDebugMode) {
      debugPrint('Ledger jobs kept writing; waiting for the next change.');
    }
    _again = false;
    if (_failed) {
      _retryLater();
    } else {
      _retries = 0;
    }
  }

  /// Runs every job again a while after a run in which one failed: what it
  /// had to write is never left waiting for a change that may not come.
  void _retryLater() {
    if (_stopped) return;
    if (_retries >= _maxRetries) {
      if (kDebugMode) {
        debugPrint('Ledger jobs kept failing; waiting for the next change.');
      }
      return;
    }
    final wait = retryDelay * (1 << _retries);
    _retries++;
    _retryTimer?.cancel();
    _retryTimer = Timer(wait, () {
      _retryTimer = null;
      unawaited(run());
    });
  }

  Future<void> _each(List<LedgerJob> jobs) async {
    for (final job in jobs) {
      if (_stopped) return;
      // What a job reads is listened to while it runs: a provider nothing
      // listens to is paused and would never give its value.
      final listened = <ProviderSubscription<Object?>>[];
      T read<T>(ProviderListenable<T> provider) {
        final subscription = _ref.listen<T>(provider, (_, _) {});
        listened.add(subscription);
        return subscription.read();
      }

      try {
        // Its database's close waits for it (DB-17).
        await _ref
            .read(databaseFileLockProvider)
            .working(
              _ref.read(appDatabaseProvider),
              job.run(read).timeout(_jobTimeout),
            );
      } on Object catch (error) {
        // One job failing leaves the others to run; the run goes again a
        // while later ([_retryLater]), and at the next change.
        _failed = true;
        if (kDebugMode) debugPrint('Ledger job ${job.name} failed: $error');
      } finally {
        for (final s in listened) {
          s.close();
        }
      }
    }
  }

  /// Stops following changes and waits for a run under way.
  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _changes?.cancel();
    _changes = null;
    await idle;
    if (!_started.isCompleted) _started.complete();
  }
}

/// The open space's [LedgerJobs], started when first read: the app shell
/// keeps it while the app is open. A new space starts its own.
final ledgerJobsProvider = Provider<LedgerJobs>((ref) {
  // A new space or another database starts again.
  ref.watch(appDatabaseProvider);
  ref.watch(activeSpaceProvider);
  final jobs = LedgerJobs(ref)..start();
  ref.onDispose(() => unawaited(jobs.stop()));
  return jobs;
});
