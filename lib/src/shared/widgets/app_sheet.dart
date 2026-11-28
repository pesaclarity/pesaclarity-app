import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import '../accessibility.dart';
import '../adaptive/adaptive.dart';

/// Opens a sheet from the bottom the same way everywhere: as tall as it
/// needs, with a handle to drag it away and a close button, clear of the
/// phone's edges. Build it with [SheetBody].
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  // Shows in place, without sliding up, when the phone asks for less
  // motion.
  sheetAnimationStyle: reduceMotion(context)
      ? AnimationStyle.noAnimation
      : null,
  builder: (context) => SheetFrame(child: builder(context)),
);

/// The top of every sheet: the drag handle in the middle and a close
/// button at the start, so a sheet can be shut with a tap as well as a
/// drag. [child] goes under it.
class SheetFrame extends StatefulWidget {
  const SheetFrame({required this.child, super.key});

  final Widget child;

  /// The height of the row with the handle and the close button.
  static const topHeight = Layout.minTouch;

  @override
  State<SheetFrame> createState() => _SheetFrameState();
}

/// A sheet with a form asks before a tap above it, a swipe down, the back
/// button or the close button throws away what was typed in it. Saving
/// closes it without asking, and with nothing typed it closes as any sheet.
class _SheetFrameState extends State<SheetFrame> {
  /// The form's text fields, with what each held when the sheet opened.
  final _start = <TextEditingController, String>{};
  var _hasForm = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _noteFields());
  }

  /// Notes what each field not seen before holds: as the sheet opens, and
  /// before each touch, so a form that shows later counts too.
  void _noteFields() {
    if (!mounted) return;
    final fields = _fields();
    for (final field in fields) {
      _start.putIfAbsent(field, () => field.text);
    }
    if (fields.isNotEmpty && !_hasForm) setState(() => _hasForm = true);
  }

  /// The text fields in a form on this sheet.
  List<TextEditingController> _fields() {
    final found = <TextEditingController>[];
    void visit(Element element, bool inForm) {
      final widget = element.widget;
      if (inForm && widget is EditableText) found.add(widget.controller);
      element.visitChildren((child) => visit(child, inForm || widget is Form));
    }

    if (mounted) context.visitChildElements((child) => visit(child, false));
    return found;
  }

  /// Whether anything in the form differs from when the sheet opened.
  bool get _typed =>
      _hasForm && _fields().any((f) => f.text != (_start[f] ?? ''));

  Future<void> _closing(bool didPop, Object? result) async {
    if (didPop) return;
    final route = ModalRoute.of(context);
    if (_typed &&
        !await confirmDelete(
          context,
          title: 'Discard what you typed?',
          body: "It isn't saved yet.",
          action: 'Discard',
        )) {
      return;
    }
    // Once only, should two taps both ask it to close.
    if (mounted && (route?.isCurrent ?? false)) {
      Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final frame = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: SheetFrame.topHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 4,
                top: 0,
                bottom: 0,
                child: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
        Flexible(child: widget.child),
      ],
    );
    return PopScope<Object?>(
      canPop: !_hasForm,
      onPopInvokedWithResult: _closing,
      // Once something is typed, a swipe down asks too, rather than
      // dragging the sheet away.
      child: RawGestureDetector(
        gestures: {
          _DragWhenTyped: GestureRecognizerFactoryWithHandlers<_DragWhenTyped>(
            () => _DragWhenTyped(() => _typed),
            (drag) => drag.onEnd = (details) {
              if ((details.primaryVelocity ?? 0) >= 0) {
                Navigator.of(context).maybePop();
              }
            },
          ),
        },
        child: Listener(onPointerDown: (_) => _noteFields(), child: frame),
      ),
    );
  }
}

/// A drag down the sheet, taken only while [typed] says something is
/// typed; otherwise the sheet's own drag has it.
class _DragWhenTyped extends VerticalDragGestureRecognizer {
  _DragWhenTyped(this.typed);

  final bool Function() typed;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      typed() && super.isPointerAllowed(event);
}

/// A sheet's content: its [title], an optional [subtitle], then
/// [children] at full width. The main button goes last in [children]. It
/// scrolls when tall and stays above the keyboard.
class SheetBody extends StatelessWidget {
  const SheetBody({
    required this.children,
    this.title,
    this.subtitle,
    super.key,
  });

  final String? title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        // Clear of the phone's gesture bar, which the sheet's safe area
        // leaves out.
        padding: EdgeInsets.fromLTRB(
          Layout.gutter,
          0,
          Layout.gutter,
          Layout.screenBottom + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null)
              Semantics(
                header: true,
                child: Text(title!, style: theme.textTheme.headlineSmall),
              ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: theme.textTheme.bodyMedium!.copyWith(
                  color: PesaColors.of(context).textMuted,
                ),
              ),
            ],
            if (title != null || subtitle != null) const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}
