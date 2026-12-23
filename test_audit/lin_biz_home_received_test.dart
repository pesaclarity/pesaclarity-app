// L2 lineage: Consulting Home "This month · Received" reads only
// `client_receipts` (ConsultingBillingRepository.receivedBetween), which
// only payOutsideInvoice writes, and nothing in the app calls that. Every
// ordinary invoice payment is an `invoice_payments` row, so Home says
// "Nothing received yet this month" while the invoice shows paid and the
// Books show the cash. Each test asserts the CORRECT figure.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/application/home_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_providers.dart';

import '../test/helpers/lin_biz_helpers.dart';

void main() {
  test('an invoice paid this month shows in Home Received', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
    );
    final c = linContainer(db);
    // The invoice itself reads paid in full.
    final row = (await c.read(invoiceRowsProvider(null).future))
        .singleWhere((r) => r.id == invoice);
    expect(row.outstandingMinor, 0);
    final home = await c.read(consultingHomeProvider.future);
    expect(
      home.received['KES'],
      10000000,
      reason: 'KES 100,000 arrived on 20 Nov against an invoice',
    );
  });

  test('cash, withholding and charge: Received is the cash only', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 9450000,
      withheldMinor: 500000,
      bankChargeMinor: 50000,
    );
    final home = await linContainer(db).read(consultingHomeProvider.future);
    // Cash received is what landed: not the withholding (a tax credit),
    // not the charge (a cost), and certainly not nothing.
    expect(home.received['KES'], 9450000);
  });

  test('a reversed payment leaves Received at zero, not negative', () async {
    final db = await businessDb();
    final repo = ConsultingBillingRepository(db);
    final invoice = await issueKesInvoice(db);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
    );
    final paid = await repo.paymentsOf(invoice);
    await repo.reversePayment(
      [for (final p in paid) p.id],
      on: CalendarDate(2026, 11, 21),
      reason: 'Bounced',
      at: linNow,
    );
    final home = await linContainer(db).read(consultingHomeProvider.future);
    // Control: passes today only because Home ignores invoice payments
    // altogether; kept so a fix that sums invoice_payments must net the
    // reversal row (it copies appliedMinor with a positive sign).
    expect(home.received['KES'] ?? 0, 0);
  });
}
