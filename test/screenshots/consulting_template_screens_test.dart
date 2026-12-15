// The invoice template (mockup 15) with synthetic data, for the
// accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_template_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  screenshot('consulting-template', (tester) async {
    final db = openTestDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(const InvoiceTemplateScreen()),
      ),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
