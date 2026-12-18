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
import '../../../shared/widgets/sections.dart';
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

/// Profile, one level under Home: accounts, settings, backup and privacy.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    final canImport = ref.watch(canImportStatementsProvider);
    final backupSettings = ref.watch(backupControllerProvider).value;
    final lastBackup = backupSettings == null
        ? null
        : lastBackupSummary(backupSettings, ref.watch(clockProvider)());
    // Only iPhone needs the Shortcuts automation to capture messages.
    final ios = defaultTargetPlatform == TargetPlatform.iOS;

    final myAccounts = Semantics(
      identifier: SemanticIds.profileMyAccounts,
      child: ListTile(
        leading: const RowIcon(Icons.account_balance_outlined),
        title: const Text('Accounts'),
        subtitle: const Text('Choose whose messages are read'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.go(AppRoutes.myAccounts),
      ),
    );
    final connect = ListTile(
      key: const Key('profile-connect-messages'),
      leading: const RowIcon(Icons.sms_outlined),
      title: const Text('Connect messages'),
      subtitle: const Text('The Shortcuts automation'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.connectMessages),
    );
    final payees = ListTile(
      leading: const RowIcon(Icons.people_outline),
      title: const Text('Payees'),
      subtitle: const Text('Names and categories'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.payees),
    );
    final categories = ListTile(
      key: const Key('profile-categories'),
      leading: const RowIcon(Icons.category_outlined),
      title: const Text('Categories'),
      subtitle: const Text('Names and subcategories'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.categories),
    );
    final sources = ref.watch(incomeSourcesProvider).value;
    final payday = ListTile(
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
    final income = ListTile(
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
      onTap: () => context.go(AppRoutes.incomeSources),
    );
    final answers = ref.watch(aboutYouProvider).value;
    final aboutYou = ListTile(
      key: const Key('profile-about-you'),
      leading: const RowIcon(Icons.person_outline),
      title: const Text('About you'),
      subtitle: Text(
        answers?.who?.label ??
            'Three quick questions that start Plan and suggest a goal',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.aboutYou),
    );
    final currency = ListTile(
      key: const Key('profile-base-currency'),
      leading: const RowIcon(Icons.currency_exchange_outlined),
      title: const Text('Currency'),
      subtitle: Text(ref.watch(baseCurrencyProvider)),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.baseCurrency),
    );
    final timezone = ListTile(
      key: const Key('profile-timezone'),
      leading: const RowIcon(Icons.schedule_outlined),
      title: const Text('Time zone'),
      subtitle: Text(ref.watch(userTimeZoneProvider).displayName),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _showTimeZoneSheet(context, ref),
    );
    final weekStarts = ChoiceTile<int>(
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
    final look = ListTile(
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
    final export = ListTile(
      leading: const RowIcon(Icons.file_download_outlined),
      title: const Text('Export'),
      subtitle: const Text('CSV · Excel · PDF'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showExportSheet(context, const FullWorkbookExport()),
    );
    final importRow = ListTile(
      leading: const RowIcon(Icons.upload_file_outlined),
      title: const Text('Import statement'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.importStatement),
    );
    final backup = Semantics(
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
        onTap: () => context.go(AppRoutes.backup),
      ),
    );
    final storage = ListTile(
      key: const Key('profile-storage'),
      leading: const RowIcon(Icons.sd_storage_outlined),
      title: const Text('Storage'),
      subtitle: const Text('What the app keeps on this phone'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.storage),
    );
    final firefly = ref.watch(fireflySettingsProvider).value;
    final fireflyRow = Semantics(
      identifier: SemanticIds.profileFirefly,
      child: ListTile(
        leading: const RowIcon(Icons.dns_outlined),
        title: const Text('Firefly III'),
        subtitle: Text(
          fireflyRowSummary(firefly, ref.watch(clockProvider)()),
          key: const Key('profile-firefly-summary'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.go(AppRoutes.firefly),
      ),
    );
    final privacy = Semantics(
      identifier: SemanticIds.profilePrivacy,
      child: ListTile(
        leading: const RowIcon(Icons.lock_outline),
        title: const Text('Privacy'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.go(AppRoutes.privacy),
      ),
    );
    final support = ref.watch(supportConfigProvider) == null
        ? null
        : ListTile(
            key: const Key('profile-support'),
            leading: const RowIcon(Icons.coffee_outlined),
            title: const Text('Support Pesa Clarity'),
            subtitle: const Text('Buy us a coffee'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(AppRoutes.support),
          );
    final buildRow = ListTile(
      leading: const RowIcon(Icons.info_outline),
      title: const Text('About'),
      subtitle: Text(buildLabel(ref.watch(buildVersionProvider), flavor)),
    );
    final space = ref.watch(activeSpaceProvider);
    final businessRouting = ListTile(
      key: const Key('profile-business-or-personal'),
      leading: const RowIcon(Icons.call_split_outlined),
      title: const Text('Business or personal'),
      subtitle: const Text("Where each account's money goes"),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.businessOrPersonal),
    );
    final documents = ListTile(
      key: const Key('profile-documents'),
      leading: const RowIcon(Icons.receipt_long_outlined),
      title: const Text('Receipts and invoices'),
      subtitle: const Text('Business details, numbering, how to pay'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.documentSettings),
    );
    final invoices = ListTile(
      key: const Key('settings-invoices'),
      leading: const RowIcon(Icons.receipt_long_outlined),
      title: const Text('Invoices'),
      subtitle: const Text('Business details, numbering, how to pay'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.documentSettings),
    );
    final receipts = ListTile(
      key: const Key('settings-receipts'),
      leading: const RowIcon(Icons.receipt_outlined),
      title: const Text('Receipts'),
      subtitle: const Text('Business details, numbering, how to pay'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.documentSettings),
    );
    final billing = ListTile(
      key: const Key('settings-billing'),
      leading: const RowIcon(Icons.request_quote_outlined),
      title: const Text('Billing'),
      subtitle: const Text('Invoice template'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.consultingTemplate),
    );
    final sells = space.kind == SpaceKind.business
        ? ref.watch(businessSetupProvider).value?.sells
        : null;
    final sales = ListTile(
      key: const Key('settings-sales'),
      leading: const RowIcon(Icons.storefront_outlined),
      title: const Text('Sales'),
      subtitle: Text(sells?.label ?? 'What you sell'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.whatYouSell),
    );
    final businessDay =
        ref.watch(businessDayProvider).value ?? BusinessDay.midnight;
    final dayEnds = ChoiceTile<int>(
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
    final spacesRow = ListTile(
      key: const Key('profile-spaces'),
      leading: const RowIcon(Icons.workspaces_outline),
      title: const Text('Manage spaces'),
      subtitle: const Text('Create, rename, clear or delete'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.spaces),
    );
    final askRow = ListTile(
      key: const Key('profile-ask'),
      leading: const RowIcon(Icons.chat_bubble_outline),
      title: const Text(AskStrings.profileRow),
      subtitle: const Text(AskStrings.profileRowDetail),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.askSettings),
    );
    // The shared space switcher (D-N): the same sheet as Home's, so
    // Settings never keeps an active space of its own.
    final switcher = ListTile(
      key: const Key('settings-space-switcher'),
      leading: const RowIcon(Icons.swap_horiz),
      title: Text(space.name),
      subtitle: const Text('Switch space'),
      trailing: const Icon(Icons.expand_more),
      onTap: () => showSpaces(context),
    );
    final priorities = ListTile(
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
    // Rows follow the space's kind (settings hierarchy §3, mockup 03):
    // consulting is a business selling services, retail one selling
    // products.
    final business = space.kind == SpaceKind.business;
    final spaceSettings = [
      myAccounts,
      if (business) businessRouting,
      categories,
      payees,
      if (!business &&
          space.kind != SpaceKind.savingsGroup &&
          space.kind != SpaceKind.rentalProperty &&
          space.kind != SpaceKind.farm) ...[
        income,
        payday,
      ],
      // About the person, so in every Personal space (D-4).
      if (space.kind == SpaceKind.personal) ...[aboutYou, priorities],
      currency,
      if (business)
        ...switch (sells) {
          BusinessSells.services => [billing, invoices],
          BusinessSells.products => [sales, receipts, dayEnds],
          BusinessSells.both => [billing, sales, documents, dayEnds],
          null => [sales, documents, dayEnds],
        },
    ];
    final appSettings = [
      look,
      weekStarts,
      timezone,
      privacy,
      export,
      if (canImport) importRow,
      backup,
      storage,
      if (ios) connect,
      fireflyRow,
      askRow,
      const ShowAskBarTile(),
      const ModelEngineTile(),
    ];
    final supportRows = [
      ?support,
      buildRow,
      if (ref.watch(codePushActiveProvider)) const AutomaticUpdatesTile(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titleProfile,
          child: const Text('Settings'),
        ),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          const SectionLabel('Profile'),
          const AccountCard(),
          const SizedBox(height: 16),
          const DeviceWarningCard(),
          const SectionLabel('Space'),
          GroupedSection(children: [switcher, spacesRow]),
          const SectionLabel('Space settings'),
          GroupedSection(children: spaceSettings),
          const RemindersSettingsCard(),
          // No-spend days and the Sunday check-in are personal habits.
          if (space.kind == SpaceKind.personal) const HabitsSettingsCard(),
          // Space settings › Tax › Tax computation, in every space (D-1).
          const TaxOptInCard(),
          const SectionLabel('App settings'),
          GroupedSection(children: appSettings),
          const SecuritySettingsCard(),
          const SectionLabel('Support'),
          GroupedSection(children: supportRows),
          const SizedBox(height: 16),
          const AccountActions(),
        ],
      ),
    );
  }

  void _showTimeZoneSheet(BuildContext context, WidgetRef ref) {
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
}
