import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/balance_visibility.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/consulting/billing/invoice_package.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../documents/application/document_providers.dart';
import '../application/package_providers.dart';
import 'invoices_screen.dart' show SaveButton;

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

/// The invoice package (mockup 14): the documents the client gets in one
/// PDF, in the person's order, each included or not; the eTIMS check
/// against the fees (evidence, never extra revenue); export and share.
class PackageScreen extends ConsumerStatefulWidget {
  const PackageScreen({required this.invoiceId, super.key});

  final int invoiceId;

  @override
  ConsumerState<PackageScreen> createState() => _PackageScreenState();
}

class _PackageScreenState extends ConsumerState<PackageScreen> {
  List<PackageRow>? _rows;
  bool _changed = false;
  bool _forClient = false;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(packageProvider(widget.invoiceId));
    final v = loaded.value;
    if (v != null && !_changed) _rows = v.rows;
    final rows = _rows;
    final muted = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: PesaColors.of(context).textMuted);
    return Scaffold(
      appBar: AppBar(title: const Text('Invoice package')),
      body: v == null || rows == null
          ? loaded.hasError
                ? ErrorView(
                    'The package could not load.',
                    onRetry: () =>
                        ref.invalidate(packageProvider(widget.invoiceId)),
                  )
                : const LoadingView()
          : ListView(
              padding: ledgerList(context),
              children: [
                LedgerPadded(Text('${v.number} · ${v.client}', style: muted)),
                LedgerSection(
                  'In the package',
                  note:
                      '${rows.where((r) => r.item.included).length} of '
                      '${rows.length}',
                ),
                for (final (i, r) in rows.indexed) ...[
                  if (i > 0) const LedgerHair(),
                  _DocRow(
                    key: Key('package-row-$i'),
                    row: r,
                    index: i,
                    last: i == rows.length - 1,
                    onMove: (to) => setState(() {
                      _changed = true;
                      _rows = [...rows]
                        ..[i] = rows[to]
                        ..[to] = rows[i];
                    }),
                    onIncluded: (on) => setState(() {
                      _changed = true;
                      _rows = [
                        for (final (j, x) in rows.indexed)
                          j == i
                              ? PackageRow(
                                  PackageItem(
                                    x.item.kind,
                                    documentId: x.item.documentId,
                                    included: on,
                                  ),
                                  x.name,
                                  x.detail,
                                )
                              : x,
                      ];
                    }),
                  ),
                ],
                const LedgerHair(),
                SwitchListTile(
                  key: const Key('package-for-client'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: ledgerGutter,
                  ),
                  value: _forClient,
                  onChanged: (on) => setState(() => _forClient = on),
                  title: const Text(
                    "Use this order for the client's next "
                    'invoices',
                  ),
                ),
                const SizedBox(height: 8),
                LedgerPadded(
                  SaveButton(
                    buttonKey: const Key('package-save'),
                    busy: false,
                    label: 'Save order',
                    onPressed: !_changed && !_forClient
                        ? null
                        : () async {
                            await ref.read(packageActionsProvider).save(
                              widget.invoiceId,
                              [for (final r in rows) r.item],
                              forClient: _forClient,
                            );
                            setState(() => _changed = false);
                          },
                  ),
                ),
                LedgerPadded(
                  top: 8,
                  OutlinedButton(
                    key: const Key('package-add'),
                    onPressed: () => showAppSheet<void>(
                      context: context,
                      builder: (_) => _AddDocumentSheet(widget.invoiceId),
                    ),
                    child: const Text('Add files, photos or receipts'),
                  ),
                ),
                const LedgerSection('eTIMS check'),
                _Etims(v),
                LedgerPadded(
                  top: 8,
                  OutlinedButton(
                    key: const Key('package-add-etims'),
                    onPressed: () => showAppSheet<void>(
                      context: context,
                      builder: (_) => _EtimsSheet(
                        invoiceId: widget.invoiceId,
                        currency: v.referenceCurrency ?? 'KES',
                      ),
                    ),
                    child: const Text('Add an eTIMS invoice'),
                  ),
                ),
                LedgerPadded(
                  top: 18,
                  FilledButton(
                    key: const Key('package-share'),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await ref
                            .read(packageActionsProvider)
                            .share(widget.invoiceId);
                      } on Object catch (e) {
                        messenger.showSnackBar(
                          SnackBar(content: Text('Could not share: $e')),
                        );
                      }
                    },
                    child: const Text('Export and share PDF'),
                  ),
                ),
              ],
            ),
    );
  }
}

class _DocRow extends StatelessWidget {
  const _DocRow({
    required this.row,
    required this.index,
    required this.last,
    required this.onMove,
    required this.onIncluded,
    super.key,
  });

  final PackageRow row;
  final int index;
  final bool last;
  final ValueChanged<int> onMove;
  final ValueChanged<bool> onIncluded;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox(width: 4),
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('package-up-$index'),
            tooltip: 'Move ${row.name} up',
            onPressed: index == 0 ? null : () => onMove(index - 1),
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            key: Key('package-down-$index'),
            tooltip: 'Move ${row.name} down',
            onPressed: last ? null : () => onMove(index + 1),
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ),
      Expanded(
        child: SwitchListTile(
          key: Key('package-include-$index'),
          contentPadding: const EdgeInsetsDirectional.only(
            start: 4,
            end: ledgerGutter,
          ),
          value: row.item.included,
          onChanged: onIncluded,
          title: Text(
            row.name,
            style: Theme.of(context).textTheme.bodyLarge!
                .copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(row.item.included ? row.detail : 'left out'),
        ),
      ),
    ],
  );
}

class _Etims extends StatelessWidget {
  const _Etims(this.v);

  final PackageView v;

  @override
  Widget build(BuildContext context) {
    final code = v.referenceCurrency ?? 'KES';
    final fees = v.feesReferenceMinor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fees != null)
          LedgerRow(title: 'Invoice fees in $code', value: _money(fees, code)),
        if (v.etims.isEmpty) ...[
          if (fees != null) const LedgerHair(),
          const LedgerRow(title: 'No eTIMS invoice attached yet.'),
        ],
        for (final e in v.etims) ...[
          const LedgerHair(),
          LedgerRow(
            key: Key('package-etims-${e.reference}'),
            title: 'eTIMS ${e.reference}',
            subtitle: switch (e.matched) {
              'professionalFees' =>
                'Matches fees. Same revenue, not counted twice.',
              'reimbursements' => 'Matches the reimbursements.',
              'total' => 'Matches the invoice total.',
              _ => 'Does not match the fees. Check the amount.',
            },
            value: _money(e.amountMinor, e.currency),
            valueColor: e.matched == 'none'
                ? Theme.of(context).colorScheme.error
                : null,
          ),
        ],
        if ((v.reimbursedReferenceMinor ?? 0) > 0)
          LedgerPadded(
            top: 8,
            Text(
              maskAmountsIf(
                AmountsHidden.of(context),
                'Reimbursement ${_money(v.reimbursedReferenceMinor!, code)} '
                'is outside the eTIMS amount.',
              ),
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: PesaColors.of(context).textMuted),
            ),
          ),
      ],
    );
  }
}

class _EtimsSheet extends ConsumerStatefulWidget {
  const _EtimsSheet({required this.invoiceId, required this.currency});

  final int invoiceId;
  final String currency;

  @override
  ConsumerState<_EtimsSheet> createState() => _EtimsSheetState();
}

class _EtimsSheetState extends ConsumerState<_EtimsSheet> {
  final _reference = TextEditingController();
  final _amount = TextEditingController();
  late CalendarDate _on = CalendarDate.local(ref.read(clockProvider)());

  @override
  void dispose() {
    _reference.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final today = CalendarDate.local(ref.read(clockProvider)());
    final minor = parseMoneyMinor(_amount.text, currency: widget.currency);
    return SheetBody(
      title: 'eTIMS invoice',
      subtitle: 'As printed on the invoice issued through eTIMS',
      children: [
        TextField(
          key: const Key('etims-reference'),
          controller: _reference,
          decoration: const InputDecoration(
            labelText: 'Invoice number on the eTIMS invoice',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        AmountField(
          key: const Key('etims-amount'),
          controller: _amount,
          label: 'Amount',
          currency: widget.currency,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        DateField(
          key: const Key('etims-on'),
          label: 'Date on it',
          value: _on,
          firstDate: today.addDays(-3650),
          lastDate: today,
          onChanged: (d) => setState(() => _on = d ?? _on),
        ),
        const SizedBox(height: 8),
        const Notice(
          'Type the number and amount exactly as issued. The app never '
          'makes up an eTIMS number, QR code or KRA authorisation.',
        ),
        const SizedBox(height: 16),
        SaveButton(
          buttonKey: const Key('etims-save'),
          busy: false,
          label: 'Attach',
          onPressed:
              _reference.text.trim().isEmpty || minor == null || minor <= 0
              ? null
              : () async {
                  await ref
                      .read(packageActionsProvider)
                      .attachEtims(
                        widget.invoiceId,
                        reference: _reference.text.trim(),
                        on: _on,
                        amountMinor: minor,
                        currency: widget.currency,
                      );
                  if (context.mounted) Navigator.of(context).pop();
                },
        ),
      ],
    );
  }
}

/// Add document (mockup 14 C): files or PDFs, or a photo or scan, kept
/// with the invoice and added to the end of the package. eTIMS invoices
/// have their own sheet, since their reference and amount are checked.
class _AddDocumentSheet extends ConsumerWidget {
  const _AddDocumentSheet(this.invoiceId);

  final int invoiceId;

  Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    Future<List<PickedDocument>> Function(DocumentPicker p) pick,
  ) async {
    final nav = Navigator.of(context);
    final picked = await pick(ref.read(documentPickerProvider));
    await ref.read(packageActionsProvider).addFiles(invoiceId, picked);
    if (nav.mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SheetBody(
    title: 'Add document',
    children: [
      ListTile(
        key: const Key('package-add-files'),
        leading: const Icon(Icons.attach_file),
        title: const Text('Files or PDF'),
        subtitle: const Text('Receipts, supplier invoices, contracts'),
        onTap: () => _add(context, ref, (p) => p.pickDocuments()),
      ),
      ListTile(
        key: const Key('package-add-photo'),
        leading: const Icon(Icons.photo_camera_outlined),
        title: const Text('Photo or scan'),
        subtitle: const Text('A paper receipt'),
        onTap: () => _add(context, ref, (p) async {
          final one = await p.takePhoto();
          return one == null ? const [] : [one];
        }),
      ),
    ],
  );
}
