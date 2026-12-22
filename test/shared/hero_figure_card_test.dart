import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/shared/widgets/hero_figure_card.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

void main() {
  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    group('$name theme', () {
      Future<void> pump(WidgetTester tester, {bool belowZero = false}) =>
          tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: HeroFigureCard(
                    label: 'All accounts',
                    figure: belowZero ? '-KES 1,150' : 'KES 2,400',
                    belowZero: belowZero,
                  ),
                ),
              ),
            ),
          );

      Color? figureColour(WidgetTester tester, String text) =>
          tester.widget<Text>(find.text(text)).style?.color;

      testWidgets('sits on the screen, no card, figure in the text colour', (
        tester,
      ) async {
        await pump(tester);
        expect(
          find.descendant(
            of: find.byType(HeroFigureCard),
            matching: find.byType(Card),
          ),
          findsNothing,
        );
        expect(figureColour(tester, 'KES 2,400'), theme.colorScheme.onSurface);
      });

      testWidgets('below zero, the figure is red with its minus sign', (
        tester,
      ) async {
        await pump(tester, belowZero: true);
        expect(figureColour(tester, '-KES 1,150'), theme.colorScheme.error);
      });
    });
  }
}
