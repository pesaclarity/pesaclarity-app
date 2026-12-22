import 'package:material_ui/material_ui.dart';

import '../../theme/pesa_colors.dart';

/// A tab's search field (Ledger): rounded, with the search icon first.
InputDecoration searchDecoration(
  BuildContext context, {
  required String hint,
  Widget? suffixIcon,
}) {
  final colors = PesaColors.of(context);
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(28),
    borderSide: BorderSide(color: colors.border),
  );
  return InputDecoration(
    hintText: hint,
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.link, width: 2),
    ),
    contentPadding: const EdgeInsets.symmetric(vertical: 12),
    prefixIcon: const Icon(Icons.search),
    suffixIcon: suffixIcon,
  );
}
