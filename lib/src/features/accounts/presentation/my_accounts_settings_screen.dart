import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/currency_data.dart';
import '../../../core/money/money.dart';
import '../../../domain/accounts/account_info.dart';
import '../../../domain/accounts/account_reference.dart';
import '../../../domain/accounts/mpesa_lines.dart';
import '../../../domain/accounts/sacco.dart';
import '../../../domain/enums.dart';
import '../../../domain/spaces/space.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/application/activity_providers.dart';
import '../../balances/application/balance_actions.dart';
import '../../balances/application/balances_providers.dart';
import '../../balances/presentation/balance_text.dart';
import '../../currency/application/currency_controller.dart';
import '../../savings/application/account_rates_providers.dart';
import '../../savings/presentation/rate_fields.dart';
import '../../savings/presentation/savings_accounts_card.dart';
import '../../sms/presentation/paste_messages_screen.dart';
import '../../spaces/application/spaces_providers.dart';
import '../application/institution_catalogue.dart';
import '../application/mpesa_family_providers.dart';
import '../application/mpesa_lines_providers.dart';
import '../application/my_accounts_providers.dart';
import '../application/sacco_providers.dart';
import 'account_page.dart';
import 'mpesa_family_card.dart';
import 'mpesa_lines_screen.dart';
import 'mpesa_lines_sheet.dart';
import 'sacco_screens.dart';
import 'savings_lines_question.dart';

/// Profile › My accounts: each account and the currency it counts in, the
/// savings apps the app keeps, such as Chumz, and the way to add or remove
/// accounts.
class MyAccountsSettingsScreen extends ConsumerWidget {
  const MyAccountsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base =
        ref.watch(currencyControllerProvider).value?.base ?? BaseCurrency.code;
    final loaded = ref.watch(namedAccountsProvider);
    final lineAccounts = ref.watch(readLineAccountsProvider);
    final hidden = ref.watch(hiddenLineAccountsProvider);
    final lines = ref.watch(mpesaLinesProvider).value ?? MpesaLines.empty;
    final readsMpesa = ref.watch(readsMpesaHereProvider).value ?? false;
    final fuliza = ref.watch(fulizaTrackingNowProvider);
    // M-Pesa with linked accounts is a group of its own (decision 0026).
    final families = <MpesaFamily>[
      for (final f
          in ref.watch(mpesaFamiliesProvider).value ?? const <MpesaFamily>[])
        if (f.hasMembers && !hidden.contains(f.wallet.account.id)) f,
    ];
    final grouped = {
      for (final f in families) ...[
        f.wallet.account.id,
        for (final b in f.business) b.account.id,
      ],
    };
    // A SACCO has a card of its own, with its loan.
    final saccoIds = {
      for (final (a, _)
          in ref.watch(saccosProvider).value ??
              const <(AccountInfo, SaccoDetails)>[])
        a.id,
    };
    final saccoHoldings = ref.watch(saccoHoldingsProvider);
    final inLineOrder = loaded.value ?? const <AccountInfo>[];
    final named = {for (final a in inLineOrder) a.id: a};
    // Savings apps, such as Chumz, have a card of their own. A line given
    // to another space leaves an empty account here, not shown.
    final accounts = [
      for (final a in inLineOrder)
        if (a.product == null &&
            !a.hidden &&
            !saccoIds.contains(a.id) &&
            !hidden.contains(a.id) &&
            !grouped.contains(a.id))
          a,
    ];
    // Accounts the person hid, still in totals and history.
    final hiddenByPerson = [
      for (final a in named.values)
        if (a.hidden && !hidden.contains(a.id)) a,
    ]..sort((a, b) => a.id.compareTo(b.id));
    final institutions = {
      for (final i in ref.watch(institutionCatalogueProvider)) i.id: i,
    };

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titleProfileMyAccounts,
          child: const Text('My accounts'),
        ),
      ),
      body: !loaded.hasValue
          ? loaded.hasError
                ? ErrorView(
                    'Your accounts could not load.',
                    onRetry: () => ref.invalidate(activityAccountsProvider),
                  )
                : const LoadingView()
          // Ledger: the accounts read as lines, then M-Pesa, then the
          // ways to change them; older blocks keep the gutter.
          : LedgerPageList(
              children: [
                if (families.isNotEmpty || saccoHoldings.isNotEmpty)
                  LedgerPadded.tiles(
                    OwnAndOweCard(families: families, saccos: saccoHoldings),
                    bottom: 8,
                  ),
                LedgerNote(
                  'Each amount keeps the currency its message shows. Totals add '
                  'them up in your base currency, $base.',
                  top: 0,
                ),
                if (readsMpesa && lines.offersSplit && !lines.offerHidden)
                  const _SplitOffer(),
                // One savings account holding two lines' moves (D-31).
                const SavingsLinesQuestions(),
                if (families.isNotEmpty || accounts.isNotEmpty) ...[
                  const LedgerSection('Read'),
                  for (final f in families)
                    LedgerPadded.tiles(
                      MpesaFamilyCard(
                        family: f,
                        name: named[f.wallet.account.id]?.name ?? 'M-Pesa',
                      ),
                      bottom: 8,
                    ),
                  ...ledgerLines([
                    for (final account in accounts)
                      _AccountRow(
                        account: account,
                        from: _fromLine(
                          context,
                          account,
                          institutions,
                          lineAccounts[account.id],
                        ),
                      ),
                  ]),
                ],
                LedgerPadded.tiles(
                  SaccosCard(
                    onOpen: (id) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => SaccoScreen(
                          accountId: id,
                          onEdit: () => openAccountPage(context, id),
                        ),
                      ),
                    ),
                  ),
                  top: 8,
                ),
                const LedgerPadded.tiles(SavingsAccountsCard()),
                // How accounts are told apart, under the accounts.
                LedgerNote(
                  [
                    'Accounts at the same bank are told apart by the account '
                        'number in their messages.',
                    if (lines.split)
                      lines.bySim
                          ? 'M-Pesa lines are told apart by the SIM their '
                                'messages arrive on.'
                          : 'M-Pesa lines are told apart by the balance each '
                                'message shows.',
                    'Each counts in the currency its messages show.',
                  ].join(' '),
                  top: 12,
                ),
                if (lines.twoSeen || fuliza.seen) ...[
                  const LedgerSection('M-Pesa'),
                  ...ledgerLines([
                    if (lines.twoSeen) _LinesRow(lines: lines),
                    // Only for people who use Fuliza: kept with the space
                    // its messages are read in.
                    if (fuliza.seen) _TrackFulizaRow(tracked: fuliza.tracked),
                  ]),
                ],
                const LedgerSection('Change'),
                ...ledgerLines([
                  Semantics(
                    identifier: SemanticIds.myAccountsChoose,
                    child: ListTile(
                      key: const Key('choose-accounts'),
                      title: const Text('Add or remove accounts'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(AppRoutes.chooseAccounts),
                    ),
                  ),
                  // iPhone: messages Shortcuts missed, pasted or from a
                  // statement.
                  if (readsMpesa && defaultTargetPlatform == TargetPlatform.iOS)
                    ...pasteMessagesTiles(context, ref),
                  // Moved here from Settings (settings hierarchy §4).
                  ListTile(
                    key: const Key('my-accounts-balances'),
                    title: const Text(BalanceText.balancesTitle),
                    subtitle: Text(switch (ref
                        .watch(balancesOverviewProvider)
                        .value) {
                      final b? => BalanceText.profileRow(
                        b.accounts.length,
                        b.needALook.length,
                      ),
                      null => 'What each account holds',
                    }),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go(AppRoutes.balances),
                  ),
                  ListTile(
                    key: const Key('add-sacco'),
                    title: const Text(SaccoText.addSacco),
                    subtitle: const Text(SaccoText.addSaccoHint),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showAddSaccoSheet(context),
                  ),
                  if (hiddenByPerson.isNotEmpty)
                    ListTile(
                      key: const Key('hidden-accounts'),
                      title: const Text(AccountEditText.hiddenAccounts),
                      subtitle: Text(
                        '${hiddenByPerson.length} hidden · '
                        '${hiddenByPerson.map((a) => a.name).join(', ')}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HiddenAccountsScreen(),
                        ),
                      ),
                    ),
                ]),
              ],
            ),
    );
  }
}

/// `Account 0170…4321` once its messages show a number, `Messages from
/// MPESA` before, or `Money you add by hand` for an account no messages
/// feed. An M-Pesa line says how it is told apart: `Messages from MPESA ·
/// SIM 1`, or by its balance where the phone reports no SIM.
String _fromLine(
  BuildContext context,
  AccountInfo account,
  Map<String, Institution> institutions,
  MpesaLine? line,
) {
  final institution = institutions[account.institutionId];
  if (account.institutionId == null) return 'Money you add by hand';
  final number = AccountReference.tryParse(account.reference);
  if (number != null) return 'Account ${number.label}';
  if (institution == null) return account.name;
  final senders = institution.senderIds;
  final from =
      'Messages from ${senders.isEmpty ? institution.name : senders.join(', ')}';
  if (line == null) return from;
  if (line.sims.isNotEmpty) return '$from · ${line.slot}';
  final balance = line.balanceMinor;
  return balance == null
      ? from
      : '$from · balance ${shownMoney(context, balance, withCurrency: false)}';
}

/// "Two M-Pesa lines on this phone": what is wrong, Split them, and Not
/// now. Nothing is split without asking.
class _SplitOffer extends ConsumerWidget {
  const _SplitOffer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A Ledger group: its title, what is wrong, and the two answers.
    return Column(
      key: const Key('lines-offer'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerSection('Two M-Pesa lines on this phone'),
        const LedgerNote(
          'Both are read into one M-Pesa account, so their payments are '
          'mixed and the balance jumps between the two.',
          top: 0,
        ),
        LedgerPadded.tiles(
          ButtonPair(
            primary: FilledButton(
              key: const Key('lines-offer-split'),
              onPressed: () => showMpesaLinesSheet(context),
              child: const Text('Split them'),
            ),
            secondary: OutlinedButton(
              key: const Key('lines-offer-later'),
              onPressed: () =>
                  ref.read(mpesaLinesProvider.notifier).hideOffer(),
              child: const Text('Not now'),
            ),
          ),
          top: 4,
        ),
      ],
    );
  }
}

/// "M-Pesa lines", once two lines have been seen: where a line given to
/// another space is, and the way to name and move them.
class _LinesRow extends ConsumerWidget {
  const _LinesRow({required this.lines});

  final MpesaLines lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spaces = ref.watch(spacesProvider).value ?? const [Space.personal];
    final names = {for (final s in spaces) s.id: s.name};
    final here = ref.watch(openSpaceIdProvider);
    final listed = names.keys.toSet();
    final elsewhere = [
      if (lines.split)
        for (final line in lines.lines)
          if (lines.readerOf(line, listed) case final reader
              when reader != here)
            '${line.label} is in ${names[reader] ?? 'Personal'}',
    ];
    return ListTile(
      key: const Key('mpesa-lines'),
      title: const Text('M-Pesa lines'),
      subtitle: Text(
        elsewhere.isEmpty
            ? 'Name them, or give one to a business'
            : elsewhere.join('. '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openMpesaLines(context),
    );
  }
}

/// "Track Fuliza": on, Fuliza shows as a debt on M-Pesa; off, it is hidden
/// everywhere and M-Pesa shows the balance M-Pesa reports. Nothing is lost
/// either way.
class _TrackFulizaRow extends ConsumerWidget {
  const _TrackFulizaRow({required this.tracked});

  final bool tracked;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile.adaptive(
    key: const Key('track-fuliza'),
    value: tracked,
    onChanged: (track) => setFulizaTracked(ref, track),
    title: const Text('Track Fuliza'),
    subtitle: Text(
      tracked
          ? 'What you owe Fuliza shows as a debt on M-Pesa'
          : 'Hidden. M-Pesa shows the balance its messages report',
    ),
  );
}

class _AccountRow extends ConsumerWidget {
  const _AccountRow({required this.account, required this.from});

  final AccountInfo account;
  final String from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final name = currencyCatalogue[account.currency]?.name ?? account.currency;
    // A savings rate, when set, says more than where the money comes from.
    final rate = rateLine(
      account.type,
      ref.watch(accountRatesProvider).value?[account.id],
    );
    final fixed = account.type == AccountType.fixedDeposit;
    final lines = [
      if (rate == null)
        from
      else if (fixed)
        rate
      else
        '${BalanceText.typeLabel(account.type)} · $rate',
      if (fixed) RateText.locked,
    ];
    return Semantics(
      button: true,
      label: '${account.name}, ${lines.join(', ')}, counts in $name. Open',
      excludeSemantics: true,
      child: InkWell(
        key: Key('account-row-${account.id}'),
        onTap: () => openAccountPage(context, account.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ledgerGutter,
            12,
            ledgerGutter - 4,
            12,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(account.name, style: theme.textTheme.titleSmall),
                    for (final line in lines) ...[
                      const SizedBox(height: 2),
                      Text(
                        line,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Tag(account.currency, key: Key('account-currency-${account.id}')),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// My accounts › Hidden accounts: the accounts the person hid from lists.
/// They still count in totals and keep their history; each opens its page,
/// where Hide from lists can be switched off.
class HiddenAccountsScreen extends ConsumerWidget {
  const HiddenAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = [
      for (final a
          in (ref.watch(accountInfosProvider).value ?? const {}).values)
        if (a.hidden) a,
    ];
    final institutions = {
      for (final i in ref.watch(institutionCatalogueProvider)) i.id: i,
    };
    return Scaffold(
      appBar: AppBar(title: const Text(AccountEditText.hiddenAccounts)),
      body: LedgerPageList(
        children: [
          const LedgerNote(
            'They still count in totals and keep their history. Open one to '
            'show it again.',
            top: 0,
          ),
          if (accounts.isEmpty)
            const LedgerNote('No hidden accounts.')
          else
            ...ledgerLines([
              for (final a in accounts)
                _AccountRow(
                  account: a,
                  from: _fromLine(context, a, institutions, null),
                ),
            ]),
        ],
      ),
    );
  }
}
