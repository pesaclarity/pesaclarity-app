import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../domain/documents/document_settings.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../documents/application/document_providers.dart';
import '../application/package_providers.dart';

/// The invoice template (mockup 15): identity, payment instructions and
/// terms, and the timesheet layout, set once for every invoice. Identity,
/// logo, KRA PIN and payment details are the business's document
/// settings, edited where they already live.
class InvoiceTemplateScreen extends ConsumerStatefulWidget {
  const InvoiceTemplateScreen({super.key});

  @override
  ConsumerState<InvoiceTemplateScreen> createState() =>
      _InvoiceTemplateScreenState();
}

class _InvoiceTemplateScreenState extends ConsumerState<InvoiceTemplateScreen> {
  final _due = TextEditingController();
  final _note = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    _due.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(DocumentSettings next) =>
      ref.read(documentSettingsProvider.notifier).save(next);

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(documentSettingsProvider);
    final s = loaded.value;
    if (s != null && !_filled) {
      _filled = true;
      _due.text = '${s.dueDays}';
      _note.text = s.invoiceNote ?? '';
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Invoice template')),
      body: s == null
          ? loaded.hasError
                ? ErrorView(
                    'The template could not load.',
                    onRetry: () => ref.invalidate(documentSettingsProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                const SectionTitle('Supplier'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: const Text('Business name'),
                        subtitle: Text(s.business ?? 'Your space name'),
                      ),
                      ListTile(
                        title: const Text('KRA PIN'),
                        subtitle: Text(
                          s.kraPin == null
                              ? 'Not set'
                              : '${s.kraPin}'
                                    '${s.showKraPin ? '' : ' · not shown'}',
                        ),
                      ),
                      ListTile(
                        key: const Key('template-identity'),
                        title: const Text('Logo, colour and details'),
                        subtitle: const Text('Edit in Receipts and invoices'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(AppRoutes.documentSettings),
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Payment instructions'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        title: const Text('Bank transfer'),
                        subtitle: Text(s.bank ?? 'Not set'),
                      ),
                      ListTile(
                        title: const Text('M-Pesa'),
                        subtitle: Text(s.till ?? 'Not set'),
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Terms'),
                TextField(
                  key: const Key('template-due'),
                  controller: _due,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Days to pay'),
                  onChanged: (v) {
                    final n = int.tryParse(v);
                    if (n != null && n >= 1 && n <= 365) {
                      _save(s.copyWith(dueDays: n));
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('template-note'),
                  controller: _note,
                  decoration: const InputDecoration(
                    labelText: 'Invoice note',
                    hintText: 'Export of service',
                  ),
                  onChanged: (v) => _save(
                    s.copyWith(
                      invoiceNote: () => v.trim().isEmpty ? null : v.trim(),
                    ),
                  ),
                ),
                const SectionTitle('Attached timesheet'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (summary, label) in [
                      (true, 'Summary'),
                      (false, 'Detailed'),
                    ])
                      ChoiceChip(
                        key: Key('template-layout-$label'),
                        label: Text(label),
                        selected: s.timesheetSummary == summary,
                        onSelected: (_) =>
                            _save(s.copyWith(timesheetSummary: summary)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Detailed: one row per entry with hours. Summary: one row '
                  'per project.',
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        key: const Key('template-repeat'),
                        value: s.repeatHeader,
                        onChanged: (on) => _save(s.copyWith(repeatHeader: on)),
                        title: const Text('Repeat table header'),
                        subtitle: const Text('on every page'),
                      ),
                      const ListTile(
                        title: Text('Page footer'),
                        subtitle: Text('"Page n of N", on every page'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const Key('template-preview'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TemplatePreviewScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Preview on A4'),
                ),
              ],
            ),
    );
  }
}

/// The latest issued invoice drawn with this template on A4 pages, as it
/// will be shared (mockup 15 preview).
class TemplatePreviewScreen extends ConsumerWidget {
  const TemplatePreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(templatePreviewProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('A4 preview')),
      body: switch (loaded) {
        AsyncData(value: final pdf?) => PdfPreview(
          key: const Key('template-pdf'),
          build: (_) async => pdf,
          useActions: false,
          canChangeOrientation: false,
          canChangePageFormat: false,
          canDebug: false,
        ),
        AsyncData() => const Padding(
          padding: EdgeInsets.all(Layout.gutter),
          child: EmptyNote('Issue an invoice to preview it on A4.'),
        ),
        AsyncError() => ErrorView(
          'The preview could not be drawn.',
          onRetry: () => ref.invalidate(templatePreviewProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}
