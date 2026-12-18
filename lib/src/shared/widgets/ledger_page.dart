import 'package:material_ui/material_ui.dart';

import '../../theme/brand_tokens.dart';
import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'ledger.dart';

/// Ledger pieces for pushed Settings pages: a list whose lines run to the
/// screen's edges, a group of lines under a title, a quiet note, the
/// screen's buttons and a flow's step marks.

/// A pushed page's list: no side padding, so hairlines reach the edge;
/// list tiles keep the gutter. Settings pages are short, so every line is
/// built at once.
class LedgerPageList extends StatelessWidget {
  const LedgerPageList({
    required this.children,
    this.top = 8,
    this.physics,
    super.key,
  });

  final List<Widget> children;
  final double top;

  /// Such as always scrollable, for pull to refresh.
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => ListTileTheme(
    data: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: ledgerGutter),
    ),
    child: SingleChildScrollView(
      physics: physics,
      padding: EdgeInsets.only(top: top, bottom: Layout.listEnd(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

/// A group of lines: its [title] when it has one, then [rows] with
/// hairlines between, and a muted [footer] under them.
List<Widget> ledgerGroup(
  String? title,
  List<Widget> rows, {
  String? note,
  String? footer,
}) => [
  if (title != null) LedgerSection(title, note: note),
  for (final (i, row) in rows.indexed) ...[if (i > 0) const LedgerHair(), row],
  if (footer != null) LedgerNote(footer),
];

/// A quiet paragraph in the gutter; [lead] for a screen's opening line,
/// a step larger and in the text colour.
class LedgerNote extends StatelessWidget {
  const LedgerNote(this.text, {this.lead = false, this.icon, super.key});

  final String text;
  final bool lead;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final style = lead
        ? theme.textTheme.bodyLarge!.copyWith(height: 1.45)
        : theme.textTheme.bodySmall!.copyWith(
            color: colors.textMuted,
            height: 1.5,
          );
    final words = Text(text, style: style);
    return Padding(
      padding: const EdgeInsets.fromLTRB(ledgerGutter, 14, ledgerGutter, 14),
      child: icon == null
          ? words
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 10),
                  child: Icon(icon, size: 16, color: colors.textMuted),
                ),
                Expanded(child: words),
              ],
            ),
    );
  }
}

/// The screen's buttons, full width in the gutter, one under another.
class LedgerActions extends StatelessWidget {
  const LedgerActions({
    required this.children,
    this.top = 16,
    this.bottom = 4,
    super.key,
  });

  final List<Widget> children;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, bottom),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          child,
        ],
      ],
    ),
  );
}

/// A flow's steps as short bars, those reached in the accent colour.
class LedgerSteps extends StatelessWidget {
  const LedgerSteps({
    required this.count,
    required this.at,
    this.gutter = ledgerGutter,
    super.key,
  });

  final int count;

  /// The step shown, from 0.
  final int at;

  /// Side padding; 0 in a sheet, which pads itself.
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final on = Theme.of(context).colorScheme.primary;
    final off = PesaColors.of(context).selected;
    return Semantics(
      label: 'Step ${at + 1} of $count',
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 0),
        child: Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: i <= at ? on : off,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A step's question in the display size, in the gutter.
class LedgerStepTitle extends StatelessWidget {
  const LedgerStepTitle(
    this.text, {
    this.detail,
    this.gutter = ledgerGutter,
    super.key,
  });

  final String text;
  final String? detail;

  /// Side padding; 0 in a sheet, which pads itself.
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              text,
              style: theme.textTheme.headlineSmall!.copyWith(
                fontFamily: BrandTokens.displayFont,
                fontWeight: FontWeight.w600,
                fontSize: 22,
              ),
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 8),
            Text(
              detail!,
              style: theme.textTheme.bodyMedium!.copyWith(
                color: PesaColors.of(context).textMuted,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Something to keep or check, such as a recovery key or safety words,
/// ringed by a dashed line rather than set in a card.
class LedgerKeyBox extends StatelessWidget {
  const LedgerKeyBox({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashedRing(PesaColors.of(context).border),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      child: child,
    ),
  );
}

class _DashedRing extends CustomPainter {
  const _DashedRing(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final ring = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      );
    for (final metric in ring.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRing old) => old.color != color;
}
