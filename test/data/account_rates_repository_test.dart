import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_rates_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  late AppDatabase db;
  late AccountRatesRepository rates;
  late int account;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    rates = AccountRatesRepository(db);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Etica MMF',
            type: AccountType.moneyMarket,
            openingDate: DateTime.utc(2026),
          ),
        );
  });

  tearDown(() => db.close());

  test('a yield is kept with when it was set, and can be removed', () async {
    await rates.setYield(account, 1120, DateTime.utc(2026, 12, 2));
    var all = await rates.watch().first;
    expect(all[account]!.basisPoints, 1120);
    expect(all[account]!.setAt.toUtc(), DateTime.utc(2026, 12, 2));
    expect(all[account]!.start, isNull);

    await rates.setYield(account, 1100, DateTime.utc(2026, 12, 5));
    all = await rates.watch().first;
    expect(all[account]!.basisPoints, 1100);

    await rates.setYield(account, null, DateTime.utc(2026, 12, 6));
    expect(await rates.watch().first, isEmpty);
  });

  Future<List<(int, DateTime, String)>> history() async => [
    for (final h in await (db.select(
      db.accountRateHistory,
    )..orderBy([(h) => OrderingTerm.asc(h.effectiveFrom)])).get())
      (h.rateBasisPoints, h.effectiveFrom.toUtc(), h.source),
  ];

  test('each yield set is kept in its history from when it was set; '
      'removing the yield keeps the history', () async {
    await rates.setYield(account, 1120, DateTime.utc(2026, 12, 2));
    await rates.setYield(account, 1100, DateTime.utc(2026, 12, 5));
    // Set again for the same moment: that row is corrected, not doubled.
    await rates.setYield(account, 1105, DateTime.utc(2026, 12, 5));
    await rates.setYield(account, null, DateTime.utc(2026, 12, 6));
    expect(await history(), [
      (1120, DateTime.utc(2026, 12, 2), 'user'),
      (1105, DateTime.utc(2026, 12, 5), 'user'),
    ]);
  });

  test("a fixed deposit's rate is kept in its history", () async {
    await rates.setFixedDeposit(
      account,
      basisPoints: 1050,
      start: CalendarDate(2026, 12, 1),
      termMonths: 6,
      paidMonthly: true,
      at: DateTime.utc(2026, 12, 1, 9),
    );
    expect(await history(), [(1050, DateTime.utc(2026, 12, 1, 9), 'user')]);
  });

  test("a fixed deposit's terms are kept", () async {
    await rates.setFixedDeposit(
      account,
      basisPoints: 1050,
      start: CalendarDate(2026, 12, 1),
      termMonths: 6,
      paidMonthly: true,
      at: DateTime.utc(2026, 12, 1, 9),
    );
    final rate = (await rates.watch().first)[account]!;
    expect(rate.start, CalendarDate(2026, 12, 1));
    expect(rate.termMonths, 6);
    expect(rate.paidMonthly, isTrue);
    expect(rate.termsOn(20000000)!.maturity, CalendarDate(2027, 6, 1));
  });

  test('rates go with their account', () async {
    await rates.setYield(account, 1120, DateTime.utc(2026, 12, 2));
    await db.customStatement('PRAGMA foreign_keys = ON');
    await (db.delete(db.accounts)..where((a) => a.id.equals(account))).go();
    expect(await rates.watch().first, isEmpty);
  });
}
