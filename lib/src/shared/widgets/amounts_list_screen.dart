import 'package:material_ui/material_ui.dart';

import '../../theme/layout.dart';
import 'amounts_hidden.dart';

/// A screen of one scrolling list whose amounts follow the eye in the
/// app bar.
class AmountsListScreen extends StatelessWidget {
  const AmountsListScreen({
    required this.title,
    required this.children,
    super.key,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: const [AmountsEye(), SizedBox(width: 8)],
    ),
    body: AmountsHiddenScope(
      child: ListView(padding: Layout.screenList(context), children: children),
    ),
  );
}
