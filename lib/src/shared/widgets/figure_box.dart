import 'package:material_ui/material_ui.dart';

import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'figures.dart';

/// A few worked-out figures under a form's fields, such as how a loan
/// payment splits or what a deposit pays: each row a label at the start and
/// its value at the end, on the field fill. The values are already
/// formatted, and masked while amounts are hidden.
class FigureBox extends StatelessWidget {
  const FigureBox({required this.rows, super.key});

  final List<(String label, String value)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final labelStyle = theme.textTheme.bodyMedium!;
    final valueStyle = labelStyle.copyWith(fontWeight: FontWeight.w600);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Layout.cardPadding,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: colors.field,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 4),
            MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(label, style: labelStyle)),
                  const SizedBox(width: Layout.cardGap),
                  FigureText(value, style: valueStyle),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
