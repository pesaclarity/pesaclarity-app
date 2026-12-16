import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/categories/category_info.dart';
import '../../../domain/categories/default_categories.dart';
import '../../../domain/enums.dart';
import '../../../domain/export/export_tables.dart';
import '../../../domain/insights/category_breakdown.dart';
import '../../../domain/insights/insights_filter.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../insights/application/insights_providers.dart';
import '../application/category_controls_providers.dart';
import '../application/category_restructure_providers.dart';
import '../application/payee_actions.dart';
import '../application/payee_providers.dart';
import '../application/system_category_providers.dart';
import 'category_controls.dart';
import 'category_restructure_screen.dart';

/// Profile › Categories: every top-level category by type in the person's
/// order, with how many subcategories each has, a search, and the archived
/// ones apart. Each opens [CategoryScreen].
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final async = ref.watch(categoryInfosProvider);
    final appBar = AppBar(
      title: const Text('Categories'),
      actions: [
        IconButton(
          key: const Key('categories-reorganise'),
          tooltip: 'Reorganise',
          icon: const Icon(Icons.swap_vert),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const CategoryReorganiseScreen(),
            ),
          ),
        ),
      ],
    );
    final infos = async.value;
    if (infos == null) {
      return Scaffold(
        appBar: appBar,
        body: async.hasError
            ? ErrorView(
                'Categories could not load.',
                onRetry: () => ref.invalidate(categoriesProvider),
              )
            : const LoadingView(),
      );
    }
    final rows =
        ref.watch(categoryInfosProvider).value ?? const <CategoryInfo>[];
    final archived = {
      for (final c in rows)
        if (c.archived) c.id,
    };
    final order = {for (final (i, c) in inOrder(rows).indexed) c.id: i};
    final all = [...infos]
      ..sort((a, b) => (order[a.id] ?? 0).compareTo(order[b.id] ?? 0));
    final byId = {for (final c in all) c.id: c};
    final subs = <int, int>{};
    for (final c in all) {
      if (c.parentId case final p? when !archived.contains(c.id)) {
        subs[p] = (subs[p] ?? 0) + 1;
      }
    }
    final system = ref.watch(systemCategoryIdsProvider);
    final hidden = ref.watch(hiddenSystemCategoryIdsProvider);
    final offered = ref.watch(restructureOfferedProvider).value ?? false;
    Widget tile(CategoryInfo c, {bool path = false}) => ListTile(
      key: Key('categories-${c.id}'),
      title: Text(
        path && byId[c.parentId] != null
            ? '${byId[c.parentId]!.name} › ${c.name}'
            : c.name,
      ),
      subtitle: switch (subs[c.id]) {
        null => null,
        1 => const Text('1 subcategory'),
        final n => Text('$n subcategories'),
      },
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(AppRoutes.category(c.id)),
    );
    final shownSystem = [
      for (final c in all)
        if (system.contains(c.id) &&
            !hidden.contains(c.id) &&
            c.parentId == null)
          c,
    ];
    final shownArchived = [
      for (final c in all)
        if (archived.contains(c.id)) c,
    ];
    final query = categoryNameKey(_search.text.trim());
    final found = query.isEmpty
        ? const <CategoryInfo>[]
        : [
            for (final c in all)
              if (!archived.contains(c.id) &&
                  !hidden.contains(c.id) &&
                  categoryNameKey(c.name).contains(query))
                c,
          ];
    return Scaffold(
      appBar: appBar,
      body: ListView(
        padding: Layout.screenList(context, top: 0),
        children: [
          Text(
            'Open a category to rename, move, merge or archive it.',
            style: Theme.of(context).textTheme.bodyLarge!
                .copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('categories-search'),
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Search categories',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close),
                      onPressed: _search.clear,
                    ),
            ),
          ),
          if (query.isNotEmpty) ...[
            const SectionLabel('Found'),
            if (found.isEmpty)
              Text(
                'No category by that name.',
                style: TextStyle(color: colors.textMuted),
              )
            else
              Card(
                child: Column(
                  children: [for (final c in found) tile(c, path: true)],
                ),
              ),
          ] else ...[
            if (offered)
              Card(
                key: const Key('categories-restructure'),
                child: ListTile(
                  leading: const Icon(Icons.account_tree_outlined),
                  title: const Text('New category structure'),
                  subtitle: const Text(
                    'Fewer top-level categories with subcategories. Preview '
                    'first; nothing is deleted.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CategoryRestructureScreen(),
                    ),
                  ),
                ),
              ),
            for (final type in CategoryType.values)
              if (all.any(
                (c) =>
                    c.type == type &&
                    c.parentId == null &&
                    !system.contains(c.id) &&
                    !archived.contains(c.id),
              )) ...[
                SectionLabel(categoryTypeLabel(type)),
                Card(
                  child: Column(
                    children: [
                      for (final c in all)
                        if (c.type == type &&
                            c.parentId == null &&
                            !system.contains(c.id) &&
                            !archived.contains(c.id))
                          tile(c),
                    ],
                  ),
                ),
              ],
            if (shownSystem.isNotEmpty)
              Card(
                key: const Key('categories-system'),
                child: ExpansionTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('System'),
                  subtitle: const Text(
                    'Used by the app to keep the numbers right. Rename them; '
                    'they cannot be deleted or retyped. Each shows once used.',
                  ),
                  children: [for (final c in shownSystem) tile(c)],
                ),
              ),
            if (shownArchived.isNotEmpty)
              Card(
                key: const Key('categories-archived'),
                child: ExpansionTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text('Archived · ${shownArchived.length}'),
                  subtitle: const Text(
                    'Kept with their records; not offered for new ones.',
                  ),
                  children: [
                    for (final c in shownArchived)
                      ListTile(
                        key: Key('archived-${c.id}'),
                        title: Text(
                          byId[c.parentId] == null
                              ? c.name
                              : '${byId[c.parentId]!.name} › ${c.name}',
                        ),
                        trailing: TextButton(
                          key: Key('restore-${c.id}'),
                          onPressed: () => restoreCategory(ref, c.id),
                          child: const Text('Restore'),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One category: its name, and its subcategories with what each held
/// this month, and a field to add another. A subcategory's own id opens
/// its parent.
class CategoryScreen extends ConsumerStatefulWidget {
  const CategoryScreen({required this.categoryId, super.key});

  final int categoryId;

  @override
  ConsumerState<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends ConsumerState<CategoryScreen> {
  final _name = TextEditingController();
  final _field = FocusNode();
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _add(CategoryInfo parent) async {
    final name = cleanCategoryName(_name.text);
    if (name == null) return;
    setState(() => _adding = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await createCategory(
        ref,
        name: name,
        type: parent.type,
        parentId: parent.id,
      );
      _name.clear();
    } on CategoryNameTaken catch (e) {
      messenger.showSnackBar(SnackBar(content: ProblemNote('$e')));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final all = ref.watch(categoryInfosProvider).value;
    final asked = all?.where((c) => c.id == widget.categoryId).firstOrNull;
    final category = asked?.parentId == null
        ? asked
        : all!.where((c) => c.id == asked!.parentId).firstOrNull;
    if (all == null || category == null) {
      return Scaffold(
        appBar: AppBar(),
        body: all == null
            ? const LoadingView()
            : ErrorView(
                'This category is no longer here.',
                onRetry: () => ref.invalidate(categoriesProvider),
              ),
      );
    }
    final rows =
        ref.watch(categoryInfosProvider).value ?? const <CategoryInfo>[];
    final archived = {
      for (final c in rows)
        if (c.archived) c.id,
    };
    final order = {
      for (final (i, c) in inOrder(rows, byId: true).indexed) c.id: i,
    };
    final isSystem = ref.watch(systemCategoryIdsProvider).contains(category.id);
    final subs = [
      for (final c in all)
        if (c.parentId == category.id && !archived.contains(c.id)) c,
    ];
    final month = ref
        .watch(
          categoryBreakdownProvider((
            category.id,
            const InsightsTime.preset(InsightsTimeKind.thisMonth),
          )),
        )
        .value;
    BreakdownRow? rowOf(int? sub) =>
        month?.rows.where((r) => r.subcategoryId == sub).firstOrNull;
    // In the person's order, else the order they were made.
    subs.sort((a, b) => (order[a.id] ?? 0).compareTo(order[b.id] ?? 0));
    String thisMonth(BreakdownRow? row) => '${row?.count ?? 0} this month';
    final muted = theme.textTheme.bodyLarge!.copyWith(color: colors.textMuted);

    return Scaffold(
      appBar: AppBar(
        title: Text(category.name),
        actions: [
          if (!isSystem && !archived.contains(category.id))
            IconButton(
              key: const Key('category-more'),
              tooltip: 'More',
              icon: const Icon(Icons.more_vert),
              onPressed: () => _manage(context, category),
            ),
        ],
      ),
      body: ListView(
        padding: Layout.screenList(context, top: 0),
        children: [
          Text(
            [
              categoryTypeLabel(category.type),
              if (category.isDailySpending) 'Counts toward safe to spend',
            ].join(' · '),
            style: muted,
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Name'),
            subtitle: Text(category.name),
            trailing: IconButton(
              key: const Key('category-rename'),
              tooltip: 'Rename',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(context, category),
            ),
          ),
          SectionLabel(
            'Subcategories',
            trailing: Text(
              'Optional',
              style: theme.textTheme.bodyMedium!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: Text(category.name),
                  subtitle: Text('No subcategory · ${thisMonth(rowOf(null))}'),
                ),
                if (subs.isNotEmpty) const Divider(height: 1),
                for (final sub in subs)
                  ListTile(
                    key: Key('subcategory-${sub.id}'),
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 40,
                      end: 16,
                    ),
                    title: Text(sub.name),
                    subtitle: Text(
                      [
                        thisMonth(rowOf(sub.id)),
                        if (rowOf(sub.id) case final row?)
                          shownMoney(
                            context,
                            row.amountMinor,
                            withCurrency: true,
                          ),
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _subcategory(context, category, sub),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('add-subcategory'),
              onPressed: _field.requestFocus,
              icon: const Icon(Icons.add),
              label: const Text('Add subcategory'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Subcategories are yours to make. A transaction with none '
            'stays plain ${category.name}, and every subcategory still '
            'adds up into ${category.name} in Insights, budgets and Ask.',
            style: theme.textTheme.bodyMedium!.copyWith(
              color: colors.textMuted,
            ),
          ),
          const SectionLabel('Add subcategory'),
          TextField(
            key: const Key('subcategory-name'),
            controller: _name,
            focusNode: _field,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'For example Boda boda',
            ),
            onSubmitted: (_) => _add(category),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('add-to-category'),
            onPressed: _adding ? null : () => _add(category),
            child: Text('Add to ${category.name}'),
          ),
        ],
      ),
    );
  }

  /// Move, merge or archive this category (05 B).
  Future<void> _manage(BuildContext context, CategoryInfo category) async {
    final action = await showAppSheet<String>(
      context: context,
      builder: (context) => SheetBody(
        title: category.name,
        children: [
          ..._moveAndMerge(context, 'category'),
          ListTile(
            key: const Key('category-archive'),
            leading: const Icon(Icons.inventory_2_outlined),
            title: const Text('Archive'),
            subtitle: const Text('Kept with its records; restore any time'),
            onTap: () => Navigator.of(context).pop('archive'),
          ),
        ],
      ),
    );
    if (!context.mounted || action == null) return;
    final navigator = Navigator.of(context);
    var gone = false;
    switch (action) {
      case 'move':
        await moveCategoryFlow(context, ref, category.id);
      case 'merge':
        gone = await mergeCategoryFlow(context, ref, category.id);
      case 'archive':
        gone = await archiveCategoryFlow(context, ref, category.id);
    }
    if (gone) await navigator.maybePop();
  }

  Future<void> _rename(BuildContext context, CategoryInfo category) async {
    final controller = TextEditingController(text: category.name);
    final name = await showAdaptiveDialog<String>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: const Text('Rename'),
        content: Material(
          type: MaterialType.transparency,
          child: TextField(
            key: const Key('category-new-name'),
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
        ),
        actions: [
          DialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          DialogAction(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || cleanCategoryName(name) == null) return;
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await renameCategory(ref, category.id, name);
    } on CategoryNameTaken catch (e) {
      messenger.showSnackBar(SnackBar(content: ProblemNote('$e')));
    }
  }

  Future<void> _subcategory(
    BuildContext context,
    CategoryInfo parent,
    CategoryInfo sub,
  ) async {
    final action = await showAppSheet<String>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              sub.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Rename'),
            onTap: () => Navigator.of(context).pop('rename'),
          ),
          ..._moveAndMerge(context, 'subcategory'),
          ListTile(
            key: const Key('subcategory-delete'),
            leading: const Icon(Icons.delete_outline),
            title: const Text('Delete'),
            subtitle: Text('Its transactions go back to ${parent.name}'),
            onTap: () => Navigator.of(context).pop('delete'),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'rename':
        await _rename(context, sub);
      case 'move':
        await moveCategoryFlow(context, ref, sub.id);
      case 'merge':
        await mergeCategoryFlow(context, ref, sub.id);
      case 'delete':
        final yes = await confirmDelete(
          context,
          title: 'Delete ${sub.name}?',
          body:
              'Its transactions, payees and plans move to ${parent.name}, '
              'and still count there.',
        );
        if (yes) {
          await deleteSubcategory(ref, sub.id);
        }
    }
  }
}

/// The Move and Merge rows of a category's actions; keys start [prefix].
List<Widget> _moveAndMerge(BuildContext context, String prefix) => [
  ListTile(
    key: Key('$prefix-move'),
    leading: const Icon(Icons.drive_file_move_outline),
    title: const Text('Move under another category'),
    onTap: () => Navigator.of(context).pop('move'),
  ),
  ListTile(
    key: Key('$prefix-merge'),
    leading: const Icon(Icons.merge),
    title: const Text('Merge into…'),
    onTap: () => Navigator.of(context).pop('merge'),
  ),
];
