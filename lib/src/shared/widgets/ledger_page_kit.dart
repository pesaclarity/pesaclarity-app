import 'package:material_ui/material_ui.dart';

import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'ledger.dart';

/// Ledger pieces for a pushed settings page: a list whose lines run to the
/// screen's edges, hairlines between rows, a muted note at the gutter, and
/// an inset for a field, a button or a block from before the design.

/// A pushed Ledger page's list. Lines run to the edges, so the list has no
/// side padding; list tiles keep the gutter themselves.
class LedgerListView extends StatelessWidget {
  const LedgerListView({required this.children, this.top = 8, super.key});

  final List<Widget> children;
  final double top;

  @override
  Widget build(BuildContext context) => ListTileTheme.merge(
    contentPadding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
    child: ListView(
      padding: EdgeInsets.only(top: top, bottom: Layout.listEnd(context)),
      children: children,
    ),
  );
}

/// [rows] with a hairline between each, from the gutter or, with
/// [indent], from past a leading icon.
List<Widget> ledgerLines(Iterable<Widget> rows, {bool indent = false}) => [
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) LedgerHair(indent: indent),
    row,
  ],
];

/// A muted line of text at the gutter: a page's short intro or the note
/// under a group.
class LedgerNote extends StatelessWidget {
  const LedgerNote(this.text, {this.top = 8, this.bottom = 8, super.key});

  final String text;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, bottom),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium!
          .copyWith(color: PesaColors.of(context).textMuted),
    ),
  );
}

/// Keeps [child] in the gutter: a field, a button, or a card from before
/// the design, whose tiles then start at the gutter as the rows do.
class LedgerInset extends StatelessWidget {
  const LedgerInset(this.child, {this.top = 0, this.bottom = 0, super.key});

  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, bottom),
    child: ListTileTheme.merge(contentPadding: EdgeInsets.zero, child: child),
  );
}
