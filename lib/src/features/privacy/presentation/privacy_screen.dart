import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/privacy/consent.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_block.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../theme/pesa_colors.dart';
import '../../app_status/application/update_check_choice.dart';
import '../application/consent_controller.dart';
import '../application/policy_providers.dart';
import 'privacy_choices_card.dart';
import 'privacy_widgets.dart';

/// Privacy, under Settings: promises, consent choices and the documents,
/// as Ledger groups.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(consentControllerProvider).value;
    final policy = ref.watch(privacyPolicyProvider).value;
    // The ADR 0024 choices come with policy 2.4, once it is agreed.
    final reporting = ref.watch(agreedToReportingPolicyProvider).value ?? false;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titlePrivacy,
          child: const Text('Privacy'),
        ),
      ),
      // Ledger lines run to the edges; rows keep the gutter themselves.
      body: ListTileTheme.merge(
        contentPadding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
        child: ListView(
          padding: ledgerScreenList(context).copyWith(top: 8),
          children: [
            const LedgerSection('In plain words'),
            PrivacyPromisesCard(counts: reporting),
            const LedgerSection('Your choices'),
            if (reporting)
              const PrivacyChoicesCard()
            else
              ConsentSwitchesCard(
                kinds: ConsentKind.values,
                lined: true,
                values: record == null
                    ? null
                    : {
                        for (final k in ConsentKind.values)
                          k: record.valueOf(k),
                      },
                onChanged: (kind, value) => ref
                    .read(consentControllerProvider.notifier)
                    .setChoice(kind, value),
              ),
            ...ledgerBlock('Documents', [
              ListTile(
                leading: const RowIcon(Icons.description_outlined),
                title: const Text('Read the full privacy policy'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(AppRoutes.privacyPolicy),
              ),
              ListTile(
                leading: const RowIcon(Icons.article_outlined),
                title: const Text('Read the terms'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(AppRoutes.terms),
              ),
              ListTile(
                leading: const RowIcon(Icons.mail_outline),
                title: const Text('Email me a copy'),
                enabled: policy != null,
                onTap: () => emailPolicyCopy(context, ref),
              ),
            ]),
            if (policy != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ledgerGutter,
                  16,
                  ledgerGutter,
                  0,
                ),
                child: Text(
                  policy.versionLine,
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: PesaColors.of(context).textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
