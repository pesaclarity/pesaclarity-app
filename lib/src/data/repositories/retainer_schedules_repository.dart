import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// An engagement's monthly retainer (mockup 06 C, schema 81).
class RetainerSchedulesRepository {
  RetainerSchedulesRepository(this._db);

  final AppDatabase _db;

  /// Plans [months] months of [amountMinor] in [currency] from [from]. A
  /// month already planned is left as it is, never overwritten.
  Future<void> plan(
    int engagementId, {
    required YearMonth from,
    required int months,
    required int amountMinor,
    required String currency,
  }) => _db.transaction(() async {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be > 0');
    }
    if (months < 1 || months > 36) {
      throw ArgumentError.value(months, 'months', 'must be 1 to 36');
    }
    for (var i = 0; i < months; i++) {
      await _db
          .into(_db.retainerSchedules)
          .insert(
            RetainerSchedulesCompanion.insert(
              engagementId: engagementId,
              period: '${from.addMonths(i)}',
              amountMinor: amountMinor,
              currency: currency,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  });

  /// The schedule, newest month first.
  Future<List<RetainerScheduleRow>> schedule(int engagementId) =>
      (_db.select(_db.retainerSchedules)
            ..where((r) => r.engagementId.equals(engagementId))
            ..orderBy([(r) => OrderingTerm.desc(r.period)]))
          .get();

  /// Links [period]'s month to invoice [invoiceId], once.
  Future<void> linkInvoice(int engagementId, String period, int invoiceId) =>
      (_db.update(_db.retainerSchedules)..where(
            (r) =>
                r.engagementId.equals(engagementId) &
                r.period.equals(period) &
                r.invoiceId.isNull(),
          ))
          .write(RetainerSchedulesCompanion(invoiceId: Value(invoiceId)));
}

final retainerSchedulesRepositoryProvider =
    Provider<RetainerSchedulesRepository>(
      (ref) => RetainerSchedulesRepository(ref.watch(appDatabaseProvider)),
    );
