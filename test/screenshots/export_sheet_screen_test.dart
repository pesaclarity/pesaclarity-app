// The Export sheet, as Settings opens it for the whole workbook.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/features/export/application/export_service.dart';
import 'package:pesaclarity/src/features/export/presentation/export_sheet.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('export', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: shotApp(
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () =>
                      showExportSheet(context, const FullWorkbookExport()),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settleFrames(tester);
    await snap(tester);
  });
}
