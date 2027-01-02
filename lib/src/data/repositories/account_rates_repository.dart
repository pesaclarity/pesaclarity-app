import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/debts/next_due.dart' show dayKey, fromDayKey;
import '../../domain/savings/account_rate.dart';
import '../../domain/savings/rate_history.dart';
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

  /// Every account's rates by the day each applied from (R-10), by
  /// account id: what estimates are worked at, each day at its own rate.
  Stream<Map<int, RateSchedule>> watchHistory() =>
      (_db.select(_db.accountRateHistory)..orderBy([
            (h) => OrderingTerm.asc(h.effectiveFrom),
            (h) => OrderingTerm.asc(h.id),
          ]))
          .watch()
          .map((rows) {
            final byAccount = <int, List<RatePeriod>>{};
            for (final r in rows) {
              (byAccount[r.accountId] ??= []).add(
                RatePeriod(
                  from: CalendarDate.local(r.effectiveFrom),
                  basisPoints: r.rateBasisPoints,
                  kind: switch (r.interestKind) {
                    'simple' => InterestKind.simple,
                    'compound' => InterestKind.compound,
                    _ => null,
                  },
                  compounding: Compounding.values
                      .where((c) => c.name == r.compounding)
                      .firstOrNull,
                  source: r.source,
                ),
              );
            }
            return {
              for (final MapEntry(:key, :value) in byAccount.entries)
                key: RateSchedule(value),
            };
          });

  /// [basisPoints] as the rate the person says [accountId] earned from
  /// [from] (R-10): added to its history, or correcting the rate already
  /// kept for that day. The latest by day is also its current yield, unless
  /// the account is a fixed deposit, whose terms are left as they are.
  ///
  /// [kind] is how its interest is counted, simple unless the person says
  /// compound; [compounding] is how often compound interest is added
  /// (daily when not said), and is kept only for compound (HX-42).
  Future<void> addRate(
    int accountId,
    int basisPoints,
    CalendarDate from, {
    InterestKind kind = InterestKind.simple,
    Compounding? compounding,
  }) => _db.transaction(() async {
    final at = from.startInstant;
    await _addToHistory(
      accountId,
      basisPoints,
      at,
      kind: kind,
      compounding: kind == InterestKind.compound
          ? compounding ?? Compounding.daily
          : null,
    );
    final later =
        await (_db.select(_db.accountRateHistory)
              ..where(
                (h) =>
                    h.accountId.equals(accountId) &
                    h.effectiveFrom.isBiggerOrEqualValue(
                      from.addDays(1).startInstant,
                    ),
              )
              ..limit(1))
            .get();
    if (later.isNotEmpty) return;
    final current = await (_db.select(
      _db.accountRates,
    )..where((r) => r.accountId.equals(accountId))).getSingleOrNull();
    if (current?.startDay != null) return;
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

  /// Sets a money market fund's current yield, as set on [at]; null
  /// removes it. A yield set is added to its history (version 113, D-25)
  /// as in force from [at]; removing it leaves the history as it was.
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
        await _addToHistory(accountId, basisPoints, at);
      });

  /// Sets a fixed deposit's rate and term, as set on [at].
  Future<void> setFixedDeposit(
    int accountId, {
    required int basisPoints,
    required CalendarDate start,
    required int termMonths,
    required bool paidMonthly,
    required DateTime at,
  }) => _db.transaction(() async {
    await _db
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
    await _addToHistory(accountId, basisPoints, at);
  });

  /// [basisPoints] as the rate the person set for [accountId] from [at]:
  /// one row per account and day it took effect, so setting it again for
  /// the same moment corrects that row. [kind] and [compounding], when the
  /// person said them, are kept with it; left out, nothing is said.
  Future<void> _addToHistory(
    int accountId,
    int basisPoints,
    DateTime at, {
    InterestKind? kind,
    Compounding? compounding,
  }) => _db
      .into(_db.accountRateHistory)
      .insert(
        AccountRateHistoryCompanion.insert(
          accountId: accountId,
          rateBasisPoints: basisPoints,
          effectiveFrom: at,
          interestKind: Value(kind?.name),
          compounding: Value(compounding?.name),
          source: 'user',
          recordedAt: DateTime.now(),
        ),
        onConflict: DoUpdate(
          (_) => AccountRateHistoryCompanion(
            rateBasisPoints: Value(basisPoints),
            source: const Value('user'),
            interestKind: kind == null
                ? const Value.absent()
                : Value(kind.name),
            compounding: kind == null
                ? const Value.absent()
                : Value(compounding?.name),
          ),
          target: [
            _db.accountRateHistory.accountId,
            _db.accountRateHistory.effectiveFrom,
          ],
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
