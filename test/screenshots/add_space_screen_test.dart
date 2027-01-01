// Create space, before a name is typed.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/features/spaces/presentation/add_space_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('add-space', (tester) async {
    await tester.pumpWidget(
      ProviderScope(child: shotApp(const AddSpaceScreen())),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
