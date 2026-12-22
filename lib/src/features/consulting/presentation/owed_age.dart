import 'package:material_ui/material_ui.dart';

import '../../../theme/pesa_colors.dart';
import '../application/home_providers.dart';

/// Each age bucket's name, as Home and the Invoices list both show it.
const owedAgeLabels = {
  OwedAge.notDue: 'Not due yet',
  OwedAge.upTo30: '1 to 30 days late',
  OwedAge.upTo60: '31 to 60 days late',
  OwedAge.over60: 'Over 60 days late',
};

/// Each age's colour on the bar: calm while not due, warmer as it ages.
Color owedAgeColor(BuildContext context, OwedAge age) {
  final colors = PesaColors.of(context);
  return switch (age) {
    OwedAge.notDue => colors.textMuted,
    OwedAge.upTo30 => colors.warning,
    OwedAge.upTo60 => Theme.of(context).colorScheme.error,
    OwedAge.over60 => colors.danger,
  };
}
