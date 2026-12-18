import 'package:material_ui/material_ui.dart';

import '../../theme/brand_tokens.dart';
import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'ledger.dart';

/// Ledger pieces for settings-like screens built from list tiles: a list
/// whose tiles keep the gutter, groups of tiles under a title with
/// hairlines between, and a quiet note.

/// A settings screen's list: lines run to the screen's edges, so the list
/// has no side padding; tiles keep the gutter themselves.
class LedgerTileList extends StatelessWidget {
  const LedgerTileList({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListTileTheme.merge(
    contentPadding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
    child: ListView(
      padding: EdgeInsets.only(top: 8, bottom: Layout.listEnd(context)),
      children: children,
    ),
  );
}

/// A Ledger group: its [title], then its rows with hairlines between, then
/// an optional [note]. [gutter] is the side margin; 0 when the host already
/// keeps the group in the gutter.
List<Widget> ledgerGroup(
  List<Widget> rows, {
  String? title,
  String? note,
  double gutter = ledgerGutter,
}) => [
  if (title != null) LedgerGroupTitle(title, gutter: gutter),
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) LedgerGroupHair(gutter: gutter),
    row,
  ],
  if (note != null) LedgerNote(note, gutter: gutter),
];

/// A group's title in the display font, as [LedgerSection] draws it, with
/// its own side margin.
class LedgerGroupTitle extends StatelessWidget {
  const LedgerGroupTitle(this.title, {this.gutter = ledgerGutter, super.key});

  final String title;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    if (gutter == ledgerGutter) return LedgerSection(title);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 26, gutter, 4),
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

/// The hairline between a group's rows. With a 0 [gutter] the host keeps
/// the group in the gutter, so the line starts at the group's edge and runs
/// on through the host's margin to the screen's edge, as [LedgerHair] does.
class LedgerGroupHair extends StatelessWidget {
  const LedgerGroupHair({this.gutter = ledgerGutter, super.key});

  final double gutter;

  @override
  Widget build(BuildContext context) {
    if (gutter == ledgerGutter) return const LedgerHair();
    final line = Divider(
      height: 1,
      thickness: 1,
      color: PesaColors.of(context).border,
    );
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: 1,
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          minWidth: constraints.maxWidth + ledgerGutter - gutter,
          maxWidth: constraints.maxWidth + ledgerGutter - gutter,
          child: line,
        ),
      ),
    );
  }
}

/// A quiet note under a group or a screen's intro: small and muted.
class LedgerNote extends StatelessWidget {
  const LedgerNote(this.text, {this.gutter = ledgerGutter, super.key});

  final String text;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 14),
      child: Text(
        text,
        style: theme.textTheme.bodySmall!.copyWith(
          color: PesaColors.of(context).textMuted,
          height: 1.5,
        ),
      ),
    );
  }
}
