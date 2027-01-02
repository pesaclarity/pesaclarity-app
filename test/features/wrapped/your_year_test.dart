import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/money_type.dart';
import 'package:pesaclarity/src/domain/wrapped/year_compare.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';
import 'package:pesaclarity/src/features/export/application/export_service.dart';
import 'package:pesaclarity/src/features/wrapped/application/wrap_sounds.dart';
import 'package:pesaclarity/src/features/wrapped/application/wrapped_providers.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrap_compare_screen.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrap_share_sheet.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/your_year_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import '../../helpers/wrap_ledger.dart';
import '../../helpers/year_review_sample.dart';
import '../app_status/app_status_fakes.dart';

List<Override> _wrapOverrides(
  CalendarDate today, {
  List<int>? years,
  List<WrapSpace> spaces = const [wrapPersonal],
  List<String> unread = const [],
}) => [
  wrapStillProvider.overrideWithValue(true),
  wrapTodayProvider.overrideWithValue(today),
  yearReviewProvider.overrideWith(
    (ref, key) async => key.spaceId == personalSpaceId
        ? sampleYearReview(year: key.year, today: today)
        : sampleBusinessReview(year: key.year, today: today),
  ),
  yearsWithDataProvider.overrideWith(
    (ref) async => (
      years: [
        for (final y in years ?? [today.year]) (year: y, spaces: spaces),
      ],
      unread: unread,
    ),
  ),
];

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
}

void main() {
  testAppWidgets('opens by itself once on the first open in December', (
    tester,
  ) async {
    final db = openTestDatabase();
    final today = CalendarDate(2026, 12, 5);
    await pumpApp(
      tester,
      db: db,
      yourYearOpens: true,
      overrides: _wrapOverrides(today),
    );
    expect(find.textContaining('Hey Amani'), findsNothing);
    await finishOnboarding(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Hey Amani'), findsOneWidget);

    // Closed, it does not open again, but Home's card replays it.
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hey Amani'), findsNothing);
    await pumpApp(
      tester,
      db: db,
      yourYearOpens: true,
      overrides: _wrapOverrides(today),
    );
    expect(find.textContaining('Hey Amani'), findsNothing);
    await tapText(tester, 'Your 2026');
    expect(find.textContaining('Hey Amani'), findsOneWidget);
  });

  testAppWidgets('does not open or show on Home in November', (tester) async {
    await pumpApp(
      tester,
      db: openTestDatabase(),
      yourYearOpens: true,
      overrides: _wrapOverrides(CalendarDate(2026, 11, 20)),
    );
    await finishOnboarding(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Hey Amani'), findsNothing);
    expect(find.text('Your 2026'), findsNothing);
  });

  testAppWidgets('replays any past year from Annual reviews', (tester) async {
    await pumpApp(
      tester,
      db: openTestDatabase(),
      overrides: _wrapOverrides(CalendarDate(2026, 6, 10), years: [2026, 2025]),
    );
    await finishOnboarding(tester);
    await tapText(tester, 'Insights');
    await tapText(tester, 'Annual reviews');
    expect(find.text('Your 2026 so far'), findsOneWidget);
    await tapText(tester, 'Your 2025');
    expect(find.text('Your 2025.'), findsOneWidget);
  });

  testAppWidgets('each space has its own year, and an unread one is named', (
    tester,
  ) async {
    await pumpApp(
      tester,
      db: openTestDatabase(),
      overrides: _wrapOverrides(
        CalendarDate(2026, 6, 10),
        years: [2025],
        spaces: const [wrapPersonal, wrapStudio],
        unread: const ['Second Shop'],
      ),
    );
    await finishOnboarding(tester);
    await tapText(tester, 'Insights');
    await tapText(tester, 'Annual reviews');
    // Both spaces, each named, and the space that could not be read.
    expect(find.text('Your 2025'), findsNWidgets(2));
    expect(find.text('Personal · Replay your story'), findsOneWidget);
    expect(find.text('Sample Studio · Replay your story'), findsOneWidget);
    expect(find.text("Couldn't read Second Shop"), findsOneWidget);
    await tapText(tester, 'Sample Studio · Replay your story');
    expect(find.textContaining('Sample Studio.'), findsOneWidget);
  });

  testWidgets('a failed read is never shown as an empty year', (tester) async {
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          wrapStillProvider.overrideWithValue(true),
          yearReviewProvider.overrideWith((ref, key) async {
            reads++;
            if (reads == 1) throw StateError('database busy');
            return sampleYearReview(year: key.year);
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const YourYearScreen(year: 2026, spaceId: personalSpaceId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't read your 2026"), findsOneWidget);
    expect(find.textContaining('Nothing to look back on'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hey Amani'), findsOneWidget);
  });

  testWidgets('quiz, flip and the share card', (tester) async {
    final review = sampleYearReview(businesses: [sampleBusinessLine]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fileSharerProvider.overrideWithValue(_NoSharer()),
          wrapStillProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: WrapStory(review: review)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(review.cards, contains(WrapCard.businesses));
    await _next(tester);

    // The quiz waits for an answer.
    expect(find.text('Which month did you spend the most?'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
    await tester.tap(find.text('January'));
    await tester.pumpAndSettle();
    expect(find.textContaining('it was April'), findsOneWidget);
    await _next(tester);
    await _next(tester);
    await _next(tester);

    // The spending personality waits for the flip.
    expect(find.text('Tap to reveal'), findsOneWidget);
    await tester.tap(find.text('Tap to reveal'));
    await tester.pumpAndSettle();
    expect(find.text(review.now.moneyType.type.label), findsOneWidget);

    while (find.text('Share my 2026').evaluate().isEmpty) {
      await _next(tester);
    }
    // The story's card is hidden.
    expect(find.text('a family member'), findsOneWidget);
    expect(find.text('Mum'), findsNothing);
    await tester.tap(find.text('Share my 2026'));
    await tester.pumpAndSettle();

    // The sheet: hidden by default, plain words and dots.
    expect(find.text('Hide amounts and names'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    final sheet = find.byType(WrapShareSheet);
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.text(text));
    expect(inSheet('a supermarket'), findsNothing);
    expect(inSheet('the landlord'), findsOneWidget);
    expect(inSheet('Mum'), findsNothing);
    expect(inSheet('KES •••••'), findsWidgets);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(inSheet('Mum'), findsOneWidget);
    expect(inSheet('Rent paybill'), findsOneWidget);
    expect(inSheet('KES •••••'), findsNothing);
  });

  testWidgets('each share size draws and shares its own shape', (tester) async {
    final shared = <Uint8List>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shareYearCardProvider.overrideWithValue(
            (png, year) async => shared.add(png),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: WrapShareSheet(review: sampleYearReview())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final picture = find.byKey(const Key('share-picture'));
    for (final size in ShareSize.values) {
      await tester.tap(find.bySemanticsLabel(RegExp('^${size.label},')));
      await tester.pumpAndSettle();
      final drawn = tester.getSize(picture);
      expect(drawn.width / drawn.height, closeTo(size.aspectRatio, 0.01));
      await tester.ensureVisible(find.text('Share'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Share'));
        await tester.pump();
        for (var i = 0; i < 50 && shared.length <= size.index; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(shared, hasLength(size.index + 1));
      final png = ByteData.sublistView(shared.last);
      // A PNG's width and height sit at bytes 16 and 20 of its header.
      expect(png.getUint32(16), size.width);
      expect((png.getUint32(20) - size.height).abs(), lessThanOrEqualTo(1));
    }
  });

  testWidgets('sound is off until the speaker turns it on, and stays so', (
    tester,
  ) async {
    final settings = MemorySettings();
    final played = <WrapSound>[];
    Widget story({bool still = true}) => ProviderScope(
      overrides: [
        mainSettingsRepositoryProvider.overrideWithValue(settings),
        wrapStillProvider.overrideWithValue(still),
        wrapSoundPlayerProvider.overrideWithValue(_Player(played)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: WrapStory(
            review: sampleYearReview(),
            start: WrapCard.moneyType,
          ),
        ),
      ),
    );
    await tester.pumpWidget(story());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Turn sound on'), findsOneWidget);
    expect(settings.values, isEmpty);

    // Off, a reveal is silent.
    await tester.tap(find.text('Tap to reveal'));
    await tester.pumpAndSettle();
    expect(played, isEmpty);

    await tester.tap(find.byTooltip('Turn sound on'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Turn sound off'), findsOneWidget);
    expect(settings.values[WrapSoundOnController.settingsKey], {'on': true});

    // Remembered the next time, and heard when the story moves.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(story(still: false));
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('Turn sound off'), findsOneWidget);
    await tester.tap(find.text('Tap to reveal'));
    await tester.pump();
    expect(played, [WrapSound.reveal]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('compare reads a friend\'s year and turns away other codes', (
    tester,
  ) async {
    final scans = <String>[
      'pcshare-join:nope',
      // The first version's code, which holds no period.
      'pcyear1:planner.30.5.20.45.10.60',
      // Owner decision 2027-01-02: the new code carries its dates (was a
      // pcyear2 card of 339 days).
      const YearCompareCard(
        type: MoneyType.planner,
        year: 2026,
        firstDay: 1,
        lastDay: 339,
        months: 0xfff,
        enough: true,
        savingsPercent: 30,
        familyPercent: 5,
        billPercent: 20,
        weekendPercent: 45,
        cashPercent: 10,
        quietDays: 60,
      ).encode(),
      // An older pcyear2 code: read, but only the type is compared.
      'pcyear2:planner.2026.339.30.5.20.45.10.60',
      // A friend with too few records: nothing is compared.
      'pcyear3:planner.2026.1.59.3.30.5.20.45.10.6',
    ];
    final review = sampleYearReview();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          wrapCompareScanProvider.overrideWithValue(
            (context) async => scans.removeAt(0),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: WrapCompareScreen(review: review),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan their code'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('compare-problem')), findsOneWidget);
    expect(find.byKey(const Key('compare-title')), findsNothing);
    await tester.tap(find.text('Scan their code'));
    await tester.pumpAndSettle();
    expect(find.textContaining('from an older Pesa Clarity'), findsOneWidget);
    await tester.tap(find.text('Scan their code'));
    await tester.pumpAndSettle();
    expect(
      find.text('${review.now.moneyType.type.label} meets The Planner'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('compare-problem')), findsNothing);
    expect(find.textContaining('% of income'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Scan another'), 200);
    await tester.tap(find.text('Scan another'));
    await tester.pumpAndSettle();
    expect(
      find.text('${review.now.moneyType.type.label} meets The Planner'),
      findsOneWidget,
    );
    expect(
      find.text(
        "Your friend's code has no dates, so the figures can't be matched. "
        'Only spending personalities are compared.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('% of income'), findsNothing);
    await tester.scrollUntilVisible(find.text('Scan another'), 200);
    await tester.tap(find.text('Scan another'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('compare-title')), findsNothing);
    expect(find.byKey(const Key('compare-refused')), findsOneWidget);
    expect(
      find.textContaining("Your friend's records are too few to compare."),
      findsOneWidget,
    );
  });

  testWidgets('every card reads aloud in full, personal and business', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final review in [
      sampleYearReview(businesses: [sampleBusinessLine]),
      sampleBusinessReview(),
    ]) {
      for (final card in review.cards) {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [wrapStillProvider.overrideWithValue(true)],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: WrapStory(review: review, start: card, revealed: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final label = tester
            .getSemantics(find.byType(SingleChildScrollView).first)
            .getSemanticsData()
            .label;
        expect(label.trim(), isNotEmpty, reason: card.name);
        // Plain words only: the old leaks/kept wording is gone.
        for (final old in ['kept', 'leak', 'Legendary', 'brought in']) {
          expect(label, isNot(contains(old)), reason: '${card.name}: $label');
        }
      }
    }
    handle.dispose();
  });

  testWidgets('a business year: profit, invoices and no friend compare', (
    tester,
  ) async {
    final review = sampleBusinessReview();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [wrapStillProvider.overrideWithValue(true)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: WrapShareSheet(review: review)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Annual comparison'), findsNothing);
    final sheet = find.byType(WrapShareSheet);
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.text(text));
    // Hidden by default: dots for revenue and profit, no client names.
    expect(inSheet('KES •••••'), findsWidgets);
    expect(inSheet('Sample Client'), findsNothing);
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('My business · 2026 so far'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('Studio')),
      findsNothing,
    );
  });
}

class _Player implements WrapSoundPlayer {
  _Player(this.played);

  final List<WrapSound> played;

  @override
  Future<void> play(WrapSound sound) async => played.add(sound);
}

class _NoSharer implements FileSharer {
  @override
  Future<void> share(file, {required String mimeType, String? subject}) async {}
}
