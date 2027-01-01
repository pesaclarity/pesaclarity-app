import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../payees/presentation/transaction_sheet.dart';
import '../application/review_providers.dart';
import '../application/skip_providers.dart';
import 'message_rules_screen.dart';
import 'sort_from_widgets.dart';

/// Profile › Review settings: what was skipped, to sort later, and the message
/// rules.
class SortingScreen extends ConsumerWidget {
  const SortingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skipped = ref.watch(skippedItemsProvider).value ?? const [];
    final rules = ref.watch(messageRulesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Review settings')),
      body: ListView(
        padding: ledgerList(context, top: 0).copyWith(top: 8),
        children: [
          const SortFromSettings(),
          const LedgerHair(),
          LedgerRow(
            key: const Key('sorting-skipped'),
            title: 'Deferred items',
            subtitle: 'In your totals and Activity, not asked about',
            value: '${skipped.length}',
            onTap: () => context.push(AppRoutes.skipped),
          ),
          const LedgerHair(),
          LedgerRow(
            key: const Key('sorting-rules'),
            title: RuleText.tile,
            subtitle: RuleText.tileNote,
            value: '${rules.length}',
            onTap: () => context.push(AppRoutes.messageRules),
          ),
        ],
      ),
    );
  }
}

/// Everything skipped, newest first. Tapping one brings it back and opens
/// it to sort.
class SkippedScreen extends ConsumerWidget {
  const SkippedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skipped = ref.watch(skippedItemsProvider).value ?? const [];
    final colors = PesaColors.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final todays = [
      for (final s in skipped)
        if (CalendarDate.local(s.skippedAt) == today) s,
    ];
    final earlier = [
      for (final s in skipped)
        if (CalendarDate.local(s.skippedAt) != today) s,
    ];

    Future<void> open(SkippedItem s) async {
      await unskipItems(ref, [s.key]);
      if (!context.mounted) return;
      final (kind, id) = switch (s.key.split(':')) {
        [final k, final v] => (k, int.tryParse(v)),
        _ => ('', null),
      };
      if (kind == 'transaction' && id != null) {
        await showTransactionSheet(context, id);
      } else if (kind == 'message' && id != null) {
        await context.push(AppRoutes.reviewMessage(id));
      } else {
        showNote(context, '${s.title} is back in Review centre.');
      }
    }

    Widget row(SkippedItem s) => ListTile(
      key: Key('skipped-${s.key}'),
      title: Text(s.title),
      subtitle: Text(
        [
          shortDate(CalendarDate.local(s.skippedAt)),
          s.detail,
        ].where((p) => p.isNotEmpty).join(' · '),
      ),
      trailing: Icon(Icons.chevron_right, color: colors.textMuted),
      onTap: () => open(s),
    );

    return Scaffold(
      appBar: AppBar(title: Text('Deferred items (${skipped.length})')),
      body: LedgerPageList(
        children: [
          const LedgerNote(
            'In your totals and in Activity. Tap one to sort it; it leaves '
            'this list.',
          ),
          if (skipped.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
              child: EmptyNote('Nothing skipped.'),
            ),
          if (todays.isNotEmpty)
            ...ledgerGroup(title: 'Skipped today', [
              for (final s in todays) row(s),
            ]),
          if (earlier.isNotEmpty)
            ...ledgerGroup(title: 'Earlier', [for (final s in earlier) row(s)]),
        ],
      ),
    );
  }
}
