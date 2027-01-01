import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/spaces/line_routing.dart';
import '../../../domain/spaces/space.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../application/spaces_providers.dart';
import 'money_markers_card.dart';

/// Adds a space, such as a business, with its own encrypted data.
class AddSpaceScreen extends ConsumerStatefulWidget {
  const AddSpaceScreen({super.key});

  @override
  ConsumerState<AddSpaceScreen> createState() => _AddSpaceScreenState();
}

class _AddSpaceScreenState extends ConsumerState<AddSpaceScreen> {
  final _name = TextEditingController();
  var _kind = SpaceKind.business;
  var _saving = false;
  var _tills = <String>[];
  var _paybills = <String>[];
  var _pochi = false;
  var _defaults = true;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final business = _kind == SpaceKind.business;
    await ref
        .read(spacesProvider.notifier)
        .add(
          _name.text,
          _kind,
          tills: business ? _tills : const [],
          paybills: business ? _paybills : const [],
          pochi: business && _pochi,
          customCategories: !_defaults,
        );
    // The new space reads no messages until its accounts are picked. A
    // business then says what it sells and starts its records (underneath).
    router.go(AppRoutes.home);
    if (_kind == SpaceKind.business) {
      unawaited(router.push(AppRoutes.whatYouSell));
    }
    unawaited(router.push(AppRoutes.chooseAccounts));
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = _name.text.trim().isNotEmpty && !_saving;
    Widget gutter(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: child,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Create space')),
      body: SafeArea(
        child: LedgerPageList(
          lazy: false,
          children: [
            gutter(
              LabeledField(
                label: 'Name',
                child: TextField(
                  key: const Key('space-name'),
                  controller: _name,
                  autofocus: true,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Vegetable stall',
                  ),
                ),
              ),
            ),
            const LedgerSection('Kind'),
            RadioGroup<SpaceKind>(
              groupValue: _kind,
              onChanged: (v) => setState(() => _kind = v ?? _kind),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: ledgerGroup([
                  for (final kind in SpaceKind.values)
                    RadioListTile<SpaceKind>(
                      key: Key('space-kind-${kind.name}'),
                      value: kind,
                      title: Text(kind.label),
                      subtitle: Text(kind.hint),
                    ),
                ]),
              ),
            ),
            const LedgerSection('Categories'),
            SwitchListTile.adaptive(
              key: const Key('space-default-categories'),
              title: const Text('Default categories'),
              subtitle: Text(
                _defaults
                    ? 'Start with the usual categories for this kind'
                    : 'Custom: start with system categories only',
              ),
              value: _defaults,
              onChanged: (v) => setState(() => _defaults = v),
            ),
            const LedgerSection('Which money goes here?'),
            if (_kind == SpaceKind.business) ...[
              const SizedBox(height: 4),
              gutter(
                MoneyMarkersCard(
                  tills: _tills,
                  paybills: _paybills,
                  pochi: _pochi,
                  onAdd: (kind, number) => setState(() {
                    if (kind == ChannelKind.paybill) {
                      _paybills = [..._paybills, number];
                    } else {
                      _tills = [..._tills, number];
                    }
                  }),
                  onRemove: (kind, number) => setState(() {
                    _paybills = [
                      ..._paybills.where(
                        (p) => kind == ChannelKind.till || p != number,
                      ),
                    ];
                    _tills = [
                      ..._tills.where(
                        (t) => kind == ChannelKind.paybill || t != number,
                      ),
                    ];
                  }),
                  onPochi: (pochi) => setState(() => _pochi = pochi),
                  accounts: const ListTile(
                    title: Text('Accounts'),
                    subtitle: Text(
                      'Such as a business bank account. Chosen next.',
                    ),
                  ),
                ),
              ),
              const LedgerNote(
                'Everything else on this line stays in Personal. You can '
                'still move a transaction by hand.',
              ),
            ] else
              const LedgerNote(
                'Next, choose the accounts this space reads, such as a bank '
                'used only for it. Any transaction can also be moved here by '
                'hand.',
              ),
            LedgerActions(
              top: 8,
              children: [
                FilledButton(
                  key: const Key('space-add'),
                  onPressed: canAdd ? _add : null,
                  child: const Text('Create space'),
                ),
              ],
            ),
            const LedgerNote(
              'It gets its own encrypted data and plan on this phone.',
            ),
          ],
        ),
      ),
    );
  }
}
