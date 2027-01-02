import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../core/export/pdf_palette.dart';
import '../../../domain/documents/document_settings.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../documents/application/document_providers.dart';
import '../application/invoice_look.dart';

/// The colour an invoice is drawn in, for the screen.
Color invoiceColour(InvoiceColour c) =>
    Color(PdfPalette.invoiceAccent(c).toInt());

/// Mockup 26: the invoice's layout and colour, chosen once for every
/// invoice, with the invoice drawn as it will be shared.
class InvoiceLookScreen extends ConsumerWidget {
  const InvoiceLookScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(documentSettingsProvider);
    final s = loaded.value;
    void save(DocumentSettings next) =>
        ref.read(documentSettingsProvider.notifier).save(next);
    return Scaffold(
      appBar: AppBar(title: const Text('Invoice appearance')),
      body: s == null
          ? loaded.hasError
                ? ErrorView(
                    'The look could not load.',
                    onRetry: () => ref.invalidate(documentSettingsProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                const _PreviewCard(),
                const SectionTitle('Layout'),
                Row(
                  children: [
                    for (final l in InvoiceLayout.values) ...[
                      if (l.index > 0) const SizedBox(width: 10),
                      Expanded(
                        child: _LayoutTile(
                          layout: l,
                          colour: invoiceColour(s.invoiceColour),
                          selected: s.invoiceLayout == l,
                          onTap: () => save(s.copyWith(invoiceLayout: l)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SectionTitle('Colour'),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2.2,
                  children: [
                    for (final c in InvoiceColour.values)
                      _ColourTile(
                        colour: c,
                        selected: s.invoiceColour == c,
                        onTap: () => save(s.copyWith(invoiceColour: c)),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  key: const Key('look-preview'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const InvoicePreviewScreen(),
                    ),
                  ),
                  child: const Text('Preview on A4'),
                ),
              ],
            ),
    );
  }
}

/// The first page of the invoice in the current look; it redraws as a
/// layout or colour is tapped.
class _PreviewCard extends ConsumerWidget {
  const _PreviewCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pdf = ref.watch(invoicePreviewProvider).value?.pdf;
    return Card(
      child: SizedBox(
        height: 300,
        child: Semantics(
          label: 'Preview of your invoice',
          image: true,
          child: ExcludeSemantics(
            child: pdf == null
                ? const LoadingView()
                : PdfPreview(
                    key: const Key('look-card-pdf'),
                    build: (_) async => pdf,
                    pages: const [0],
                    useActions: false,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    scrollViewDecoration: const BoxDecoration(),
                    pdfPreviewPageDecoration: const BoxDecoration(),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A layout as a small drawing of its page, with its name.
class _LayoutTile extends StatelessWidget {
  const _LayoutTile({
    required this.layout,
    required this.colour,
    required this.selected,
    required this.onTap,
  });

  final InvoiceLayout layout;
  final Color colour;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Choice(
      label: layout.label,
      tileKey: Key('look-layout-${layout.name}'),
      selected: selected,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 0.8,
              child: _PageDrawing(layout: layout, colour: colour),
            ),
            const SizedBox(height: 8),
            // One word, never broken across lines at large text.
            FittedBox(fit: BoxFit.scaleDown, child: Text(layout.label)),
          ],
        ),
      ),
    );
  }
}

/// A page in a layout, drawn in blocks: where the colour goes and where
/// the text sits. Paper is light in both themes, as in print.
class _PageDrawing extends StatelessWidget {
  const _PageDrawing({required this.layout, required this.colour});

  final InvoiceLayout layout;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final paper = Color(PdfPalette.light.onAccent.toInt());
    final ink = Color(PdfPalette.light.text.toInt());
    final grey = Color(PdfPalette.light.line.toInt());
    Widget bar(double width, {Color? colour, double height = 3}) => Container(
      width: width,
      height: height,
      margin: const EdgeInsets.only(bottom: 4),
      color: colour ?? grey,
    );
    final lines = [
      for (final w in [44.0, 36.0, 44.0, 28.0]) bar(w),
    ];
    final top = switch (layout) {
      InvoiceLayout.classic => [
        Container(height: 3, color: colour),
        const SizedBox(height: 6),
        Row(
          children: [
            Container(width: 10, height: 10, color: colour),
            const Spacer(),
            bar(16, colour: ink),
          ],
        ),
      ],
      InvoiceLayout.bold => [
        Container(
          height: 18,
          color: colour,
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(width: 10, height: 10, color: paper),
              const Spacer(),
              Container(width: 14, height: 3, color: paper),
            ],
          ),
        ),
      ],
      InvoiceLayout.minimal => [
        const SizedBox(height: 6),
        bar(20, colour: colour, height: 5),
        const SizedBox(height: 2),
        Container(height: 1, color: ink),
      ],
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: grey),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: layout == InvoiceLayout.bold ? 0 : 6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...top,
            const SizedBox(height: 8),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: layout == InvoiceLayout.bold ? 6 : 0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...lines,
                  Align(
                    alignment: Alignment.centerRight,
                    child: bar(
                      22,
                      colour: layout == InvoiceLayout.classic ? ink : colour,
                      height: 4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A colour with its name; a tick on the chosen one.
class _ColourTile extends StatelessWidget {
  const _ColourTile({
    required this.colour,
    required this.selected,
    required this.onTap,
  });

  final InvoiceColour colour;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paper = Color(PdfPalette.light.onAccent.toInt());
    return _Choice(
      label: colour.label,
      tileKey: Key('look-colour-${colour.name}'),
      selected: selected,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Layout.minTouch),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: invoiceColour(colour),
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.outline),
                ),
                child: selected
                    ? Icon(Icons.check, size: 14, color: paper)
                    : null,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(colour.label, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A choice tile: outlined, with a heavier outline when chosen, read as a
/// button that says whether it is chosen.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.tileKey,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final Key tileKey;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          key: tileKey,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }
}

/// The latest issued invoice, or before the first one a sample, drawn on
/// A4 pages as it will be shared (mockups 15 and 26).
class InvoicePreviewScreen extends ConsumerWidget {
  const InvoicePreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(invoicePreviewProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('A4 preview')),
      body: switch (loaded) {
        AsyncData(value: final p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (p.sample)
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  Layout.gutter,
                  8,
                  Layout.gutter,
                  0,
                ),
                child: Card(
                  key: Key('preview-sample'),
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Chip(
                          label: Text('Sample'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text('Client and amounts are made up.'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              child: PdfPreview(
                key: const Key('template-pdf'),
                build: (_) async => p.pdf,
                useActions: false,
                canChangeOrientation: false,
                canChangePageFormat: false,
                canDebug: false,
              ),
            ),
          ],
        ),
        AsyncError() => ErrorView(
          'The preview could not be drawn.',
          onRetry: () => ref.invalidate(invoicePreviewProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}
