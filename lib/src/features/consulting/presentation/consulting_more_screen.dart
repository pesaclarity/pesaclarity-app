import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/app_routes.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/layout.dart';

/// One way out of the More tab: its key, name, the line under it, icon and
/// route.
typedef _Entry = (String, String, String?, IconData, String);

/// The More tab of a consulting space (doc 03, decision 3): books,
/// accounts, expenses, vendors, tax, reports and settings, each one tap
/// away, in groups as Settings has them (Ledger). Every route here already
/// exists elsewhere and keeps working.
class ConsultingMoreScreen extends StatelessWidget {
  const ConsultingMoreScreen({this.asTab = false, super.key});

  /// Shown as a consulting space's More tab.
  final bool asTab;

  static const List<(String, List<_Entry>)> _groups = [
    (
      'Money',
      [
        (
          'books',
          'Books',
          'Money in and out',
          Icons.menu_book_outlined,
          AppRoutes.servicesMoney,
        ),
        (
          'accounts',
          'Accounts and balances',
          null,
          Icons.account_balance_wallet_outlined,
          AppRoutes.balances,
        ),
        (
          'expenses',
          'Expenses',
          null,
          Icons.receipt_outlined,
          AppRoutes.consultingExpenses,
        ),
        (
          'vendors',
          'Vendors',
          null,
          Icons.storefront_outlined,
          AppRoutes.consultingVendors,
        ),
        (
          'reconciliation',
          'Reconciliation',
          null,
          Icons.compare_arrows,
          AppRoutes.consultingReconciliation,
        ),
      ],
    ),
    (
      'Reports',
      [
        (
          'insights',
          'Insights',
          null,
          Icons.insights_outlined,
          AppRoutes.insightsOverview,
        ),
        (
          'reports',
          'Reports',
          null,
          Icons.summarize_outlined,
          AppRoutes.makeReport,
        ),
        ('tax', 'Tax', null, Icons.account_balance_outlined, AppRoutes.tax),
      ],
    ),
    (
      'Set-up',
      [
        (
          'template',
          'Invoice template',
          null,
          Icons.description_outlined,
          AppRoutes.consultingTemplate,
        ),
        (
          'import',
          'Import',
          'Clients, hours and invoices',
          Icons.upload_file_outlined,
          AppRoutes.consultingImport,
        ),
        (
          'settings',
          'Settings',
          'Profile, appearance, spaces, privacy',
          Icons.settings_outlined,
          AppRoutes.profile,
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Ledger groups: a title, then lines with hairlines between them, each
    // line keeping the gutter itself.
    final children = [
      for (final (title, entries) in _groups) ...[
        LedgerSection(title),
        for (final (i, (key, label, line, icon, route)) in entries.indexed) ...[
          if (i > 0) const LedgerHair(indent: true),
          LedgerRow(
            key: Key('more-$key'),
            icon: icon,
            title: label,
            subtitle: line,
            onTap: () => context.push(route),
          ),
        ],
      ],
    ];
    if (asTab) {
      return Scaffold(
        body: TabBody(
          child: ListView(
            padding: EdgeInsets.only(
              top: Layout.tabTop,
              bottom: Layout.tabEnd(context),
            ),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
                child: TabHeader('More'),
              ),
              ...children,
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
        children: children,
      ),
    );
  }
}
