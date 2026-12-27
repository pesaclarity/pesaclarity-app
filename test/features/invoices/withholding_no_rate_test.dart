// Audit WH-2: on the older invoice path, withholding in another currency
// with no rate to KES that day was dropped (`if (rate == null) return;`).
// It is now kept as withheld, USD 50.00, in USD: no rate is invented, and
// the KES Withholding tax credit holds none of it.
//
// Synthetic: a USD 1,000.00 invoice with 5% withheld (USD 50.00), paid in
// full on 17 Dec 2026; no USD rate is known.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/currency/currency_service.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/documents/invoice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_payments.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  test('USD 50.00 withheld with no rate is kept, with no KES credit', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => eat(2026, 12, 18, 9)),
        activeSpaceProvider.overrideWithValue(
          const Space(id: 'shop', name: 'Shop', kind: SpaceKind.business),
        ),
        currencyConverterProvider.overrideWithValue(
          const CurrencyConverter(base: 'KES'),
        ),
      ],
    );
    addTearDown(c.dispose);
    final id = await c
        .read(invoicesControllerProvider)
        .create(
          feesInvoice(
            client: 'Darkzel Ltd',
            issuedOn: CalendarDate(2026, 12, 1),
            dueDays: 30,
            currency: 'USD',
            withholdingRate: 500,
            withheldMinor: 5000,
            lines: const [
              InvoiceLine(
                kind: InvoiceLineKind.fees,
                name: 'Data platform',
                amountMinor: 100000,
              ),
            ],
          ),
        );
    final sub = c.listen(
      paymentPlanProvider(paymentKey([id])).future,
      (_, _) {},
    );
    addTearDown(sub.close);
    final plan = await sub.read();
    final left = plan.invoices.single.leftMinor;
    expect(left, 95000);
    await c
        .read(invoicePaymentsControllerProvider)
        .record(
          plan,
          appliedMinor: left,
          arrivedMinor: left,
          reference: null,
          bankCharge: false,
          receivedMinor: left,
          on: CalendarDate(2026, 12, 17),
        );

    final tax = c.read(taxRepositoryProvider);
    final withheld = await tax.withheld();
    expect(withheld, hasLength(1));
    expect(withheld.single.currency, 'USD');
    expect(withheld.single.amountMinor, 5000);
    expect(withheld.single.person, 'Darkzel Ltd');
    // The books post it in USD, as withheld: none of it is KES tax credit.
    final posted = await tax.bookEntries();
    expect(posted.single.currency, 'USD');
    expect(posted.single.amountMinor, 5000);
  });
}
