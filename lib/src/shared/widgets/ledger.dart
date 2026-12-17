import 'package:material_ui/material_ui.dart';

import '../../core/money/balance_visibility.dart';
import '../../core/money/money.dart';
import '../../core/money/money_format.dart';
import '../../theme/app_typography.dart';
import '../../theme/brand_tokens.dart';
import '../../theme/pesa_colors.dart';
import 'amounts_hidden.dart';
import 'beside_or_under.dart';
import 'figures.dart';

/// The Ledger design's building blocks (approved 2026-12-17): one big
/// figure per screen, and everything else a line on the screen, divided by
/// hairlines, with no cards.

/// The side margin of every Ledger line.
const ledgerGutter = 20.0;

/// The lead figure's size.
const ledgerHeroSize = 64.0;

/// A screen's one big figure: a small-capitals label, the currency small
/// and the number large, and a muted line under it. Tapping it can open
/// more in place ([expanded] says whether it is open, for screen readers).
class LedgerHero extends StatelessWidget {
  const LedgerHero({
    required this.label,
    this.minor,
    this.text,
    this.currency = 'KES',
    this.caption,
    this.belowZero = false,
    this.onTap,
    this.expanded,
    super.key,
  });

  final String label;

  /// The amount, in minor units; or [text] for a figure that is not money.
  final int? minor;
  final String? text;
  final String? currency;
  final String? caption;
  final bool belowZero;
  final VoidCallback? onTap;
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    final minor = this.minor;
    final figure = minor != null
        ? (hidden ? hiddenAmount : wholeAmount(minor))
        : text;
    final color = belowZero
        ? theme.colorScheme.error
        : theme.colorScheme.onSurface;
    final figureStyle = AppTypography.amount(
      size: ledgerHeroSize,
      color: color,
    ).copyWith(letterSpacing: -1.5, height: 1);
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(ledgerGutter, 24, ledgerGutter, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LedgerCaps(label),
          const SizedBox(height: 8),
          if (figure != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  if (minor != null && currency != null) ...[
                    Text(
                      currency!,
                      style: AppTypography.amount(
                        size: 18,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    figure,
                    key: const Key('ledger-hero-figure'),
                    style: figureStyle,
                  ),
                ],
              ),
            ),
          if (caption != null) ...[
            const SizedBox(height: 8),
            Text(
              maskAmountsIf(hidden, caption!),
              style: theme.textTheme.bodyMedium!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(onTap: onTap, child: body),
    );
  }
}

/// [minor] as whole units with thousands separators, the sign kept: the
/// lead figure never shows cents, and drops them rather than round up.
String wholeAmount(int minor) =>
    formatMoney(Money(minor - minor.remainder(100)), withCurrency: false);

/// What a masked lead figure shows.
const hiddenAmount = '•••••';

/// A small-capitals label in the muted colour, such as SAFE TO SPEND
/// TODAY.
class LedgerCaps extends StatelessWidget {
  const LedgerCaps(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: Theme.of(context).textTheme.labelSmall!.copyWith(
      color: PesaColors.of(context).textMuted,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.8,
    ),
  );
}

/// A section's title in the display font, with an optional muted [count]
/// or note and an [action] link at the end.
class LedgerSection extends StatelessWidget {
  const LedgerSection(
    this.title, {
    this.note,
    this.action,
    this.onAction,
    this.actionKey,
    super.key,
  });

  final String title;
  final String? note;
  final String? action;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(ledgerGutter, 26, ledgerGutter, 4),
      child: Row(
        children: [
          Expanded(
            // The note beside the title while both fit whole; at large
            // text, under it, so no word breaks.
            child: BesideOrUnder(
              lead: Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium!.copyWith(
                    fontFamily: BrandTokens.displayFont,
                    fontWeight: FontWeight.w600,
                    fontSize: 18,
                  ),
                ),
              ),
              gap: 12,
              end: note == null
                  ? const SizedBox.shrink()
                  : Text(
                      note!,
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: colors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
          if (action != null)
            TextButton(
              key: actionKey,
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: colors.link,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsetsDirectional.only(start: 12),
              ),
              child: Text(action!),
            ),
        ],
      ),
    );
  }
}

/// The hairline between lines, from the gutter to the screen's edge, or
/// from past a leading icon with [indent].
class LedgerHair extends StatelessWidget {
  const LedgerHair({this.indent = false, super.key});

  final bool indent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: indent ? 70 : ledgerGutter),
    child: Divider(
      height: 1,
      thickness: 1,
      color: PesaColors.of(context).border,
    ),
  );
}

/// A line: an optional leading icon in a soft circle, a name and a muted
/// line under it, an optional amount, and a chevron when it opens
/// something.
class LedgerRow extends StatelessWidget {
  const LedgerRow({
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.value,
    this.valueColor,
    this.tone,
    this.onTap,
    this.chevron,
    this.trailing,
    this.gutter = ledgerGutter,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Side padding; 0 inside a list that is already padded.
  final double gutter;
  final Widget? leading;

  /// Already formatted; masked here while amounts are hidden.
  final String? value;
  final Color? valueColor;

  /// The icon's colour, with its circle a soft wash of it.
  final Color? tone;
  final VoidCallback? onTap;

  /// Shows the chevron; by default when the line opens something.
  final bool? chevron;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    final iconColor = tone ?? colors.textMuted;
    final lead =
        leading ??
        (icon == null
            ? null
            : Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tone == null
                      ? colors.selected
                      : tone!.withValues(alpha: 0.14),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: iconColor),
              ));
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
        child: Row(
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 14)],
            Expanded(
              // The amount beside the name while the name's words fit
              // whole; at large text, under it.
              child: BesideOrUnder(
                gap: 12,
                lead: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge!.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        maskAmountsIf(hidden, subtitle!),
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                  ],
                ),
                end: value == null
                    ? const SizedBox.shrink()
                    : FigureText(
                        maskAmountsIf(hidden, value!),
                        style: AppTypography.rowAmount(
                          valueColor ?? theme.colorScheme.onSurface,
                        ),
                      ),
              ),
            ),
            ?trailing,
            if (chevron ?? onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 20, color: colors.textMuted),
            ],
          ],
        ),
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}
