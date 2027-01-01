import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/build_info.dart';
import '../../../config/flavor.dart';
import '../../../core/time/clock.dart';
import '../../../domain/income/income_sources.dart';
import '../../../domain/look/look_settings.dart';
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/business_day.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/week_start.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../app_status/application/automatic_updates.dart';
import '../../app_status/presentation/automatic_updates_tile.dart';
import '../../ask/presentation/ask_strings.dart';
import '../../ask/presentation/show_ask_bar_tile.dart';
import '../../auth/presentation/account_section.dart';
import '../../backup/application/backup_labels.dart';
import '../../backup/application/backup_providers.dart';
import '../../close/application/business_day_providers.dart';
import '../../currency/application/currency_controller.dart';
import '../../export/application/export_service.dart';
import '../../export/presentation/export_sheet.dart';
import '../../firefly/application/firefly_controller.dart';
import '../../firefly/presentation/firefly_labels.dart';
import '../../habits/presentation/habits_settings_card.dart';
import '../../income/application/income_providers.dart';
import '../../income/presentation/payday_rule_screen.dart';
import '../../look/application/look_providers.dart';
import '../../look/presentation/look_sheet.dart';
import '../../onboarding/application/about_you_providers.dart';
import '../../priorities/presentation/spending_priorities_screen.dart';
import '../../reminders/presentation/reminders_settings_card.dart';
import '../../security/presentation/device_warning_card.dart';
import '../../security/presentation/security_settings_card.dart';
import '../../settings/application/week_start_provider.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../spaces/presentation/spaces_sheet.dart';
import '../../statements/application/statement_import_available.dart';
import '../../support/application/support_providers.dart';
import '../../tax/presentation/tax_opt_in_card.dart';
import '../../timezone/application/timezone_controller.dart';
import 'model_engine_tile.dart';

/// Settings (Ledger): the account, a search, and short groups that open
/// pages for the rest. Every row from before is here, on the hub, on a
/// page under it, or found by the search.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = SettingsRows(context, ref);
    final space = r.space;
    final moreForSpace = ListTile(
      key: const Key('settings-more-for-space'),
      leading: const RowIcon(Icons.tune_outlined),
      title: const Text('Space settings'),
      subtitle: Text(switch (r.sells) {
        _ when !r.business && space.kind == SpaceKind.personal =>
          'Income, payday, about you, priorities, habits, tax',
        _ when !r.business && r.paid => 'Income, payday, tax',
        _ when !r.business => 'Tax, subscriptions, review settings',
        BusinessSells.services => 'Billing, invoices, tax',
        _ => 'Sales, receipts, business day, tax',
      }),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.settingsSpace),
    );
    final reminders = ListTile(
      key: const Key('settings-reminders'),
      leading: const RowIcon(Icons.notifications_none_outlined),
      title: const Text('Reminders'),
      subtitle: const Text('Daily amount, budget alerts, bills, payday'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.settingsReminders),
    );
    final safety = Semantics(
      identifier: SemanticIds.settingsSafety,
      child: ListTile(
        key: const Key('settings-privacy-security'),
        leading: const RowIcon(Icons.shield_outlined),
        title: const Text('Privacy and security'),
        subtitle: const Text('Your choices, app lock, screenshots'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.settingsSafety),
      ),
    );
    final data = Semantics(
      identifier: SemanticIds.settingsData,
      child: ListTile(
        key: const Key('settings-backup-data'),
        leading: const RowIcon(Icons.cloud_outlined),
        title: const Text('Backup and data'),
        subtitle: Text(r.lastBackup ?? 'Backup, export, import, storage'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.settingsData),
      ),
    );
    final appMore = Semantics(
      identifier: SemanticIds.settingsApp,
      child: ListTile(
        key: const Key('settings-more-app'),
        leading: const RowIcon(Icons.settings_outlined),
        title: const Text('General'),
        subtitle: const Text('Ask, week, time zone, connections'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.settingsApp),
      ),
    );

    // What the search finds: every row, wherever it lives.
    final index = <(String, Widget)>[
      ('Switch space ${space.name}', r.switcher),
      ('Manage spaces create rename clear delete', r.spacesRow),
      ('Accounts choose whose messages are read', r.myAccounts),
      if (r.business)
        ('Transaction routing business or personal', r.businessRouting),
      ('Categories names subcategories', r.categories),
      ('Payees names categories', r.payees),
      ('Currency', r.currency),
      if (r.paid) ...[
        ('Income sources salary', r.income),
        ('Payday pay cycle', r.payday),
      ],
      if (space.kind == SpaceKind.personal) ...[
        ('About you', r.aboutYou),
        ('Spending priorities basic secondary luxury', r.priorities),
      ],
      for (final row in r.businessRows) (_label(row), row),
      ('Appearance look theme accent glass dark', r.look),
      ('Reminders daily amount budget alerts bills payday', reminders),
      ('Privacy', r.privacy),
      ('Security app lock fingerprint screenshots', safety),
      ('Backup and restore', r.backup),
      ('Export CSV Excel PDF', r.export),
      if (r.canImport) ('Import statement PDF', r.importRow),
      ('Storage', r.storage),
      ('Ask questions', r.askRow),
      ('Week starts on', r.weekStarts),
      ('Time zone', r.timezone),
      if (r.ios) ('Connect messages Shortcuts', r.connect),
      ('Firefly III', r.fireflyRow),
      (
        'Space settings tax computation habits subscriptions review sorting',
        moreForSpace,
      ),
      for (final row in r.supportRows) (_label(row), row),
    ];
    final q = _query.trim().toLowerCase();
    final found = q.isEmpty
        ? const <Widget>[]
        : [
            for (final (words, row) in index)
              if (words.toLowerCase().contains(q)) row,
          ];

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titleProfile,
          child: const Text('Settings'),
        ),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: _LedgerList(
        children: [
          const _Padded.padsItself(AccountCard()),
          const _Padded(DeviceWarningCard()),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ledgerGutter,
              8,
              ledgerGutter,
              0,
            ),
            child: TextField(
              key: const Key('settings-search'),
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search settings',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                      ),
              ),
            ),
          ),
          if (q.isNotEmpty) ...[
            if (found.isEmpty)
              Padding(
                padding: const EdgeInsets.all(ledgerGutter),
                child: Text('Nothing matches “${_query.trim()}”.'),
              )
            else
              ..._group('Results', found, note: '${found.length}'),
          ] else ...[
            ..._group('Space', [r.switcher, r.spacesRow]),
            ..._group('This space', [
              r.myAccounts,
              if (r.business) r.businessRouting,
              r.categories,
              r.payees,
              r.currency,
              moreForSpace,
            ]),
            ..._group('App', [r.look, reminders, safety, data, appMore]),
            ..._group('Support', [
              ...r.supportRows,
              if (ref.watch(codePushActiveProvider))
                const AutomaticUpdatesTile(),
            ]),
            const SizedBox(height: 16),
            const _Padded(AccountActions()),
          ],
        ],
      ),
    );
  }
}

/// A row's title, for the search.
String _label(Widget row) {
  final tile = row is Semantics ? row.child : row;
  return switch (tile) {
    ListTile(title: Text(:final data?)) => data,
    ChoiceTile(title: Text(:final data?)) => data,
    _ => '',
  };
}

/// Settings › Space settings: what belongs to this space alone.
class SettingsSpaceScreen extends ConsumerWidget {
  const SettingsSpaceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = SettingsRows(context, ref);
    final personal = r.space.kind == SpaceKind.personal;
    final subscriptions = ListTile(
      key: const Key('settings-subscriptions'),
      leading: const RowIcon(Icons.repeat),
      title: const Text('Subscriptions'),
      subtitle: const Text('Found in your messages'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.subscriptions),
    );
    final sorting = ListTile(
      key: const Key('settings-sorting'),
      leading: const RowIcon(Icons.filter_list),
      title: const Text('Review settings'),
      subtitle: const Text('Deferred items'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.sorting),
    );
    return _Page(
      title: r.space.name,
      children: [
        if (r.paid)
          ..._group('Financial preferences', [
            r.income,
            r.payday,
            if (personal) ...[r.aboutYou, r.priorities],
          ]),
        // No-spend days and the Sunday check-in are personal habits.
        if (personal) const _Padded(HabitsSettingsCard()),
        if (r.business)
          ..._group(
            r.sells == BusinessSells.services ? 'Documents' : 'Selling',
            r.businessRows,
          ),
        ..._group('Additional settings', [subscriptions, sorting]),
        // Tax computation, in every space (D-1).
        const _Padded(TaxOptInCard()),
      ],
    );
  }
}

/// Settings › Reminders.
class SettingsRemindersScreen extends StatelessWidget {
  const SettingsRemindersScreen({super.key});

  @override
  Widget build(BuildContext context) => const _Page(
    title: 'Reminders',
    children: [_Padded(RemindersSettingsCard())],
  );
}

/// Settings › Privacy and security.
class SettingsSafetyScreen extends ConsumerWidget {
  const SettingsSafetyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = SettingsRows(context, ref);
    return _Page(
      title: 'Privacy and security',
      children: [
        ..._group('Privacy', [r.privacy]),
        const _Padded(SecuritySettingsCard()),
      ],
    );
  }
}

/// Settings › Backup and data.
class SettingsDataScreen extends ConsumerWidget {
  const SettingsDataScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = SettingsRows(context, ref);
    return _Page(
      title: 'Backup and data',
      children: [
        ..._group('Backup', [r.backup]),
        ..._group('Data', [r.export, if (r.canImport) r.importRow, r.storage]),
      ],
    );
  }
}

/// Settings › General.
class SettingsAppScreen extends ConsumerWidget {
  const SettingsAppScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = SettingsRows(context, ref);
    return _Page(
      title: 'General',
      children: [
        ..._group('AI assistant', [
          r.askRow,
          const ShowAskBarTile(),
          const ModelEngineTile(),
        ]),
        ..._group('Date and time', [r.weekStarts, r.timezone]),
        ..._group('Connections', [if (r.ios) r.connect, r.fireflyRow]),
      ],
    );
  }
}

/// A page under Settings: a title and Ledger groups.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: const [AmountsEye(), SizedBox(width: 8)],
    ),
    body: _LedgerList(children: children),
  );
}

/// Ledger lines run to the screen's edges, so the list has no side
/// padding; rows keep the gutter themselves.
class _LedgerList extends StatelessWidget {
  const _LedgerList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListTileTheme(
    data: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: ledgerGutter),
    ),
    child: ListView(
      padding: EdgeInsets.only(top: 8, bottom: Layout.listEnd(context)),
      children: children,
    ),
  );
}

/// A card, kept in the gutter.
/// A card from before the Ledger design, lined up with the rows: its tiles
/// and its section label start at the gutter, as the rows do.
class _Padded extends StatelessWidget {
  const _Padded(this.child) : inset = ledgerGutter;

  /// A card that pads its own content: the padding and the gutter together
  /// make one gutter.
  const _Padded.padsItself(this.child)
    : inset = ledgerGutter - Layout.cardPadding;

  final Widget child;
  final double inset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: inset),
    child: ListTileTheme.merge(contentPadding: EdgeInsets.zero, child: child),
  );
}

/// A Ledger group: its title, then its rows with hairlines between.
List<Widget> _group(String title, List<Widget> rows, {String? note}) => [
  LedgerSection(title, note: note),
  for (final (i, row) in rows.indexed) ...[if (i > 0) const LedgerHair(), row],
];

/// Every Settings row, built once per screen so the hub, its search and
/// the pages under it show the same rows (keys, wording and actions).
class SettingsRows {
  SettingsRows(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    canImport = ref.watch(canImportStatementsProvider);
    final backupSettings = ref.watch(backupControllerProvider).value;
    lastBackup = backupSettings == null
        ? null
        : lastBackupSummary(backupSettings, ref.watch(clockProvider)());
    // Only iPhone needs the Shortcuts automation to capture messages.
    ios = defaultTargetPlatform == TargetPlatform.iOS;

    myAccounts = Semantics(
      identifier: SemanticIds.profileMyAccounts,
      child: ListTile(
        leading: const RowIcon(Icons.account_balance_outlined),
        title: const Text('Accounts'),
        subtitle: const Text('Choose whose messages are read'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.myAccounts),
      ),
    );
    connect = ListTile(
      key: const Key('profile-connect-messages'),
      leading: const RowIcon(Icons.sms_outlined),
      title: const Text('Connect messages'),
      subtitle: const Text('The Shortcuts automation'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.connectMessages),
    );
    payees = ListTile(
      leading: const RowIcon(Icons.people_outline),
      title: const Text('Payees'),
      subtitle: const Text('Names and categories'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.payees),
    );
    categories = ListTile(
      key: const Key('profile-categories'),
      leading: const RowIcon(Icons.category_outlined),
      title: const Text('Categories'),
      subtitle: const Text('Names and subcategories'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.categories),
    );
    final sources = ref.watch(incomeSourcesProvider).value;
    payday = ListTile(
      key: const Key('profile-payday'),
      leading: const RowIcon(Icons.event_repeat_outlined),
      title: const Text('Payday'),
      subtitle: Text(
        paydaySummary(
          ref.watch(paydayRuleProvider).value,
          ref.watch(learntPaydayProvider).value,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const PaydayRuleScreen())),
    );
    income = ListTile(
      key: const Key('profile-income'),
      leading: const RowIcon(Icons.payments_outlined),
      title: const Text('Income sources'),
      subtitle: Text(
        sources == null || !sources.answered
            ? 'Salary, business, support and more'
            : [
                for (final s in IncomeSource.values)
                  if (sources.picked.contains(s)) s.label,
              ].join(', '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.incomeSources),
    );
    final answers = ref.watch(aboutYouProvider).value;
    aboutYou = ListTile(
      key: const Key('profile-about-you'),
      leading: const RowIcon(Icons.person_outline),
      title: const Text('About you'),
      subtitle: Text(
        answers?.who?.label ??
            'Three quick questions that start Plan and suggest a goal',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.aboutYou),
    );
    currency = ListTile(
      key: const Key('profile-base-currency'),
      leading: const RowIcon(Icons.currency_exchange_outlined),
      title: const Text('Currency'),
      subtitle: Text(ref.watch(baseCurrencyProvider)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.baseCurrency),
    );
    timezone = ListTile(
      key: const Key('profile-timezone'),
      leading: const RowIcon(Icons.schedule_outlined),
      title: const Text('Time zone'),
      subtitle: Text(ref.watch(userTimeZoneProvider).displayName),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showTimeZoneSheet(context, ref),
    );
    weekStarts = ChoiceTile<int>(
      key: const Key('profile-week-starts'),
      leading: const RowIcon(Icons.date_range_outlined),
      title: const Text('Week starts on'),
      subtitle: const Text('For Home, weekly totals and the weekly check-in'),
      trailing: ChoiceMenu<int>(
        name: 'Week starts on',
        options: [
          for (var day = DateTime.monday; day <= DateTime.sunday; day++)
            (day, weekdayFullName(day)),
        ],
        value: ref.watch(weekStartsOnProvider),
        itemKey: (day) => Key('week-starts-$day'),
        onChanged: (day) =>
            ref.read(weekStartControllerProvider.notifier).change(day),
      ),
    );
    final lookNow = ref.watch(currentLookProvider);
    look = ListTile(
      key: const Key('profile-look'),
      leading: const RowIcon(Icons.palette_outlined),
      title: const Text('Appearance'),
      subtitle: Text(
        '${lookNow.surface == SurfaceLook.glass ? 'Glass · ' : ''}'
        '${lookNow.accentLabel} · ${lookNow.theme.label} theme · '
        '${lookNow.fields.label.toLowerCase()} fields',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showLookSheet(context),
    );
    export = ListTile(
      leading: const RowIcon(Icons.file_download_outlined),
      title: const Text('Export'),
      subtitle: const Text('CSV · Excel · PDF'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showExportSheet(context, const FullWorkbookExport()),
    );
    importRow = ListTile(
      leading: const RowIcon(Icons.upload_file_outlined),
      title: const Text('Import statement'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.importStatement),
    );
    backup = Semantics(
      identifier: SemanticIds.profileBackup,
      child: ListTile(
        leading: const RowIcon(Icons.cloud_upload_outlined),
        title: const Text('Backup and restore'),
        subtitle: Text(
          lastBackup ?? 'Set up an encrypted backup',
          key: const Key('profile-last-backup'),
          style: lastBackup == null
              ? null
              : TextStyle(color: PesaColors.of(context).successText),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.backup),
      ),
    );
    storage = ListTile(
      key: const Key('profile-storage'),
      leading: const RowIcon(Icons.sd_storage_outlined),
      title: const Text('Storage'),
      subtitle: const Text('What the app keeps on this phone'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.storage),
    );
    final firefly = ref.watch(fireflySettingsProvider).value;
    fireflyRow = Semantics(
      identifier: SemanticIds.profileFirefly,
      child: ListTile(
        leading: const RowIcon(Icons.dns_outlined),
        title: const Text('Firefly III'),
        subtitle: Text(
          fireflyRowSummary(firefly, ref.watch(clockProvider)()),
          key: const Key('profile-firefly-summary'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.firefly),
      ),
    );
    privacy = Semantics(
      identifier: SemanticIds.profilePrivacy,
      child: ListTile(
        leading: const RowIcon(Icons.lock_outline),
        title: const Text('Privacy'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.privacy),
      ),
    );
    support = ref.watch(supportConfigProvider) == null
        ? null
        : ListTile(
            key: const Key('profile-support'),
            leading: const RowIcon(Icons.coffee_outlined),
            title: const Text('Support Pesa Clarity'),
            subtitle: const Text('Buy us a coffee'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.support),
          );
    buildRow = ListTile(
      leading: const RowIcon(Icons.info_outline),
      title: const Text('About'),
      subtitle: Text(buildLabel(ref.watch(buildVersionProvider), flavor)),
    );
    space = ref.watch(activeSpaceProvider);
    businessRouting = ListTile(
      key: const Key('profile-business-or-personal'),
      leading: const RowIcon(Icons.call_split_outlined),
      title: const Text('Transaction routing'),
      subtitle: const Text("Where each account's money goes"),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.businessOrPersonal),
    );
    documents = ListTile(
      key: const Key('profile-documents'),
      leading: const RowIcon(Icons.receipt_long_outlined),
      title: const Text('Receipts and invoices'),
      subtitle: const Text('Business details, numbering, how to pay'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.documentSettings),
    );
    invoices = ListTile(
      key: const Key('settings-invoices'),
      leading: const RowIcon(Icons.receipt_long_outlined),
      title: const Text('Invoices'),
      subtitle: const Text('Business details, numbering, how to pay'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.documentSettings),
    );
    receipts = ListTile(
      key: const Key('settings-receipts'),
      leading: const RowIcon(Icons.receipt_outlined),
      title: const Text('Receipts'),
      subtitle: const Text('Business details, numbering, how to pay'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.documentSettings),
    );
    billing = ListTile(
      key: const Key('settings-billing'),
      leading: const RowIcon(Icons.request_quote_outlined),
      title: const Text('Billing'),
      subtitle: const Text('Invoice template'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.consultingTemplate),
    );
    sells = space.kind == SpaceKind.business
        ? ref.watch(businessSetupProvider).value?.sells
        : null;
    sales = ListTile(
      key: const Key('settings-sales'),
      leading: const RowIcon(Icons.storefront_outlined),
      title: const Text('Sales'),
      subtitle: Text(sells?.label ?? 'What you sell'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.whatYouSell),
    );
    final businessDay =
        ref.watch(businessDayProvider).value ?? BusinessDay.midnight;
    dayEnds = ChoiceTile<int>(
      key: const Key('profile-day-ends'),
      leading: const RowIcon(Icons.nights_stay_outlined),
      title: const Text('Business day'),
      subtitle: const Text('For sales today and Close the day'),
      trailing: ChoiceMenu<int>(
        name: 'Day ends at',
        options: [
          for (final hour in BusinessDay.choices)
            (hour, BusinessDay.labelFor(hour)),
        ],
        value: businessDay.endsAtHour,
        itemKey: (hour) => Key('day-ends-$hour'),
        onChanged: (hour) => ref
            .read(businessDayProvider.notifier)
            .save(BusinessDay(endsAtHour: hour)),
      ),
    );
    spacesRow = ListTile(
      key: const Key('profile-spaces'),
      leading: const RowIcon(Icons.workspaces_outline),
      title: const Text('Manage spaces'),
      subtitle: const Text('Create, rename, clear or delete'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.spaces),
    );
    askRow = ListTile(
      key: const Key('profile-ask'),
      leading: const RowIcon(Icons.chat_bubble_outline),
      title: const Text(AskStrings.profileRow),
      subtitle: const Text(AskStrings.profileRowDetail),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.askSettings),
    );
    // The shared space switcher (D-N): the same sheet as Home's, so
    // Settings never keeps an active space of its own.
    switcher = ListTile(
      key: const Key('settings-space-switcher'),
      leading: const RowIcon(Icons.swap_horiz),
      title: Text(space.name),
      subtitle: const Text('Switch space'),
      trailing: const Icon(Icons.expand_more),
      onTap: () => showSpaces(context),
    );
    priorities = ListTile(
      key: const Key('settings-priorities'),
      leading: const RowIcon(Icons.low_priority),
      title: const Text('Spending priorities'),
      subtitle: const Text('Basic, secondary or luxury by category'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const SpendingPrioritiesScreen(),
        ),
      ),
    );
  }

  late final Widget myAccounts;
  late final Widget connect;
  late final Widget payees;
  late final Widget categories;
  late final Widget payday;
  late final Widget income;
  late final Widget aboutYou;
  late final Widget currency;
  late final Widget timezone;
  late final Widget weekStarts;
  late final Widget look;
  late final Widget export;
  late final Widget importRow;
  late final Widget backup;
  late final Widget storage;
  late final Widget fireflyRow;
  late final Widget privacy;
  late final Widget? support;
  late final Widget buildRow;
  late final Widget businessRouting;
  late final Widget documents;
  late final Widget invoices;
  late final Widget receipts;
  late final Widget billing;
  late final Widget sales;
  late final Widget dayEnds;
  late final Widget spacesRow;
  late final Widget askRow;
  late final Widget switcher;
  late final Widget priorities;
  late final Space space;
  late final BusinessSells? sells;
  late final bool canImport;
  late final bool ios;
  late final String? lastBackup;

  bool get business => space.kind == SpaceKind.business;

  /// Income and payday: spaces where the person is paid.
  bool get paid =>
      !business &&
      space.kind != SpaceKind.savingsGroup &&
      space.kind != SpaceKind.rentalProperty &&
      space.kind != SpaceKind.farm;

  /// Billing, invoices, sales and receipts, by what the business sells
  /// (mockup 03).
  List<Widget> get businessRows => !business
      ? const []
      : switch (sells) {
          BusinessSells.services => [billing, invoices],
          BusinessSells.products => [sales, receipts, dayEnds],
          BusinessSells.both => [billing, sales, documents, dayEnds],
          null => [sales, documents, dayEnds],
        };

  List<Widget> get supportRows => [?support, buildRow];
}

/// Settings › Time zone.
void showTimeZoneSheet(BuildContext context, WidgetRef ref) {
  final current = ref.read(userTimeZoneProvider);
  final controller = ref.read(timeZoneControllerProvider.notifier);
  final now = DateTime.now();
  bool chosen(TimeZoneOption tz) =>
      !current.isAuto &&
      current.offsetMinutes == tz.offsetMinutes &&
      (current.name == null || current.name == tz.name);
  showAppSheet<void>(
    context: context,
    builder: (context) => SheetBody(
      title: 'Choose a time zone',
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.my_location_outlined),
          title: const Text('Device location (automatic)'),
          subtitle: Text(
            '${now.timeZoneName} (${UserTimeZone.formatOffset(now.timeZoneOffset)})',
          ),
          trailing: current.isAuto ? const Icon(Icons.check) : null,
          onTap: () async {
            Navigator.pop(context);
            await controller.useDeviceLocation();
          },
        ),
        const Divider(height: 1),
        for (final tz in commonTimeZones)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tz.name),
            subtitle: Text(
              '${tz.label} · ${UserTimeZone.formatOffset(tz.offset)}',
            ),
            trailing: chosen(tz) ? const Icon(Icons.check) : null,
            onTap: () async {
              Navigator.pop(context);
              await controller.setTimeZone(tz.offset, name: tz.name);
            },
          ),
      ],
    ),
  );
}
