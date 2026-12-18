import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';
import '../../../theme/layout.dart';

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
