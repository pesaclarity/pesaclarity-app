import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';
import '../../../theme/calendar_palette.dart';
import '../../../theme/layout.dart';

/// The Ledger design's client colours: the timesheet and the calendar
/// show each client's work in one colour, picked from the client's id so
/// it stays the same everywhere. Nothing is stored.
Color clientColour(int clientId) => calendarPalette[clientColourKey(clientId)]!;

/// The [calendarPalette] key of [clientColour].
String clientColourKey(int clientId) =>
    calendarPaletteKeys[clientId % calendarPaletteKeys.length];

/// A client's colour as a small dot before its name; for an entry with
/// a [colour] of its own (a palette key), that colour.
class ClientDot extends StatelessWidget {
  const ClientDot(this.clientId, {this.size = 10, this.colour, super.key});

  final int clientId;
  final double size;
  final String? colour;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: calendarColour(colour) ?? clientColour(clientId),
      ),
    ),
  );
}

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
