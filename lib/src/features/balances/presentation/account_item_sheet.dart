import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/account_item.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/presentation/debts_screen.dart' show monthLabel;
import '../application/account_items.dart';
import 'balance_text.dart';

/// What an account's open item says (audit SS-1).
abstract final class AccountItemText {
  static String toExplain(String amount) => '$amount to explain';
  static String sortRow(String account, String amount) =>
      '$account: $amount to explain';
  static const sortDetail = 'Your opening differs from the statement';
  static String title(String account, String day) => '$account on $day';
  static const why = 'The statement starts earlier than the opening you typed.';
  static String youSaid(String day) => 'You said, $day';
  static const statementRight = 'The statement is right';
  static const findMissing = "Find what's missing";
  static const leaveOpen = 'Leave it open';
  static const effect =
      'The statement is right: your typed figure stays in the history, '
      'marked corrected. Balances already follow the statement.';
}

String _day(DateTime at) {
  final d = CalendarDate.local(at);
  return '${d.day} ${monthLabel(d.yearMonth).split(' ').first}';
}

String _money(BuildContext context, AccountItem item, int minor) =>
    shownMoney(context, minor, currency: item.currency, withCurrency: true);

/// "KES 2,000 to explain" on an account's row in Balances, one per open
/// item, opening [AccountItemSheet].
class AccountItemButtons extends ConsumerWidget {
  const AccountItemButtons(this.accountId, {super.key});

  final int accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [
      for (final i
          in ref.watch(accountItemsProvider).value ?? const <AccountItem>[])
        if (i.accountId == accountId) i,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      children: [
        for (final item in items)
          TextButton(
            key: Key('account-item-${item.id}'),
            onPressed: () => showAccountItemSheet(context, item),
            child: Text(
              AccountItemText.toExplain(
                _money(context, item, item.amountMinor.abs()),
              ),
            ),
          ),
      ],
    );
  }
}

/// One card per open account item, in Things to sort.
class AccountItemCards extends ConsumerWidget {
  const AccountItemCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items =
        ref.watch(accountItemsProvider).value ?? const <AccountItem>[];
    return Column(
      children: [
        for (final item in items)
          Card(
            child: ListTile(
              key: Key('sort-account-item-${item.id}'),
              title: Text(
                AccountItemText.sortRow(
                  item.accountName,
                  _money(context, item, item.amountMinor.abs()),
                ),
              ),
              subtitle: const Text(AccountItemText.sortDetail),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showAccountItemSheet(context, item),
            ),
          ),
      ],
    );
  }
}

Future<void> showAccountItemSheet(BuildContext context, AccountItem item) =>
    showAppSheet<void>(
      context: context,
      builder: (_) => AccountItemSheet(item: item),
    );

class AccountItemSheet extends ConsumerWidget {
  const AccountItemSheet({required this.item, super.key});

  final AccountItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final figure = AppTypography.rowAmount(theme.colorScheme.onSurface);
    final day = _day(item.at);
    Widget row(String label, String? detail, int minor, {bool bold = false}) =>
        ListTile(
          title: Text(
            label,
            style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
          ),
          subtitle: detail == null ? null : Text(detail),
          trailing: Text(_money(context, item, minor), style: figure),
        );
    return SheetBody(
      title: AccountItemText.title(item.accountName, day),
      subtitle: AccountItemText.why,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              if (item.typedMinor case final typed?) ...[
                row(AccountItemText.youSaid(day), BalanceText.typedIn, typed),
                const Divider(height: 1),
              ],
              if (item.statedMinor case final stated?) ...[
                row(
                  BalanceText.saidAt(item.accountName, day),
                  BalanceText.fromStatement,
                  stated,
                ),
                const Divider(height: 1),
              ],
              row(
                BalanceText.notExplained,
                null,
                item.amountMinor.abs(),
                bold: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('account-item-statement-right'),
          onPressed: () async {
            final navigator = Navigator.of(context);
            await acceptStatementFor(
              ProviderScope.containerOf(context, listen: false),
              item,
            );
            navigator.pop();
          },
          child: const Text(AccountItemText.statementRight),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('account-item-find'),
          onPressed: () {
            final router = GoRouter.of(context);
            final to = CalendarDate.local(item.at);
            Navigator.of(context).pop();
            router.go(
              AppRoutes.activityWith(
                ActivityFilter(
                  accountId: item.accountId,
                  from: to.addDays(-31),
                  to: to,
                ),
              ),
            );
          },
          child: const Text(AccountItemText.findMissing),
        ),
        TextButton(
          key: const Key('account-item-leave'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AccountItemText.leaveOpen),
        ),
        Text(
          AccountItemText.effect,
          style: theme.textTheme.bodySmall!.copyWith(
            color: PesaColors.of(context).textMuted,
          ),
        ),
      ],
    );
  }
}
