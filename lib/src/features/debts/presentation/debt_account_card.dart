import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/debts/debt.dart';
import '../../../domain/enums.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/debt_accounts.dart';

/// What "Which account is this on?" says (Phase 1, NW-2, NW-3).
abstract final class DebtAccountText {
  static const title = 'Which account is this on?';
  static String line(String lender, String amount, DebtType type) =>
      type == DebtType.fuliza
      ? '$lender · $amount · more than one M-Pesa line owes Fuliza'
      : '$lender · $amount · more than one account is overdrawn';
  static const another = 'Another account';
  static const linked = 'Counted once, through the account';
  static const own = 'Kept as a debt of its own';
}

/// A Fuliza or overdraft debt that could be on more than one account. Until
/// answered it counts beside the accounts; once linked, through its
/// account only. Never chosen by amount.
class DebtAccountCard extends StatelessWidget {
  const DebtAccountCard({
    required this.debt,
    required this.accounts,
    super.key,
  });

  final Debt debt;
  final List<({int id, String name})> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    void note(String words) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words)));
    Widget answer(Key key, String label, Future<void> Function() onPressed) =>
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: key,
              onPressed: onPressed,
              child: Text(label),
            ),
          ),
        );
    return Card(
      key: Key('debt-account-${debt.id}'),
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(DebtAccountText.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              DebtAccountText.line(
                debt.lender,
                shownMoney(context, debt.balanceMinor, withCurrency: true),
                debt.type,
              ),
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            for (final a in accounts)
              answer(Key('debt-account-${debt.id}-${a.id}'), a.name, () async {
                await debtIsOnAccount(container, debt.id, a.id);
                note(DebtAccountText.linked);
              }),
            answer(
              Key('debt-account-${debt.id}-none'),
              DebtAccountText.another,
              () async {
                await debtOnNoListedAccount(container, debt.id);
                note(DebtAccountText.own);
              },
            ),
          ],
        ),
      ),
    );
  }
}
