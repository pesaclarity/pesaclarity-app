import 'package:flutter/widgets.dart';

/// Spacing and corners used on every screen, so screens line up.
abstract final class Layout {
  /// Space at the left and right of a screen and a sheet.
  static const gutter = 20.0;

  /// Space between two cards, and between two tiles side by side.
  static const cardGap = 12.0;

  /// Space inside a card around its content.
  static const cardPadding = 16.0;

  /// Cards start at a size that reads well and grow with their content,
  /// never shrinking below it (8 dp grid).
  static const heroMinHeight = 128.0;
  static const heroPadding = 20.0;

  /// The lead figure's number (Ledger: one big figure per screen).
  static const ledgerHeroSize = 64.0;
  static const tileMinHeight = 96.0;
  static const rowMinHeight = 64.0;

  /// The lead card keeps this much clear at its end for the eye, which sits
  /// in the corner rather than taking a row.
  static const heroEyeSpace = 56.0;
  static const heroEyeInset = 4.0;

  /// Space above and below a section's header, on every screen.
  static const sectionTop = 24.0;
  static const sectionBottom = 8.0;

  /// The smallest tap area, even when the part drawn is smaller.
  static const minTouch = 48.0;

  /// The soft shadow under floating parts in light.
  static const shadowBlur = 24.0;
  static const shadowDrop = 8.0;
  static const floatingElevation = 3.0;

  /// Space below a tab's title row.
  static const titleGap = 16.0;

  /// Above a tab's top bar (Ledger: the bar sits just under the status
  /// bar).
  static const tabTop = 4.0;

  /// The Ledger top bar's height: the logo and space, the eye, Ask and
  /// Settings. It stays at the top of a tab as the list scrolls under it,
  /// so a tab's list starts with this much room for it.
  static const topBar = 48.0;

  /// Space at the end of a tab's list, clear of the round button.
  static const tabBottom = 96.0;

  /// Space at the end of a pushed screen's list.
  static const screenBottom = 24.0;

  /// How much of the foot of the screen is covered by things floating over
  /// it. Inside the tabbed shell on iPhone the content runs on under the
  /// tab bar, so that is the bar, the round button, the goal bar while it
  /// shows and the home indicator, measured as laid out: the shell's
  /// Scaffold gives their height as the bottom padding. Elsewhere it is the
  /// safe area, or nothing.
  static double coveredBottom(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom;

  /// Space at the end of a scrolling list: [screenBottom] above
  /// [coveredBottom]. A list with its own padding does not get that
  /// padding by itself, so every screen's list ends with this (or
  /// [tabEnd]) rather than a fixed number, or on iPhone its last item
  /// stays under the bars.
  static double listEnd(BuildContext context) =>
      screenBottom + coveredBottom(context);

  /// A pushed screen's list padding: [gutter] at the sides, [top] above
  /// and [listEnd] below.
  static EdgeInsets screenList(BuildContext context, {double top = 8}) =>
      EdgeInsets.fromLTRB(gutter, top, gutter, listEnd(context));

  /// A tab's own list padding: [gutter] at the sides, [tabTop] above and
  /// [tabEnd] below.
  static EdgeInsets tabList(BuildContext context) =>
      EdgeInsets.fromLTRB(gutter, tabTop, gutter, tabEnd(context));

  /// [listEnd] for a tab's own list: never less than [tabBottom].
  static double tabEnd(BuildContext context) =>
      listEnd(context) > tabBottom ? listEnd(context) : tabBottom;

  /// Corner of a box inside a screen: a note, a selectable tile, a badge
  /// panel. Cards use `BrandTokens.cardRadius`.
  static const panelRadius = 16.0;

  /// Corner of a small tag beside a name.
  static const tagRadius = 8.0;
}
