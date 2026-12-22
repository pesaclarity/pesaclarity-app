// A consulting space's More tab in the Ledger look, for the accessibility
// check and to be looked at. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/consulting/presentation/consulting_more_screen.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('consulting-more-tab', (tester) async {
    final db = openTestDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeSpaceProvider.overrideWithValue(
            const Space(
              id: 'consult',
              name: 'Amina Consulting',
              kind: SpaceKind.business,
            ),
          ),
        ],
        child: shotApp(
          tabShell(
            const ConsultingMoreScreen(asTab: true),
            tabs: serviceTabs,
            index: 4,
          ),
        ),
      ),
    );
    await settleFrames(tester);
    expect(find.byKey(const Key('more-books')), findsOneWidget);
    await snap(tester);
  });
}
