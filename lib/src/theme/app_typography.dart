import 'package:material_ui/material_ui.dart';

import 'brand_tokens.dart';

/// Text styles: Space Grotesk with tabular figures for numbers and titles,
/// Inter for body text and labels. Both ship as bundled variable fonts.
/// The same on Android and iPhone. Ledger sizes: body and row names 15,
/// links and chips 14, secondary text 13, nothing under 11; no letter
/// spacing except on the large figures, titles and capitals.
abstract final class AppTypography {
  /// On an [iPhone], a tab's large title is 34 bold, as iOS draws it.
  static TextTheme textTheme(Color text, Color muted, {bool iPhone = false}) =>
      TextTheme(
        displayLarge: _display(57, FontWeight.w600, text, height: 1.1),
        displayMedium: _display(45, FontWeight.w600, text, height: 1.1),
        displaySmall: _display(36, FontWeight.w600, text, height: 1.15),
        // A tab's large title, the same on both platforms (Ledger).
        headlineLarge: _display(
          32,
          FontWeight.w700,
          text,
          height: 1.1,
        ).copyWith(letterSpacing: -0.64),
        headlineMedium: _display(28, FontWeight.w600, text),
        headlineSmall: _display(24, FontWeight.w600, text),
        titleLarge: _display(22, FontWeight.w600, text),
        titleMedium: _body(17, FontWeight.w600, text),
        titleSmall: _body(15, FontWeight.w600, text),
        bodyLarge: _body(15, FontWeight.w400, text),
        bodyMedium: _body(15, FontWeight.w400, text),
        bodySmall: _body(13, FontWeight.w400, muted),
        labelLarge: _body(14, FontWeight.w600, text),
        labelMedium: _body(13, FontWeight.w500, text),
        labelSmall: _body(11, FontWeight.w500, muted),
      );

  /// The one number a red lead card shows.
  static const leadFigureSize = 40.0;

  /// The main number on a white card that leads a screen.
  static const headlineFigureSize = 32.0;

  /// A number in a small tile, such as "Stock value".
  static const tileFigureSize = 24.0;

  /// An amount at the end of a row in a list (Ledger: the row's size).
  static const rowAmountSize = 15.0;

  /// A section's title under a tab's lead figure, such as "Budgets"
  /// (Ledger: Space Grotesk 18).
  static TextStyle sectionTitle(Color color) =>
      _display(18, FontWeight.w600, color).copyWith(letterSpacing: -0.18);

  /// A caption in capitals over a lead figure, such as "SAFE TO SPEND
  /// TODAY" (Ledger: 12, spaced).
  static TextStyle capitals(Color color) =>
      _body(12, FontWeight.w600, color).copyWith(letterSpacing: 0.72);

  /// [amount] at [leadFigureSize].
  static TextStyle leadFigure(Color color) =>
      amount(size: leadFigureSize, color: color);

  /// [amount] at [headlineFigureSize].
  static TextStyle headlineFigure(Color color) =>
      amount(size: headlineFigureSize, color: color);

  /// [amount] at [tileFigureSize].
  static TextStyle tileFigure(Color color) =>
      amount(size: tileFigureSize, color: color);

  /// [amount] at [rowAmountSize].
  static TextStyle rowAmount(Color color) =>
      amount(size: rowAmountSize, color: color);

  /// Style for a standalone amount. Prefer the named sizes above.
  static TextStyle amount({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
  }) => _display(size, weight, color, height: 1.1);

  static TextStyle _display(
    double size,
    FontWeight weight,
    Color color, {
    double height = 1.2,
  }) => TextStyle(
    fontFamily: BrandTokens.displayFont,
    fontSize: size,
    fontWeight: weight,
    // Variable fonts need the weight axis set explicitly.
    fontVariations: [FontVariation.weight(weight.value.toDouble())],
    fontFeatures: const [FontFeature.tabularFigures()],
    height: height,
    letterSpacing: 0,
    color: color,
  );

  static TextStyle _body(double size, FontWeight weight, Color color) =>
      TextStyle(
        fontFamily: BrandTokens.bodyFont,
        fontSize: size,
        fontWeight: weight,
        fontVariations: [FontVariation.weight(weight.value.toDouble())],
        height: 1.4,
        letterSpacing: 0,
        color: color,
      );
}
