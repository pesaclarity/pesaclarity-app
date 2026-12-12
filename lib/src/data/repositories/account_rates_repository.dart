import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/debts/next_due.dart' show dayKey, fromDayKey;
import '../../domain/savings/account_rate.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// The rates savings accounts earn, for estimates only (see
/// [AccountRates]): never income.
class AccountRatesRepository {
  AccountRatesRepository(this._db);

  final AppDatabase _db;

  /// Every account's rate, by account id.
  Stream<Map<int, AccountRate>> watch() => _db
      .select(_db.accountRates)
      .watch()
      .map((rows) => {for (final r in rows) r.accountId: _toRate(r)});

  /// Sets a money market fund's current yield, as set on [at]; null
  /// removes it.
  Future<void> setYield(int accountId, int? basisPoints, DateTime at) =>
      _db.transaction(() async {
        if (basisPoints == null) {
          await (_db.delete(
            _db.accountRates,
          )..where((r) => r.accountId.equals(accountId))).go();
          return;
        }
        await _db
            .into(_db.accountRates)
            .insertOnConflictUpdate(
              AccountRatesCompanion.insert(
                accountId: Value(accountId),
                rateBasisPoints: basisPoints,
                rateSetAt: at,
                startDay: const Value(null),
                termMonths: const Value(null),
                paidMonthly: const Value(null),
              ),
            );
      });

  /// Sets a fixed deposit's rate and term, as set on [at].
  Future<void> setFixedDeposit(
    int accountId, {
    required int basisPoints,
    required CalendarDate start,
    required int termMonths,
    required bool paidMonthly,
    required DateTime at,
  }) => _db
      .into(_db.accountRates)
      .insertOnConflictUpdate(
        AccountRatesCompanion.insert(
          accountId: Value(accountId),
          rateBasisPoints: basisPoints,
          rateSetAt: at,
          startDay: Value(dayKey(start)),
          termMonths: Value(termMonths),
          paidMonthly: Value(paidMonthly),
        ),
      );
}

AccountRate _toRate(AccountRateRow r) => AccountRate(
  basisPoints: r.rateBasisPoints,
  setAt: r.rateSetAt,
  start: r.startDay == null ? null : fromDayKey(r.startDay!),
  termMonths: r.termMonths,
  paidMonthly: r.paidMonthly ?? false,
);

final accountRatesRepositoryProvider = Provider<AccountRatesRepository>(
  (ref) => AccountRatesRepository(ref.watch(appDatabaseProvider)),
);
