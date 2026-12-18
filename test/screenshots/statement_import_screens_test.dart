// Import statement: before a file is chosen, and what an import found.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/statements/application/statement_import_controller.dart';
import 'package:pesaclarity/src/features/statements/application/statement_importer.dart';
import 'package:pesaclarity/src/features/statements/presentation/statement_import_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

class _Imported extends StatementImportController {
  @override
  StatementImportState build() => StatementImportState(
    StatementImportStage.imported,
    summary: StatementImportSummary(
      institutionName: 'M-PESA',
      firstDay: CalendarDate(2026, 1, 1),
      lastDay: CalendarDate(2026, 6, 30),
      transactionCount: 412,
      addedCount: 37,
      duplicateCount: 375,
      unreadCount: 0,
      closingBalanceMinor: 503500,
      gapMinor: 0,
      importedAt: DateTime(2026, 7, 2),
    ),
  );
}

void main() {
  screenshot('statement-import', (tester) async {
    await tester.pumpWidget(
      ProviderScope(child: shotApp(const StatementImportScreen())),
    );
    await settleFrames(tester);
    await snap(tester);
  });

  screenshot('statement-imported', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          statementImportControllerProvider.overrideWith(_Imported.new),
        ],
        child: shotApp(const StatementImportScreen()),
      ),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
