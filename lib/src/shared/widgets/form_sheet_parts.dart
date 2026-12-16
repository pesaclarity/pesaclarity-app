import 'package:material_ui/material_ui.dart';

import '../../theme/layout.dart';

/// A labelled text field on a form sheet, keyed `<prefix>-<name>`.
class SheetTextField extends StatelessWidget {
  const SheetTextField(
    this.prefix,
    this.name,
    this.label,
    this.controller, {
    this.type,
    super.key,
  });

  final String prefix;
  final String name;
  final String label;
  final TextEditingController controller;
  final TextInputType? type;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: Key('$prefix-$name'),
      controller: controller,
      keyboardType: type,
      decoration: InputDecoration(labelText: label),
    ),
  );
}

/// The error, when there is one, and the save button of a form sheet,
/// keyed `<prefix>-error` and `<prefix>-save`.
class SheetSaveFooter extends StatelessWidget {
  const SheetSaveFooter({
    required this.prefix,
    required this.label,
    required this.error,
    required this.onSave,
    super.key,
  });

  final String prefix;
  final String label;
  final String? error;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            error!,
            key: Key('$prefix-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      SizedBox(
        height: Layout.minTouch,
        child: FilledButton(
          key: Key('$prefix-save'),
          onPressed: onSave,
          child: Text(label),
        ),
      ),
    ],
  );
}
