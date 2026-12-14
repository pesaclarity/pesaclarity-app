// A consulting invoice's rates and the rate picker (mockup 18 A and B)
// with synthetic data, for the accessibility check. Not marketing
// screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';

import '../features/consulting/invoice_rates_test.dart' show draftedSample;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('consulting-rates', (tester) async {
    final db = openTestDatabase();
    final now = DateTime.utc(2026, 12, 14, 7);
    final (_, id) = await draftedSample(tester, db, now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(InvoiceRatesScreen(invoiceId: id)),
      ),
    );
    await snap(tester);
    // At large text the rates card sits below the first screen.
    final change = find.byKey(const Key('rates-change-fees'));
    await tester.scrollUntilVisible(
      change,
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.tap(change);
    await snap(tester, variant: 'consulting-rate-picker');
  });
}
