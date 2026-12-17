import 'package:material_ui/material_ui.dart';

import '../../core/money/balance_visibility.dart';
import '../../theme/app_typography.dart';
import '../../theme/brand_tokens.dart';
import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'amounts_hidden.dart';

/// The figure that leads a screen (Ledger): its label muted,
/// the one number large in the text colour and a muted line under it, on
/// the screen itself with no card or fill. Every screen's lead figure is
/// this one, so they all look and behave the same. Below zero, the figure
/// is red (the colour scheme's `error`).
///
/// Amounts in [figure] and [caption] are masked while balances are hidden,
/// and the card then offers the eye button that shows or hides them.
class HeroFigureCard extends StatelessWidget {
  const HeroFigureCard({
    required this.label,
    this.figure,
    this.secondFigure,
    this.caption,
    this.footer,
    this.onTap,
    this.showEye,
    this.belowZero = false,
    super.key,
  });

  final String label;

  /// The one number; null while there is nothing to count yet, and then
  /// [caption] says what will show and when, in its place.
  final String? figure;

  /// The figure in a second currency, such as `≈ USD 12.40`, on its
  /// own line under [figure].
  final String? secondFigure;

  /// A line under the figure; line breaks in the text show as " · ".
  final String? caption;

  /// Below the caption, such as a [HeroProgress] bar. Mask its amounts
  /// yourself.
  final Widget? footer;
  final VoidCallback? onTap;

  /// Whether the eye shows; by default, when the card shows an amount.
  final bool? showEye;

  /// Whether the person is below zero: the figure turns red, with its
  /// minus sign; say why in [caption].
  final bool belowZero;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final hidden = AmountsHidden.of(context);
    final figure = this.figure;
    final hasAmount =
        (figure != null && containsAmount(figure)) ||
        (caption != null && containsAmount(caption!));
    final eye = showEye ?? hasAmount;
    final scheme = theme.colorScheme;
    final muted = PesaColors.of(context).textMuted;
    final figureColor = belowZero ? scheme.error : scheme.onSurface;
    final shown = figure == null ? null : maskAmountsIf(hidden, figure);
    // The currency small and muted before the number (Ledger): one text,
    // so it reads and finds as `KES 1,850`.
    final parts = shown == null
        ? null
        : RegExp(r'^(-?)([A-Z]{3}) (.+)$').firstMatch(shown);
    final big = AppTypography.amount(
      size: Layout.ledgerHeroSize,
      color: figureColor,
    ).copyWith(letterSpacing: -1.5, height: 1.05);

    final body = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        0,
        Layout.heroPadding,
        eye ? Layout.heroEyeSpace : 0,
        8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelMedium!.copyWith(
              color: muted,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
          if (shown != null) ...[
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text.rich(
                parts == null
                    ? TextSpan(text: shown)
                    : TextSpan(
                        children: [
                          // The minus leads, as the figure reads aloud.
                          if (parts[1]!.isNotEmpty) TextSpan(text: parts[1]),
                          TextSpan(
                            text: '${parts[2]} ',
                            style: AppTypography.amount(
                              size: 18,
                              color: muted,
                            ).copyWith(letterSpacing: 0),
                          ),
                          TextSpan(text: parts[3]),
                        ],
                      ),
                key: const Key('hero-figure'),
                style: big,
                maxLines: 1,
              ),
            ),
            if (secondFigure != null)
              Text(
                maskAmountsIf(hidden, secondFigure!),
                key: const Key('hero-second-figure'),
                style: textTheme.bodyLarge!.copyWith(color: muted),
              ),
          ],
          if (caption != null) ...[
            SizedBox(height: figure == null ? 6 : 8),
            Text(
              maskAmountsIf(hidden, caption!.replaceAll('\n', ' · ')),
              style: textTheme.bodyMedium!.copyWith(color: muted),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 12), footer!],
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: double.infinity),
            child: onTap == null ? body : InkWell(onTap: onTap, child: body),
          ),
          if (eye)
            PositionedDirectional(
              top: Layout.heroEyeInset,
              end: 0,
              child: AmountsEye(color: muted),
            ),
        ],
      ),
    );
  }
}

/// A bar under a lead figure, such as how much of the month's plan is
/// used, with an optional [label] under it.
class HeroProgress extends StatelessWidget {
  const HeroProgress({required this.value, this.label, super.key});

  /// From 0 to 1.
  final double value;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(BrandTokens.pillRadius),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 6,
            color: theme.colorScheme.onSurface,
            backgroundColor: colors.border,
          ),
        ),
        if (label != null) ...[
          const SizedBox(height: 8),
          Text(
            label!,
            style: theme.textTheme.bodyMedium!.copyWith(
              color: colors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}
