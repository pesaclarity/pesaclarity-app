import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/domain/insights/spending_patterns.dart';
import 'package:pesaclarity/src/features/home/application/upcoming_bills_provider.dart';
import 'package:pesaclarity/src/features/home/presentation/pattern_cards.dart';
import 'package:pesaclarity/src/features/insights/application/patterns_providers.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/app_fonts.dart';

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 18, 9)),
        upcomingBillsProvider.overrideWith((ref) async => const []),
        leadGoalProvider.overrideWith((ref) async => null),
        dearestWeekdayProvider.overrideWith(
          (ref) async => const DearestWeekday(
            dearest: DateTime.friday,
            cheapest: DateTime.wednesday,
            times: 2,
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: ForYouShelf()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Lines laid out for the Text showing [text].
int _lines(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  final height = paragraph.size.height;
  final one = paragraph.getFullHeightForCaret(const TextPosition(offset: 0));
  return (height / one).round();
}

void main() {
  // The app's own fonts, so widths are as on a phone.
  setUpAll(loadAppFonts);

  testWidgets('a For you line fits on one line', (tester) async {
    await _pump(tester);
    expect(find.text('Fridays'), findsOneWidget);
    expect(_lines(tester, 'Cost 2× a Wednesday'), 1);
  });

  testWidgets('at large text the line wraps rather than cut', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    expect(find.text('Cost 2× a Wednesday'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
