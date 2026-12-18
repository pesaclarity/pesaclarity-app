import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';

/// A muted note in the gutter of a Ledger detail page, such as what an
/// empty section means or how its figures are counted.
class LedgerNote extends StatelessWidget {
  const LedgerNote(this.text, {this.top = 8, super.key});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: PesaColors.of(context).textMuted),
    ),
  );
}

/// [child] inside the Ledger gutter.
class LedgerPadded extends StatelessWidget {
  const LedgerPadded(this.child, {this.top = 0, this.bottom = 0, super.key});

  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, bottom),
    child: child,
  );
}

/// [rows] with a hairline between each, indented past icons when
/// [indent].
List<Widget> ledgerLines(Iterable<Widget> rows, {bool indent = false}) => [
  for (final (i, r) in rows.indexed) ...[
    if (i > 0) LedgerHair(indent: indent),
    r,
  ],
];

/// The Ledger design's client colours: the timesheet and the calendar
/// show each client's work in one colour, picked from the client's id so
/// it stays the same everywhere. Nothing is stored.
const _palette = [
  Color(0xFF2563EB),
  Color(0xFF059669),
  Color(0xFFCA8A04),
  Color(0xFF7C3AED),
  Color(0xFFDB2777),
  Color(0xFF0891B2),
];

Color clientColour(int clientId) => _palette[clientId % _palette.length];

/// A client's colour as a small dot before its name.
class ClientDot extends StatelessWidget {
  const ClientDot(this.clientId, {this.size = 10, super.key});

  final int clientId;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: clientColour(clientId),
      ),
    ),
  );
}

/// What is not a line sits in the Ledger gutter; lines keep it themselves.
typedef Gutter = LedgerPadded;

/// A Ledger screen's list padding: no sides, as lines run to the edges.
EdgeInsets ledgerList(BuildContext context, {double top = 8}) =>
    EdgeInsets.only(top: top, bottom: Layout.listEnd(context));

/// Label and value lines (the design's KV) lined up on the Ledger gutter:
/// [LabelValueRow] keeps a card's padding itself, so this adds the rest.
class LedgerFigures extends StatelessWidget {
  const LedgerFigures(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: ledgerGutter - Layout.cardPadding,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
