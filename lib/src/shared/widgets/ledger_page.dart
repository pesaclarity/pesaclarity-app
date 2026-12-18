import 'package:material_ui/material_ui.dart';

import '../../theme/brand_tokens.dart';
import '../../theme/layout.dart';
import '../../theme/pesa_colors.dart';
import 'ledger.dart';

/// Ledger pieces for pushed pages: a list whose lines run to the screen's
/// edges, groups of lines under a title, hairlines, a quiet note, a part
/// kept in the gutter, the screen's buttons and a flow's step marks.

/// A pushed page's list: no side padding, so hairlines reach the edge;
/// list tiles keep the gutter. [lazy] builds lines as they scroll in; a
/// short page builds every line at once.
class LedgerPageList extends StatelessWidget {
  const LedgerPageList({
    required this.children,
    this.top = 8,
    this.physics,
    this.lazy = true,
    super.key,
  });

  final List<Widget> children;
  final double top;

  /// Such as always scrollable, for pull to refresh.
  final ScrollPhysics? physics;
  final bool lazy;

  @override
  Widget build(BuildContext context) {
    final padding = EdgeInsets.only(top: top, bottom: Layout.listEnd(context));
    return ListTileTheme.merge(
      contentPadding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: lazy
          ? ListView(physics: physics, padding: padding, children: children)
          : SingleChildScrollView(
              physics: physics,
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
    );
  }
}

/// A Ledger list's padding: no sides, as lines run to the edges.
EdgeInsets ledgerList(BuildContext context, {double top = 8}) =>
    EdgeInsets.only(top: top, bottom: Layout.listEnd(context));

/// Where the rows' text starts: the list tiles' start padding here, 0 in
/// a host that keeps its rows in the gutter itself.
double ledgerTileStart(BuildContext context) {
  final padding = ListTileTheme.of(context).contentPadding;
  if (padding == null) return 16;
  final direction = Directionality.of(context);
  final resolved = padding.resolve(direction);
  return direction == TextDirection.ltr ? resolved.left : resolved.right;
}

/// [rows] with a hairline between each, from the gutter or, with
/// [indent], from past a leading icon.
List<Widget> ledgerLines(Iterable<Widget> rows, {bool indent = false}) => [
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) LedgerHair(indent: indent),
    row,
  ],
];

/// A group of lines: its [title] with an optional [note] beside it, then
/// [rows] with hairlines between, and a muted [footer] under them. The
/// group starts at [gutter], or where the rows' text starts when null.
List<Widget> ledgerGroup(
  List<Widget> rows, {
  String? title,
  String? note,
  String? footer,
  double? gutter,
}) => [
  if (title != null) LedgerGroupTitle(title, note: note, gutter: gutter),
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) LedgerGroupHair(gutter: gutter),
    row,
  ],
  if (footer != null) LedgerNote.atTiles(footer, gutter: gutter),
];

/// A group's title in the display font, as [LedgerSection] draws it,
/// starting at [gutter], or where the rows' text starts when null.
class LedgerGroupTitle extends StatelessWidget {
  const LedgerGroupTitle(this.title, {this.note, this.gutter, super.key});

  final String title;
  final String? note;
  final double? gutter;

  @override
  Widget build(BuildContext context) {
    final start = gutter ?? ledgerTileStart(context);
    if (start == ledgerGutter) return LedgerSection(title, note: note);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, 26, start, 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium!.copyWith(
            fontFamily: BrandTokens.displayFont,
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
      ),
    );
  }
}

/// The hairline between a group's rows, from where their text starts. At
/// 0 the host keeps the group in the gutter, so the line runs on through
/// the host's margin to the screen's edge, as [LedgerHair] does.
class LedgerGroupHair extends StatelessWidget {
  const LedgerGroupHair({this.gutter, super.key});

  final double? gutter;

  @override
  Widget build(BuildContext context) {
    final start = gutter ?? ledgerTileStart(context);
    if (start == ledgerGutter) return const LedgerHair();
    final line = Divider(
      height: 1,
      thickness: 1,
      indent: start,
      color: PesaColors.of(context).border,
    );
    if (start != 0) return line;
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: 1,
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          minWidth: constraints.maxWidth + ledgerGutter,
          maxWidth: constraints.maxWidth + ledgerGutter,
          child: line,
        ),
      ),
    );
  }
}

/// A quiet paragraph in the gutter, such as a page's intro or the note
/// under a group; [lead] for a screen's opening line, a step larger and in
/// the text colour.
class LedgerNote extends StatelessWidget {
  const LedgerNote(
    this.text, {
    this.lead = false,
    this.icon,
    this.top = 14,
    this.bottom = 14,
    double this.gutter = ledgerGutter,
    super.key,
  });

  /// Under a group of tiles: starts where the tiles' text starts, or at
  /// [gutter].
  const LedgerNote.atTiles(this.text, {this.gutter, super.key})
    : lead = false,
      icon = null,
      top = 14,
      bottom = 14;

  final String text;
  final bool lead;
  final IconData? icon;
  final double top;
  final double bottom;
  final double? gutter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final start = gutter ?? ledgerTileStart(context);
    final style = lead
        ? theme.textTheme.bodyLarge!.copyWith(height: 1.45)
        : theme.textTheme.bodySmall!.copyWith(
            color: colors.textMuted,
            height: 1.5,
          );
    final words = Text(text, style: style);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(start, top, start, bottom),
      child: icon == null
          ? words
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 1, end: 10),
                  child: Icon(icon, size: 16, color: colors.textMuted),
                ),
                Expanded(child: words),
              ],
            ),
    );
  }
}

/// [child] inside the Ledger gutter: a field, a button, or a block that is
/// not a line. [LedgerPadded.tiles] also lets its tiles start at the
/// gutter, as the rows do.
class LedgerPadded extends StatelessWidget {
  const LedgerPadded(this.child, {this.top = 0, this.bottom = 0, super.key})
    : tiles = false;

  const LedgerPadded.tiles(
    this.child, {
    this.top = 0,
    this.bottom = 0,
    super.key,
  }) : tiles = true;

  final Widget child;
  final double top;
  final double bottom;
  final bool tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, bottom),
    child: tiles
        ? ListTileTheme.merge(contentPadding: EdgeInsets.zero, child: child)
        : child,
  );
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
