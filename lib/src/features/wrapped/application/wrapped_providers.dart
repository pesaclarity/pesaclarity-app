import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/database/space_databases.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/hours_repository.dart';
import '../../../data/repositories/ledger_history.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../data/repositories/year_review_queries.dart';
import '../../../domain/ledger/ledger_totals.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/wrapped/year_review.dart';
import '../../auth/application/auth_controller.dart';
import '../../currency/application/currency_controller.dart';
import '../../export/application/export_service.dart';
import '../../ledger/application/ledger_queries_providers.dart';

/// A day to use as today for "Your year", for trying it out of season:
/// `--dart-define=WRAP_TODAY=2026-12-01`. Empty in real builds.
const wrapTodayDefine = String.fromEnvironment('WRAP_TODAY');

/// Today, as "Your year" reads it: [wrapTodayDefine] when given, else the
/// clock's day. Tests override it to try other days.
final wrapTodayProvider = Provider<CalendarDate>((ref) {
  if (DateTime.tryParse(wrapTodayDefine) case final day?) {
    return CalendarDate(day.year, day.month, day.day);
  }
  return CalendarDate.local(ref.watch(clockProvider)());
});

/// Whether the story keeps still: no moving on by itself and nothing
/// drifting, as with reduced motion. Tests set it to settle.
final wrapStillProvider = Provider<bool>((ref) => false);

/// The year "Your year" is about today; null outside December and January.
final wrapYearProvider = Provider<int?>(
  (ref) => wrapYearOn(ref.watch(wrapTodayProvider)),
);

/// The years whose "Your year" has opened, kept with the app's settings.
class WrapSeenController extends AsyncNotifier<Set<int>> {
  static const settingsKey = 'wrapped.seen';

  @override
  Future<Set<int>> build() async {
    final json = await ref
        .watch(mainSettingsRepositoryProvider)
        .readJson(settingsKey);
    return {
      for (final y in (json?['years'] as List<Object?>?) ?? const [])
        if (y is int) y,
    };
  }

  Future<void> markSeen(int year) async {
    final years = {...await future, year};
    await ref.read(mainSettingsRepositoryProvider).writeJson(settingsKey, {
      'years': years.toList()..sort(),
    });
    state = AsyncData(years);
  }
}

final wrapSeenProvider = AsyncNotifierProvider<WrapSeenController, Set<int>>(
  WrapSeenController.new,
);

/// Which story: a year of one space.
typedef WrapKey = ({int year, String spaceId});

/// The years with any transaction, newest first, each with the spaces
/// (Personal, and those that make a profit) whose records reach it, and
/// the spaces that could not be read: a space that fails to open is named,
/// never taken for one with no records.
typedef WrapYears = ({
  List<({int year, List<WrapSpace> spaces})> years,
  List<String> unread,
});

/// The spaces a story can be about, Personal first, as the list has them.
Future<List<WrapSpace>> _wrapSpaces(SpaceDatabases databases) async {
  final listed = await databases.listed();
  return [
    if (!listed.any((s) => s.id == personalSpaceId))
      (id: personalSpaceId, name: 'Personal', kind: SpaceKind.personal),
    for (final s in listed)
      if (hasWrap(s.kind)) (id: s.id, name: s.name, kind: s.kind),
  ];
}

/// Every year with a story in "Annual reviews", by space (see [WrapYears]).
final yearsWithDataProvider = FutureProvider<WrapYears>((ref) async {
  ref.watch(ledgerChangesProvider);
  final databases = ref.watch(spaceDatabasesProvider);
  final thisYear = ref.watch(wrapTodayProvider).year;
  final bySpace = <int, List<WrapSpace>>{};
  final unread = <String>[];
  for (final space in await _wrapSpaces(databases)) {
    final Set<int> years;
    try {
      years = await _inSpace(databases, space.id, yearsWithTransactions);
    } on Object {
      unread.add(space.name);
      continue;
    }
    for (final y in years) {
      if (y <= thisYear) bySpace.putIfAbsent(y, () => []).add(space);
    }
  }
  final years = bySpace.keys.toList()..sort((a, b) => b.compareTo(a));
  return (
    years: [for (final y in years) (year: y, spaces: bySpace[y]!)],
    unread: unread,
  );
});

/// The space [year]'s story opens on when none is chosen: the open space
/// when its records reach the year, else the first that does, else
/// Personal. A person with only a business gets their business's story.
final wrapDefaultSpaceProvider = FutureProvider.family<String, int>((
  ref,
  year,
) async {
  final years = await ref.watch(yearsWithDataProvider.future);
  final spaces = [
    for (final y in years.years)
      if (y.year == year) ...y.spaces,
  ];
  final active = ref.watch(activeSpaceIdProvider);
  if (spaces.any((s) => s.id == active)) return active;
  return spaces.firstOrNull?.id ?? personalSpaceId;
});

/// "Your year" for one year of one space, worked out on the phone from the
/// space's shared query layer (the figures Home, Insights and the reports
/// show), against the same days the year before when its records cover
/// them. This year's runs up to today. Personal's lists each business
/// space's profit on its own books, never adding it in. Null for a space
/// that is not on the list or gets no story. A space that cannot be read
/// is an error, never an empty year.
final yearReviewProvider = FutureProvider.family<YearReview?, WrapKey>((
  ref,
  key,
) async {
  // The open space's records: a change there changes its year (DB-15).
  ref.watch(ledgerChangesProvider);
  final year = key.year;
  final today = ref.watch(wrapTodayProvider);
  final databases = ref.watch(spaceDatabasesProvider);
  // The currency settings settle first, as the shared query layer's read
  // does: a provider only read, not listened to, is not rebuilt when the
  // converter changes while it loads, and would wait for good.
  try {
    await ref.watch(currencyControllerProvider.future);
  } on Object {
    // No settings read: the converter has no rates.
  }
  final converter = ref.watch(currencyConverterProvider);
  final name = ref.watch(displayNameProvider)?.trim().split(' ').first;
  final spaces = await _wrapSpaces(databases);
  final space = spaces.where((s) => s.id == key.spaceId).firstOrNull;
  if (space == null) return null;
  final yearFrom = CalendarDate(year, 1, 1);
  final yearTo = today.isBefore(CalendarDate(year + 1, 1, 1))
      ? today.addDays(1)
      : CalendarDate(year + 1, 1, 1);
  // The year before too, for its comparison.
  final partsFrom = CalendarDate(year - 1, 1, 1).startInstant;
  final partsTo = CalendarDate(year + 1, 1, 1).startInstant;
  final active = ref.read(activeSpaceIdProvider);

  Future<SpaceLedger> ledgerOf(String id, AppDatabase db) async {
    if (id != active) {
      return readSpaceLedger(
        db,
        converter: converter,
        from: partsFrom,
        to: partsTo,
      );
    }
    // The open space: the snapshot and history every page reads.
    final queries = await readLedgerQueries(ref);
    return (
      queries: queries,
      history: await readLedgerHistory(
        ref,
        from: DateTime.utc(1970),
        to: DateTime.utc(9999),
      ),
      parts: await DriftTransactionsRepository(
        db,
        converter: converter,
      ).categoryEntries(from: partsFrom, to: partsTo),
    );
  }

  // Other spaces' years on their own books: each one's profit for
  // Personal's list, and what they earned for the spending personality.
  final lines = <WrapBusinessLine>[];
  var businessIncome = (now: 0, before: 0);
  if (space.kind == SpaceKind.personal) {
    for (final other in spaces) {
      if (other.id == space.id) continue;
      try {
        final line = await _inSpace(databases, other.id, (db) async {
          final read = await ledgerOf(other.id, db);
          LedgerTotals totals(CalendarDate a, CalendarDate b) => read.queries
              .totals(FinancialScope.days(other.id, a, b.addDays(-1)))
              .value;
          final scope = FinancialScope.days(
            other.id,
            yearFrom,
            yearTo.addDays(-1),
          );
          return (
            hasRecords: read.history.any(
              (e) => !e.date.isBefore(yearFrom) && e.date.isBefore(yearTo),
            ),
            profit: read.queries.profit(scope).value,
            income: totals(yearFrom, yearTo).incomeMinor,
            before: totals(
              yearBefore(yearFrom),
              yearBefore(yearTo),
            ).incomeMinor,
            currency: scope.currency,
          );
        });
        if (!line.hasRecords) continue;
        lines.add((
          name: other.name,
          currency: line.currency,
          profitMinor: line.profit,
        ));
        businessIncome = (
          now: businessIncome.now + line.income,
          before: businessIncome.before + line.before,
        );
      } on Object {
        lines.add((name: other.name, currency: '', profitMinor: null));
      }
    }
  }

  return _inSpace(databases, space.id, (db) async {
    final read = await ledgerOf(space.id, db);
    final business = space.kind.makesProfit;
    return YearReview.read(
      read.queries,
      history: read.history,
      parts: read.parts,
      space: space,
      year: year,
      today: today,
      categoryKeys: await categoryKeys(db),
      businessIncomeMinor: businessIncome,
      hours: business
          ? await DriftHoursRepository(db).between(yearFrom, yearTo)
          : const [],
      invoices: business
          ? await wrapInvoices(db, from: yearFrom)
          : const <WrapInvoice>[],
      sales: business ? await salesBetween(db, from: yearFrom, to: yearTo) : 0,
      businesses: lines,
      name: name == null || name.isEmpty ? null : name,
    );
  });
});

Future<T> _inSpace<T>(
  SpaceDatabases databases,
  String id,
  Future<T> Function(AppDatabase db) work,
) async {
  final (db, close) = await databases.open(id);
  try {
    return await work(db);
  } finally {
    if (close) await db.close();
  }
}

/// The story to open by itself now, once: in December, when this year has
/// not opened and a space's records reach it. Null otherwise.
final wrapOpensItselfProvider = FutureProvider<WrapKey?>((ref) async {
  final today = ref.watch(wrapTodayProvider);
  if (today.month != 12) return null;
  final seen = await ref.watch(wrapSeenProvider.future);
  if (seen.contains(today.year)) return null;
  final years = await ref.watch(yearsWithDataProvider.future);
  final opens = wrapOpensItself(
    today,
    seenYears: seen,
    hasTransactions: years.years.any((y) => y.year == today.year),
  );
  if (!opens) return null;
  return (
    year: today.year,
    spaceId: await ref.watch(wrapDefaultSpaceProvider(today.year).future),
  );
});

/// Shares a PNG of the share card for a year through the phone's share
/// sheet.
final shareYearCardProvider =
    Provider<Future<void> Function(Uint8List png, int year)>(
      (ref) => (png, year) async {
        final dir = await ref.read(exportCacheDirectoryProvider)();
        final file = File('${dir.path}/your-$year.png');
        await file.writeAsBytes(png, flush: true);
        await ref
            .read(fileSharerProvider)
            .share(file, mimeType: 'image/png', subject: 'My $year');
      },
    );
