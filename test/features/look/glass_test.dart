import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/domain/look/look_settings.dart';
import 'package:pesaclarity/src/features/ask/presentation/ask_entry.dart';
import 'package:pesaclarity/src/features/look/application/look_providers.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';
import 'package:pesaclarity/src/shared/widgets/app_sheet.dart';
import 'package:pesaclarity/src/shared/widgets/glass.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// Ledger design, Glass look: the tab bar, sheets and the Ask bar blur
/// what is behind them; pages stay solid. Classic stays the default.
/// Tests run as Android, where the tab bar is solid in Classic.
void main() {
  bool blurred(WidgetTester tester, Finder of) => tester
      .widgetList<BackdropFilter>(
        find.ancestor(of: of, matching: find.byType(BackdropFilter)),
      )
      .any((b) => b.filter is ImageFilter);

  test('Classic by default, and older settings read as Classic', () {
    expect(const LookSettings().surface, SurfaceLook.classic);
    expect(LookSettings.fromJson(const {}).surface, SurfaceLook.classic);
    expect(
      LookSettings.fromJson(
        const LookSettings(surface: SurfaceLook.glass).toJson(),
      ).surface,
      SurfaceLook.glass,
    );
  });

  Widget app(bool glass, Widget home, {bool highContrast = false}) =>
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: highContrast),
          child: GlassScope(on: glass, child: child!),
        ),
        home: home,
      );

  testAppWidgets('more contrast turns Glass off', (tester) async {
    late bool on;
    await tester.pumpWidget(
      app(
        true,
        Builder(
          builder: (context) {
            on = GlassScope.of(context);
            return const SizedBox();
          },
        ),
        highContrast: true,
      ),
    );
    expect(on, isFalse);
  });

  for (final glass in [false, true]) {
    final look = glass ? 'Glass' : 'Classic';

    testAppWidgets('a sheet in $look', (tester) async {
      await tester.pumpWidget(
        app(
          glass,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                showAppSheet<void>(
                  context: context,
                  builder: (_) => const SheetBody(
                    title: 'Sheet',
                    children: [Text('inside')],
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(blurred(tester, find.text('inside')), glass);
    });

    testAppWidgets('the Ask bar in $look', (tester) async {
      await tester.pumpWidget(
        app(
          glass,
          const Scaffold(
            body: Center(
              child: AskBar(label: 'Ask about your money', route: '/ask'),
            ),
          ),
        ),
      );
      expect(blurred(tester, find.byKey(const Key('ask-bar'))), glass);
    });
  }

  testAppWidgets('Android: Glass makes the tab bar glass over the content', (
    tester,
  ) async {
    await pumpApp(
      tester,
      db: openTestDatabase(),
      overrides: [
        currentLookProvider.overrideWithValue(
          const LookSettings(surface: SurfaceLook.glass),
        ),
      ],
    );
    await finishOnboarding(tester);
    final bar = tester.widget<PillNavigationBar>(
      find.byType(PillNavigationBar),
    );
    expect(bar.glass, isTrue);
    expect(blurred(tester, find.byType(PillNavigationBar).first), isFalse);
    expect(
      find.descendant(
        of: find.byType(PillNavigationBar),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
    final shell = tester.widget<Scaffold>(
      find
          .ancestor(
            of: find.byType(PillNavigationBar),
            matching: find.byType(Scaffold),
          )
          .first,
    );
    expect(shell.extendBody, isTrue);
  });

  testAppWidgets('Android: Classic keeps the tab bar solid', (tester) async {
    await pumpApp(tester, db: openTestDatabase());
    await finishOnboarding(tester);
    expect(
      tester.widget<PillNavigationBar>(find.byType(PillNavigationBar)).glass,
      isFalse,
    );
  });
}
