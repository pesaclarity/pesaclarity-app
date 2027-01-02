import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/debts/what_you_owe.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/application/debts_overview_provider.dart';

/// Words of the Health card's "Outstanding debt" row and sheet (L-5).
abstract final class HealthOwedText {
  static const title = 'Outstanding debt';
  static const notScored = 'Not in the score';
  static const why =
      'Borrow scores what you repay against income, and days on Fuliza. '
      'The same figure shows in Debts and Goals.';
  static const openDebts = 'Open Debts';

  static String leftOut(Set<String> currencies) {
    final names = (currencies.toList()..sort()).join(', ');
    return 'Left out: $names debts, no rate for them.';
  }

  static String kind(OwedKind kind) => switch (kind) {
    OwedKind.debt => 'In Debts',
    OwedKind.fuliza => 'On M-Pesa',
    OwedKind.borrowed => 'Not linked to a debt yet',
  };
}

/// What you owe on the Health card, below the pillars (Phase 2, L-5): the
/// figure Debts and Goals show, beside the score and never in it. Hidden
/// while it reads, when it cannot be read, and when nothing is owed.
class HealthOwedRow extends ConsumerWidget {
  const HealthOwedRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owed = ref.watch(whatYouOweProvider).value;
    if (owed == null || (owed.totalMinor == 0 && owed.isComplete)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final amount = Text(
      shownMoney(context, owed.totalMinor, withCurrency: true),
      style: theme.textTheme.titleSmall,
    );
    // At large text the amount goes under the title, so neither is broken.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: MergeSemantics(
        child: InkWell(
          key: const Key('health-owed'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => showAppSheet<void>(
            context: context,
            builder: (_) => HealthOwedSheet(owed: owed),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        HealthOwedText.title,
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        HealthOwedText.notScored,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      if (stacked) amount,
                    ],
                  ),
                ),
                if (!stacked) amount,
                Icon(Icons.chevron_right, color: colors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What you owe, line by line, as Debts adds it up, and why it is not in
/// the score (L-5).
class HealthOwedSheet extends StatelessWidget {
  const HealthOwedSheet({required this.owed, super.key});

  final WhatYouOwe owed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    return SheetBody(
      title: HealthOwedText.title,
      subtitle: shownMoney(context, owed.totalMinor, withCurrency: true),
      children: [
        for (final (i, line) in owed.lines.where((l) => l.minor != 0).indexed)
          ListTile(
            key: Key('health-owed-line-$i'),
            contentPadding: EdgeInsets.zero,
            title: Text(line.name),
            subtitle: Text(HealthOwedText.kind(line.kind)),
            trailing: Text(
              shownMoney(context, line.minor),
              style: theme.textTheme.titleSmall,
            ),
          ),
        if (!owed.isComplete) ...[
          const SizedBox(height: 4),
          Text(
            HealthOwedText.leftOut(owed.leftOutCurrencies),
            key: const Key('health-owed-left-out'),
            style: muted,
          ),
        ],
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.selected,
            borderRadius: BorderRadius.circular(Layout.panelRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Layout.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  HealthOwedText.notScored,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(HealthOwedText.why, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          key: const Key('health-owed-debts'),
          onPressed: () {
            Navigator.pop(context);
            context.go(AppRoutes.debts);
          },
          child: const Text(HealthOwedText.openDebts),
        ),
      ],
    );
  }
}
