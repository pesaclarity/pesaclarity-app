import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/app_routes.dart';
import '../../../shared/semantic_ids.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../accounts/application/my_accounts_providers.dart';
import '../../accounts/presentation/institution_list.dart';
import '../../sms/application/scan_range_provider.dart';
import '../../sms/domain/scan_range.dart';
import '../../sms/presentation/scan_range_tile.dart';

/// Onboarding: tick the institutions whose messages the app should read.
class MyAccountsScreen extends ConsumerWidget {
  const MyAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final range = ref.watch(scanRangeProvider).value ?? ScanRange.all;
    final hasSelection =
        ref.watch(selectedInstitutionIdsProvider).value?.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titleMyAccounts,
          child: const Text('My accounts'),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: Layout.screenList(context),
          children: [
            Text(
              'Which accounts do you use?',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Tick the ones you transact with. Pesa Clarity reads messages '
              'from these senders only, right here on your phone.',
              style: theme.textTheme.bodyLarge!.copyWith(
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 16),
            const InstitutionList(control: InstitutionControl.checkbox),
            const SizedBox(height: 12),
            const ScanRangeTile(),
            const SizedBox(height: 24),
            // Merged so the id lands on the node with the enabled state.
            MergeSemantics(
              child: Semantics(
                identifier: SemanticIds.onboardingScanMessages,
                child: FilledButton(
                  onPressed: hasSelection
                      ? () => context.go(AppRoutes.onboardingScan)
                      : null,
                  child: const Text('Scan my messages'),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              hasSelection
                  ? '${scanRangeSentence(range)} You can change this any '
                        'time in Profile.'
                  : 'Tick at least one account to continue.',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
