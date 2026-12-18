import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';
import '../../../theme/pesa_colors.dart';

/// Parts the pages opened from the consulting More tab share in the Ledger
/// design: a muted note, a part kept in the gutter, and a line with
/// something under it, such as its status or its one action.

/// A muted note in the gutter, such as what a section means or what an
/// empty one would hold.
class MoreNote extends StatelessWidget {
  const MoreNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(ledgerGutter, 8, ledgerGutter, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: PesaColors.of(context).textMuted),
    ),
  );
}

/// A part that is not a line, such as a button or a form field, with the
/// gutter on each side.
class MoreGutter extends StatelessWidget {
  const MoreGutter(this.child, {this.top = 0, super.key});

  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, 0),
    child: child,
  );
}

/// A [LedgerRow] with [below] under its name, such as its status marks or
/// the action it offers; the whole line opens [onTap].
class MoreLine extends StatelessWidget {
  const MoreLine({
    required this.title,
    this.subtitle,
    this.icon,
    this.value,
    this.below,
    this.trailing,
    this.onTap,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Already formatted; masked while amounts are hidden.
  final String? value;
  final Widget? below;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final line = LedgerRow(
      title: title,
      subtitle: subtitle,
      icon: icon,
      value: value,
      trailing: trailing,
      chevron: onTap != null,
    );
    final below = this.below;
    final body = below == null
        ? line
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              line,
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  icon == null ? ledgerGutter : 70,
                  0,
                  ledgerGutter,
                  10,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: below,
                ),
              ),
            ],
          );
    return onTap == null ? body : InkWell(onTap: onTap, child: body);
  }
}

/// [lines] with a hairline between each two, past the icon when [indent].
List<Widget> hairlined(Iterable<Widget> lines, {bool indent = false}) => [
  for (final (i, line) in lines.indexed) ...[
    if (i > 0) LedgerHair(indent: indent),
    line,
  ],
];
