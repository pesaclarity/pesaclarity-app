import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/on_hand.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../accounts/application/account_actions.dart';
import '../../balances/presentation/balance_text.dart';
import '../../currency/application/currency_controller.dart';
import '../../currency/presentation/base_currency_screen.dart';

/// Safe to spend while On hand leaves accounts out for want of an
/// exchange rate (D-30): no figure, the accounts named, and the two ways
/// on: add the rate, or leave the account out of On hand on purpose.
class SafeWithheldCard extends ConsumerWidget {
  const SafeWithheldCard({required this.withoutRate, super.key});

  /// The accounts left out, in On hand's order; never empty.
  final List<LeftOutAccount> withoutRate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = withoutRate.first;
    final settings = ref.watch(currencyControllerProvider).value;
    return HeroFigureCard(
      key: const Key('home-safe'),
      label: 'Safe to spend today',
      figure: BalanceText.notShown,
      caption: BalanceText.needsRateFor([for (final a in withoutRate) a.name]),
      showEye: false,
      footer: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          FilledButton(
            key: const Key('home-safe-add-rate'),
            onPressed: settings == null || first.currency.isEmpty
                ? null
                : () => showOwnRateDialog(
                    context,
                    settings,
                    currency: first.currency,
                  ),
            child: const Text(BalanceText.addRate),
          ),
          // The account's own "Counts in On hand" setting, turned off.
          OutlinedButton(
            key: const Key('home-safe-leave-out'),
            onPressed: () => saveAccount(
              ref,
              first.id,
              countsOnHand: false,
              setCountsOnHand: true,
            ),
            child: Text(BalanceText.leaveOut(first.name)),
          ),
        ],
      ),
    );
  }
}
