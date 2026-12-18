import 'package:material_ui/material_ui.dart';

import '../../core/money/balance_visibility.dart';
import '../../theme/app_typography.dart';
import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'amounts_hidden.dart';
import 'figures.dart';
import 'ledger.dart';

/// More Ledger pieces for pushed detail screens: a row of round chips for
/// the screen's actions, and quiet name and amount lines such as a
/// statement's or a drawer count's.

/// A pushed Ledger screen's list padding: lines run to the edges and keep
/// the gutter themselves.
EdgeInsets ledgerScreenList(BuildContext context) =>
    EdgeInsets.only(bottom: Layout.listEnd(context));

/// The screen's actions as round chips under its figure.
class LedgerChips extends StatelessWidget {
  const LedgerChips({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(ledgerGutter, 14, ledgerGutter, 0),
    child: Wrap(spacing: 8, runSpacing: 8, children: children),
  );
}

/// One action chip: filled for the main action, outlined for the rest.
/// Drawn 38 high, with a 48 high target.
class LedgerChip extends StatelessWidget {
  const LedgerChip({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder();
    final padding = EdgeInsets.fromLTRB(icon == null ? 16 : 12, 0, 16, 0);
    const size = Size(0, 38);
    final child = icon == null
        ? Text(label)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 6),
              Text(label),
            ],
          );
    if (primary) {
      return FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          shape: shape,
          minimumSize: size,
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        shape: shape,
        minimumSize: size,
        padding: padding,
        tapTargetSize: MaterialTapTargetSize.padded,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        side: BorderSide(color: PesaColors.of(context).border),
      ),
      child: child,
    );
  }
}

/// A name and its value on one quiet line, the name muted; [strong] for a
/// total, with a rule above it ending at the gutter. [detail] goes under
/// the name; amounts in it are masked while amounts are hidden.
class LedgerAmountLine extends StatelessWidget {
  const LedgerAmountLine(
    this.name,
    this.value, {
    this.detail,
    this.strong = false,
    this.valueColor,
    super.key,
  });

  final String name;

  /// Already formatted, and masked here while amounts are hidden.
  final String value;
  final String? detail;
  final bool strong;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final ink = theme.colorScheme.onSurface;
    final hidden = AmountsHidden.of(context);
    final line = Padding(
      padding: EdgeInsets.fromLTRB(
        ledgerGutter,
        strong ? 10 : 8,
        ledgerGutter,
        8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.bodyLarge!.copyWith(
                    color: strong ? ink : colors.textMuted,
                    fontWeight: strong ? FontWeight.w600 : null,
                  ),
                ),
                if (detail != null)
                  Text(
                    maskAmountsIf(hidden, detail!),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FigureText(
            maskAmountsIf(hidden, value),
            style: AppTypography.rowAmount(valueColor ?? ink),
          ),
        ],
      ),
    );
    if (!strong) return line;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
          child: Divider(height: 1, thickness: 1, color: colors.border),
        ),
        line,
      ],
    );
  }
}
