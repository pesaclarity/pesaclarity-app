import 'package:material_ui/material_ui.dart';

import '../../../theme/pesa_colors.dart';

/// Google Play's green, for the sheet's buttons.
const _playGreen = Color(0xFF01875F);

/// "Update available", in the look of Play's own update prompt. Returns
/// true for Update, false or null otherwise.
Future<bool?> showUpdateAvailableSheet(BuildContext context) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => const UpdateAvailableSheet(),
    );

class UpdateAvailableSheet extends StatelessWidget {
  const UpdateAvailableSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = PesaColors.of(context).textMuted;
    const buttonStyle = ButtonStyle(
      foregroundColor: WidgetStatePropertyAll(_playGreen),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Google Play',
            style: theme.textTheme.labelMedium!.copyWith(color: muted),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/icon/launcher.png',
                  width: 48,
                  height: 48,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Update available',
                      style: theme.textTheme.titleLarge!.copyWith(fontSize: 22),
                    ),
                    Text(
                      'Pesa Clarity',
                      style: theme.textTheme.bodyMedium!.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'To use the latest features and fixes, update to the newest '
            'version of this app.',
            style: theme.textTheme.bodyMedium!.copyWith(
              fontSize: 14,
              color: muted,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                style: buttonStyle,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No thanks'),
              ),
              FilledButton(
                style: const ButtonStyle(
                  backgroundColor: WidgetStatePropertyAll(_playGreen),
                  foregroundColor: WidgetStatePropertyAll(Colors.white),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Update'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
