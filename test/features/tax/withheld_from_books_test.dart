// DB-32: tax withheld on the Tax screen is what the Books hold as
// withholding, consulting and older withholding alike, and the list of
// withholdings matches it. Figures worked out by hand. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../../helpers/lin_biz_helpers.dart';

void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;

  setUp(() async {
    db = await businessDb();
    repo = ConsultingBillingRepository(db);
  });

  Future<int> withheldThisYear() async {
    final books = await linContainer(db).read(booksProvider.future);
    return taxFigures(
      books,
      from: CalendarDate(2026, 1, 1).startInstant,
      to: linToday.addDays(1).startInstant,
      currency: 'KES',
    ).withheldMinor;
  }

  Future<void> paidWithWht(int invoice) => repo.recordPayment(
    invoice,
    on: CalendarDate(2026, 11, 20),
    at: linNow,
    paidMinor: 9450000,
    withheldMinor: 500000,
    bankChargeMinor: 50000,
  );

  test('5,000 withheld on a consulting invoice and 2,000 on an older one: '
      'withheld 7,000, listed as two', () async {
    await paidWithWht(await issueKesInvoice(db));
    await DriftTaxRepository(db).withhold(
      person: 'Sample Traders',
      amountMinor: 200000,
      at: DateTime.utc(2026, 11, 22, 8),
    );
    expect(await withheldThisYear(), 700000);
    final list = await DriftTaxRepository(db).withheld();
    expect([for (final w in list) w.amountMinor], [500000, 200000]);
  });

  test('a reversed consulting payment takes its 5,000 back off', () async {
    final invoice = await issueKesInvoice(db);
    await paidWithWht(invoice);
    await repo.reversePayment(
      [for (final p in await repo.paymentsOf(invoice)) p.id],
      on: CalendarDate(2026, 11, 21),
      reason: 'Bounced',
      at: linNow,
    );
    expect(await withheldThisYear(), 0);
    expect(await DriftTaxRepository(db).withheld(), isEmpty);
  });

  test('withheld on 20 November counts in November only', () async {
    await paidWithWht(await issueKesInvoice(db));
    final books = await linContainer(db).read(booksProvider.future);
    int between(CalendarDate from, CalendarDate to) => taxFigures(
      books,
      from: from.startInstant,
      to: to.startInstant,
      currency: 'KES',
    ).withheldMinor;
    expect(between(CalendarDate(2026, 10, 1), CalendarDate(2026, 11, 1)), 0);
    expect(
      between(CalendarDate(2026, 11, 1), CalendarDate(2026, 12, 1)),
      500000,
    );
  });

  test('the consulting withholding total follows a new payment', () async {
    final c = linContainer(db);
    final invoice = await issueKesInvoice(db);
    expect((await c.read(consultingWhtProvider.future)).kesMinor, 0);
    final sub = c.listen(consultingWhtProvider, (_, _) {});
    addTearDown(sub.close);
    await paidWithWht(invoice);
    await pumpEventQueue();
    expect((await c.read(consultingWhtProvider.future)).kesMinor, 500000);
  });
}
