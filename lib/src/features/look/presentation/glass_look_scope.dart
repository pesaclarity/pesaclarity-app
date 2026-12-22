import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/look/look_settings.dart';
import '../../../shared/widgets/glass.dart';
import '../application/look_providers.dart';

/// Turns the Glass look on for everything below: the tab bar, sheets and
/// the Ask bar. It sits above the router's navigator so sheets follow it.
class GlassLookScope extends ConsumerWidget {
  const GlassLookScope({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GlassScope(
    on: ref.watch(currentLookProvider).surface == SurfaceLook.glass,
    child: child,
  );
}
