import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/documents/document_settings.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../documents/application/document_providers.dart';
import '../../invoices/presentation/invoice_look_screen.dart';

/// The invoice template (mockup 15): the look (mockup 26), identity,
/// payment instructions and terms, and the timesheet layout, set once for
/// every invoice. Identity, logo, KRA PIN and payment details are the
/// business's document settings, edited where they already live.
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
          : LedgerPageList(
              children: [
                ...ledgerGroup(title: 'Appearance', [
                  ListTile(
                    key: const Key('template-look'),
                    title: const Text('Invoice appearance'),
                    subtitle: Text(
                      '${s.invoiceLayout.label} · ${s.invoiceColour.label}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.invoiceLook),
                  ),
                ]),
                ...ledgerGroup(title: 'Supplier', [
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
                    title: const Text('Logo and details'),
                    subtitle: const Text('Edit in Receipts and invoices'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.documentSettings),
                  ),
                ]),
                ...ledgerGroup(title: 'Payment instructions', [
                  ListTile(
                    title: const Text('Bank transfer'),
                    subtitle: Text(s.bank ?? 'Not set'),
                  ),
                  ListTile(
                    title: const Text('M-Pesa'),
                    subtitle: Text(s.till ?? 'Not set'),
                  ),
                ]),
                const LedgerSection('Terms'),
                _Gutter(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('template-due'),
                        controller: _due,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Days to pay',
                        ),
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
                            invoiceNote: () =>
                                v.trim().isEmpty ? null : v.trim(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const LedgerSection('Attached timesheet'),
                _Gutter(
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
                ),
                ...ledgerGroup([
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
                ]),
                const LedgerNote(
                  'Detailed: one row per entry with hours. Summary: one row '
                  'per project.',
                ),
                _Gutter(
                  OutlinedButton.icon(
                    key: const Key('template-preview'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const InvoicePreviewScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Preview on A4'),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Content kept in the gutter.
class _Gutter extends StatelessWidget {
  const _Gutter(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
    child: child,
  );
}
