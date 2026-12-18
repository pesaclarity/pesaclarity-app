import 'package:material_ui/material_ui.dart';

import '../../theme/brand_tokens.dart';
import '../../theme/pesa_colors.dart';

/// Ledger groups for a block of settings that a screen may place inside its
/// own side padding or edge to edge: the group's title and its hairlines
/// start where the rows' text starts (the list tile padding around them),
/// so the block lines up with Ledger lines either way.

/// Where the rows' text starts: the list tiles' start padding here.
double ledgerBlockStart(BuildContext context) {
  final padding = ListTileTheme.of(context).contentPadding;
  if (padding == null) return 16;
  final direction = Directionality.of(context);
  final resolved = padding.resolve(direction);
  return direction == TextDirection.ltr ? resolved.left : resolved.right;
}

/// A group's title in the display font, as LedgerSection draws it.
class LedgerBlockTitle extends StatelessWidget {
  const LedgerBlockTitle(this.title, {this.flush = false, super.key});

  final String title;

  /// No side padding, for a sheet or page that pads its content itself.
  final bool flush;

  @override
  Widget build(BuildContext context) {
    final start = flush ? 0.0 : ledgerBlockStart(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, 26, start, 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium!.copyWith(
            fontFamily: BrandTokens.displayFont,
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
      ),
    );
  }
}

/// The hairline between a block's rows, from where their text starts.
class LedgerBlockHair extends StatelessWidget {
  const LedgerBlockHair({super.key});

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    indent: ledgerBlockStart(context),
    color: PesaColors.of(context).border,
  );
}

/// A muted note under a group, such as what a setting leaves out.
class LedgerBlockNote extends StatelessWidget {
  const LedgerBlockNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final start = ledgerBlockStart(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, 10, start, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: PesaColors.of(context).textMuted),
      ),
    );
  }
}

/// A group: its [title] when it has one, then its rows with hairlines
/// between.
List<Widget> ledgerBlock(String? title, List<Widget> rows) => [
  if (title != null) LedgerBlockTitle(title),
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) const LedgerBlockHair(),
    row,
  ],
];
