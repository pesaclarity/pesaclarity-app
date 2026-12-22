import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/shared/widgets/states.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

void main() {
  testWidgets('an empty list says what is missing and offers one action', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: EmptyAction(
            title: 'No goals yet',
            line: 'Keep money aside for one thing.',
            action: 'New goal',
            actionKey: const Key('empty-action'),
            onAction: () => tapped++,
          ),
        ),
      ),
    );
    expect(find.text('No goals yet'), findsOneWidget);
    expect(find.text('Keep money aside for one thing.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('empty-action')));
    expect(tapped, 1);
  });

  testWidgets('without an action it is the words alone', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: EmptyAction(title: 'Nothing to sort')),
      ),
    );
    expect(find.text('Nothing to sort'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });
}
