// Calendar colours: an item on the Work calendar (an hour entry) or the
// Plan bills calendar (a recurring bill) can carry a colour of its own, as
// a palette key (the theme decides the shade), never a raw colour value.
// Synthetic data.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../domain/fixtures.dart';

void main() {
  test('calendar colours are palette keys, set on the item', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final plan = DriftPlanRepository(db);
    final category = (await db.select(db.categories).get()).first.id;
    final bill = await plan.saveRecurring(
      name: 'EXAMPLE rent',
      categoryId: category,
      amountMinor: kes(3000),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 1),
    );
    await plan.setRecurringColour(bill, 'teal');
    expect((await db.select(db.recurring).getSingle()).colour, 'teal');
    await expectLater(
      plan.setRecurringColour(bill, '#FF0000'),
      throwsArgumentError,
    );
    await expectLater(
      plan.setRecurringColour(bill, '0xFF00FF00'),
      throwsArgumentError,
    );
    await plan.setRecurringColour(bill, null);
    expect((await db.select(db.recurring).getSingle()).colour, isNull);
    await expectLater(plan.setRecurringColour(9999, 'teal'), throwsStateError);

    final consulting = ConsultingBillingRepository(db);
    final entry = await db
        .into(db.hourEntries)
        .insert(
          HourEntriesCompanion.insert(
            client: 'EXAMPLE Client',
            what: 'EXAMPLE meeting',
            day: DateTime.utc(2026, 11, 2),
            minutes: 60,
            createdAt: DateTime.utc(2026, 11, 2),
          ),
        );
    await consulting.setEntryColour([entry], 'amber');
    expect((await db.select(db.hourEntries).getSingle()).colour, 'amber');
    await expectLater(
      consulting.setEntryColour([entry], 'Amber!'),
      throwsArgumentError,
    );
  });
}
