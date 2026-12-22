import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Whether the Glass look is on below this point (Ledger design). It is
/// off, whatever was chosen, when the phone asks for more contrast: a
/// solid surface keeps text at its full contrast.
class GlassScope extends InheritedWidget {
  const GlassScope({required this.on, required super.child, super.key});

  final bool on;

  static bool of(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<GlassScope>()?.on ?? false) &&
      !MediaQuery.highContrastOf(context);

  @override
  bool updateShouldNotify(GlassScope old) => old.on != on;
}

/// A surface's colour under Glass: let what is behind show through, a
/// little more in dark.
Color glassTint(BuildContext context, Color solid) => solid.withValues(
  alpha: Theme.of(context).brightness == Brightness.dark ? 0.58 : 0.62,
);

/// [child] over a blur of what is behind it, inside [shape]. Draw the
/// child's own background with [glassTint].
class GlassBlur extends StatelessWidget {
  const GlassBlur({required this.shape, required this.child, super.key});

  final ShapeBorder shape;
  final Widget child;

  /// The blur's strength.
  static const sigma = 20.0;

  @override
  Widget build(BuildContext context) => ClipPath(
    clipper: ShapeBorderClipper(shape: shape),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    ),
  );
}
