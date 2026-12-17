import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/app_routes.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/layout.dart';

/// The More tab of a consulting space (doc 03, decision 3): books,
/// accounts, expenses, vendors, tax, reports and settings, each one tap
/// away. Every route here already exists elsewhere and keeps working.
class ConsultingMoreScreen extends StatelessWidget {
  const ConsultingMoreScreen({this.asTab = false, super.key});

  /// Shown as a consulting space's More tab.
  final bool asTab;

  static const _items = [
    ('books', 'Books', Icons.menu_book_outlined, AppRoutes.servicesMoney),
    (
      'accounts',
      'Accounts and balances',
      Icons.account_balance_wallet_outlined,
      AppRoutes.balances,
    ),
    (
      'expenses',
      'Expenses',
      Icons.receipt_outlined,
      AppRoutes.consultingExpenses,
    ),
    (
      'vendors',
      'Vendors',
      Icons.storefront_outlined,
      AppRoutes.consultingVendors,
    ),
    (
      'import',
      'Import',
      Icons.upload_file_outlined,
      AppRoutes.consultingImport,
    ),
    ('tax', 'Tax', Icons.account_balance_outlined, AppRoutes.tax),
    ('reports', 'Reports', Icons.summarize_outlined, AppRoutes.makeReport),
    (
      'insights',
      'Insights',
      Icons.insights_outlined,
      AppRoutes.insightsOverview,
    ),
    (
      'template',
      'Invoice template',
      Icons.description_outlined,
      AppRoutes.consultingTemplate,
    ),
    (
      'reconciliation',
      'Reconciliation',
      Icons.compare_arrows,
      AppRoutes.consultingReconciliation,
    ),
    ('settings', 'Settings', Icons.settings_outlined, AppRoutes.profile),
  ];

  @override
  Widget build(BuildContext context) {
    final children = [
      Card(
        child: Column(
          children: [
            for (final (i, (key, label, icon, route)) in _items.indexed) ...[
              if (i > 0) const Divider(height: 1),
              ListTile(
                key: Key('more-$key'),
                leading: Icon(icon),
                title: Text(label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(route),
              ),
            ],
          ],
        ),
      ),
    ];
    if (asTab) {
      return Scaffold(
        body: TabScreen(title: 'More', children: children),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(padding: Layout.screenList(context), children: children),
    );
  }
}
