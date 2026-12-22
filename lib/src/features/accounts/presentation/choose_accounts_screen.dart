import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../savings/presentation/savings_accounts_card.dart';
import '../../sms/presentation/read_again_card.dart';
import '../../sms/presentation/scan_range_tile.dart';
import '../application/my_accounts_providers.dart';
import 'institution_list.dart';

/// My accounts › Add or remove accounts: switch institutions on or off at
/// any time.
class ChooseAccountsScreen extends ConsumerWidget {
  const ChooseAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noneOn = ref.watch(selectedInstitutionIdsProvider).value?.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titleChooseAccounts,
          child: const Text('Add or remove accounts'),
        ),
      ),
      // Ledger: each account a line with its switch; the rest keeps the
      // gutter.
      body: LedgerPageList(
        children: [
          const LedgerNote(
            'Pesa Clarity reads messages only from the accounts switched on '
            'here, and only on this phone.',
            top: 0,
          ),
          const LedgerSection('Accounts'),
          const InstitutionList(
            control: InstitutionControl.toggle,
            ledger: true,
          ),
          // A savings app, such as Chumz, can be added here, also after
          // "It's not mine".
          const LedgerPadded.tiles(SavingsAddCard(), top: 8),
          const LedgerPadded.tiles(ScanRangeTile(), top: 12),
          const LedgerPadded.tiles(ReadAgainCard(), top: 12),
          if (noneOn ?? false)
            const LedgerNote(
              'All accounts are off, so no messages are read.',
              top: 12,
            ),
        ],
      ),
    );
  }
}
