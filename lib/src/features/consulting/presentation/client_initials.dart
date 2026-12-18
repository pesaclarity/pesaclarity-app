import 'package:material_ui/material_ui.dart';

import '../../../theme/pesa_colors.dart';

/// A client's initials in a soft circle, as a line's lead.
class ClientInitials extends StatelessWidget {
  const ClientInitials(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) {
    final words = name
        .split(RegExp(r'[\s,]+'))
        .where((w) => w.isNotEmpty)
        .take(2);
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: PesaColors.of(context).selected,
        ),
        padding: const EdgeInsets.all(4),
        // Large text shrinks the initials to fit the circle, unbroken.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            words.map((w) => w[0].toUpperCase()).join(),
            maxLines: 1,
            softWrap: false,
            style: Theme.of(context).textTheme.labelMedium!
                .copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
