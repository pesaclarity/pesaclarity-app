import 'package:material_ui/material_ui.dart';

import '../../theme/calendar_palette.dart';
import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';

/// "Colour": the item's default and the [calendarPalette] as round
/// swatches, the chosen one ringed with a check. [selected] is a palette
/// key, or null for the default. A [defaultKey] the default already is
/// shows once, as Default.
class ColourRow extends StatelessWidget {
  const ColourRow({
    required this.defaultColour,
    required this.selected,
    required this.onChanged,
    this.defaultKey,
    super.key,
  });

  /// What the item shows in with no colour of its own.
  final Color defaultColour;

  /// The palette key the default is, when it is one.
  final String? defaultKey;
  final String? selected;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final keys = [
      for (final k in calendarPaletteKeys)
        if (k != defaultKey) k,
    ];
    final chosen = keys.contains(selected) ? selected : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Colour',
          style: theme.textTheme.bodyMedium!.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            _Swatch(
              key: const Key('colour-default'),
              colour: defaultColour,
              name: 'default',
              selected: chosen == null,
              onTap: () => onChanged(null),
            ),
            for (final k in keys)
              _Swatch(
                key: Key('colour-$k'),
                colour: calendarPalette[k]!,
                name: k,
                selected: chosen == k,
                onTap: () => onChanged(k),
              ),
          ],
        ),
        ExcludeSemantics(
          child: SizedBox(
            width: Layout.minTouch,
            child: Text(
              'Default',
              textAlign: TextAlign.center,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.colour,
    required this.name,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final Color colour;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).colorScheme.onSurface;
    final check =
        ThemeData.estimateBrightnessForColor(colour) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Semantics(
      button: true,
      label: 'Colour $name${selected ? ', selected' : ''}',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: Layout.minTouch / 2,
        child: SizedBox.square(
          dimension: Layout.minTouch,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: selected ? Border.all(color: ring, width: 2) : null,
              ),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: colour,
                  shape: BoxShape.circle,
                ),
                child: selected
                    ? Icon(Icons.check, size: 16, color: check)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
