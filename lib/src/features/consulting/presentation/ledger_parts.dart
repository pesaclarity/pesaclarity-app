import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';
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
