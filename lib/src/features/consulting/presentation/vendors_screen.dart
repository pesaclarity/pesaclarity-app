import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_sheet_parts.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/vendor_providers.dart';
import 'more_ledger_parts.dart';

/// Vendors (doc 07 V1): the suppliers a consulting space pays, with what
/// linked expenses came to. Archived vendors stay one tap away.
class VendorsScreen extends ConsumerStatefulWidget {
  const VendorsScreen({super.key});

  @override
  ConsumerState<VendorsScreen> createState() => _VendorsState();
}

class _VendorsState extends ConsumerState<VendorsScreen> {
  var _archived = false;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(vendorListProvider(_archived));
    final archivedCount =
        ref.watch(vendorListProvider(true)).value?.length ?? 0;
    final items = loaded.value ?? const <VendorListItem>[];
    return Scaffold(
      appBar: AppBar(title: Text(_archived ? 'Archived vendors' : 'Vendors')),
      body: ListView(
        padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
        children: [
          if (loaded.hasError && !loaded.hasValue)
            MoreGutter(
              ErrorView(
                'Vendors could not load.',
                onRetry: () => ref.invalidate(vendorListProvider),
              ),
            )
          else if (!loaded.hasValue)
            const LoadingView(inList: true)
          else if (items.isEmpty)
            MoreGutter(
              EmptyNote(_archived ? 'No archived vendors.' : 'No vendors yet.'),
            )
          else
            ...hairlined([
              for (final i in items) _VendorTile(i, archived: _archived),
            ], indent: true),
          const SizedBox(height: 12),
          LedgerRow(
            key: const Key('vendors-show-archived'),
            icon: _archived
                ? Icons.storefront_outlined
                : Icons.inventory_2_outlined,
            title: _archived
                ? 'Vendors in use'
                : 'Archived vendors ($archivedCount)',
            onTap: () => setState(() => _archived = !_archived),
          ),
          if (!_archived)
            MoreGutter(
              SizedBox(
                height: Layout.minTouch,
                child: FilledButton(
                  key: const Key('vendors-new'),
                  onPressed: () => showVendorForm(context),
                  child: const Text('New vendor'),
                ),
              ),
              top: 16,
            ),
          if (!_archived && items.isNotEmpty)
            const MoreNote('A vendor is anyone the business pays.'),
        ],
      ),
    );
  }
}

class _VendorTile extends ConsumerWidget {
  const _VendorTile(this.item, {required this.archived});

  final VendorListItem item;
  final bool archived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = item.vendor;
    final spent = [
      for (final e in item.spent.entries)
        formatMoney(
          Money(e.value, currency: e.key),
          alwaysShowMinorUnits: true,
        ),
    ].join(' · ');
    final detail = [
      if (VendorKind.byName(v.kind) case final k?) k.label,
      if (spent.isNotEmpty) spent else 'No expenses linked',
    ].join(' · ');
    return LedgerRow(
      key: Key('vendor-row-${v.id}'),
      icon: Icons.storefront_outlined,
      title: v.name,
      subtitle: detail,
      trailing: archived
          ? TextButton(
              key: Key('vendor-restore-${v.id}'),
              onPressed: () => archiveVendor(ref, v.id, restore: true),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('Restore'),
            )
          : null,
      onTap: archived ? null : () => showVendorForm(context, vendor: v),
    );
  }
}

/// New vendor, or the details of [vendor]. Returns the saved id.
Future<int?> showVendorForm(BuildContext context, {VendorRow? vendor}) =>
    showAppSheet<int>(
      context: context,
      builder: (_) => _VendorForm(vendor: vendor),
    );

class _VendorForm extends ConsumerStatefulWidget {
  const _VendorForm({this.vendor});

  final VendorRow? vendor;

  @override
  ConsumerState<_VendorForm> createState() => _VendorFormState();
}

class _VendorFormState extends ConsumerState<_VendorForm> {
  late final _name = TextEditingController(text: widget.vendor?.name);
  late final _pin = TextEditingController(text: widget.vendor?.kraPin);
  late final _email = TextEditingController(text: widget.vendor?.email);
  late final _website = TextEditingController(text: widget.vendor?.website);
  late final _currency = TextEditingController(
    text: widget.vendor?.defaultCurrency,
  );
  late var _kind = VendorKind.byName(widget.vendor?.kind);
  String? _error;
  var _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _pin, _email, _website, _currency]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await saveVendor(
        ref,
        VendorDetails(
          name: _name.text,
          kind: _kind,
          kraPin: _pin.text,
          email: _email.text,
          website: _website.text,
          currency: _currency.text,
          phone: widget.vendor?.phone,
          notes: widget.vendor?.notes,
        ),
        id: widget.vendor?.id,
      );
      if (mounted) Navigator.of(context).pop(id);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } on ArgumentError catch (e) {
      setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _archive() async {
    await archiveVendor(ref, widget.vendor!.id);
    if (mounted) Navigator.of(context).pop(widget.vendor!.id);
  }

  @override
  Widget build(BuildContext context) {
    return SheetBody(
      title: widget.vendor == null ? 'New vendor' : 'Vendor',
      children: [
        SheetTextField('vendor-form', 'name', 'Name', _name),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final k in VendorKind.values)
              ChoiceChip(
                key: Key('vendor-form-kind-${k.name}'),
                label: Text(k.label),
                selected: _kind == k,
                onSelected: (on) => setState(() => _kind = on ? k : null),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SheetTextField('vendor-form', 'pin', 'KRA PIN (optional)', _pin),
        SheetTextField(
          'vendor-form',
          'email',
          'Email',
          _email,
          type: TextInputType.emailAddress,
        ),
        SheetTextField(
          'vendor-form',
          'website',
          'Website',
          _website,
          type: TextInputType.url,
        ),
        SheetTextField('vendor-form', 'currency', 'Currency', _currency),
        SheetSaveFooter(
          prefix: 'vendor-form',
          label: 'Save vendor',
          error: _error,
          onSave: _saving ? null : _save,
        ),
        if (widget.vendor != null)
          SizedBox(
            height: Layout.minTouch,
            child: TextButton(
              key: const Key('vendor-form-archive'),
              onPressed: _saving ? null : _archive,
              child: const Text('Archive'),
            ),
          ),
      ],
    );
  }
}
