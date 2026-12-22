// Shared set-up for the business-side lineage repros (L2). Synthetic data
// only: invented client names, no real KRA or eTIMS identifiers.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/money.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/currency/application/currency_controller.dart';

import '../test/helpers/test_app.dart';

/// "Today" for every lineage repro: late November 2026.
final linNow = DateTime.utc(2026, 11, 27, 9);
final linToday = CalendarDate(2026, 11, 27);

/// A fresh business-space database (consulting posts only in a space that
/// makes a profit, doc 18 §10).
Future<AppDatabase> businessDb() async {
  final db = openTestDatabase();
  addTearDown(db.close);
  addTearDown(() => BaseCurrency.code = 'KES');
  await db.becomeSpace(SpaceKind.business);
  return db;
}

/// A provider container on [db] with the clock at [linNow].
ProviderContainer linContainer(
  AppDatabase db, {
  List<Override> extra = const [],
}) {
  final c = ProviderContainer(
    overrides: [
      ...extra,
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => linNow),
      deviceRegionProvider.overrideWithValue('KE'),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

var _drafts = 0;

/// Issues one KES consulting invoice for one day of work at [dayMinor],
/// worked on [workOn] and issued on [issueOn]. Returns its id.
Future<int> issueKesInvoice(
  AppDatabase db, {
  int dayMinor = 10000000,
  CalendarDate? workOn,
  CalendarDate? issueOn,
  String client = 'Sample Client Ltd',
}) async {
  final repo = ConsultingBillingRepository(db);
  final work = workOn ?? CalendarDate(2026, 11, 2);
  final issue = issueOn ?? CalendarDate(2026, 11, 5);
  final clientId = await repo.addClient(
    name: '$client ${++_drafts}',
    defaultCurrency: 'KES',
    at: linNow,
  );
  await repo.addDayRate(
    clientId: clientId,
    amountMinor: dayMinor,
    currency: 'KES',
    effectiveFrom: CalendarDate(2026, 1, 1),
    at: linNow,
  );
  await repo.logTime(
    clientId: clientId,
    date: work,
    minutes: 480,
    task: 'Advisory',
    at: linNow,
  );
  final id = await repo.draftForPeriod(
    clientId: clientId,
    from: CalendarDate(work.year, work.month, 1),
    to: CalendarDate(work.year, work.month + 1, 1).addDays(-1),
    requestId: 'lin-$_drafts',
    at: linNow,
    reference: 'KES',
  );
  await repo.issue(id, on: issue);
  return id;
}
