import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';

/// A line the pages opened from the consulting More tab share in the
/// Ledger design: a line with something under it, such as its status or its
/// one action.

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
