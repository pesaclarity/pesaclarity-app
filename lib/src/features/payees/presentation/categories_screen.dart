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
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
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
    final async = ref.watch(categoryInfosProvider);
    final appBar = AppBar(
      title: const Text('Categories'),
      actions: [
        TextButton(
          key: const Key('categories-reorganise'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const CategoryReorganiseScreen(),
            ),
          ),
          child: const Text('Reorder'),
        ),
        const SizedBox(width: 8),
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
    Widget tile(CategoryInfo c, {bool path = false}) => LedgerRow(
      key: Key('categories-${c.id}'),
      title: path && byId[c.parentId] != null
          ? '${byId[c.parentId]!.name} › ${c.name}'
          : c.name,
      subtitle: switch (subs[c.id]) {
        null => null,
        1 => '1 subcategory',
        final n => '$n subcategories',
      },
      onTap: () => context.go(AppRoutes.category(c.id)),
    );
    List<CategoryInfo> ofType(CategoryType type) => [
      for (final c in all)
        if (c.type == type &&
            c.parentId == null &&
            !system.contains(c.id) &&
            !archived.contains(c.id))
          c,
    ];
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
    // Ledger: a search, then each type's categories as lines under its
    // title; System and Archived fold away, as before.
    return Scaffold(
      appBar: appBar,
      body: LedgerPageList(
        top: 0,
        children: [
          LedgerPadded.tiles(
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
          ),
          if (query.isNotEmpty) ...[
            LedgerSection('Found', note: '${found.length}'),
            if (found.isEmpty)
              const LedgerNote('No category by that name.')
            else
              ...ledgerLines([for (final c in found) tile(c, path: true)]),
          ] else ...[
            if (offered)
              LedgerRow(
                key: const Key('categories-restructure'),
                icon: Icons.account_tree_outlined,
                title: 'New category structure',
                subtitle:
                    'Fewer top-level categories with subcategories. Preview '
                    'first; nothing is deleted.',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CategoryRestructureScreen(),
                  ),
                ),
              ),
            for (final type in CategoryType.values)
              if (ofType(type) case final shown when shown.isNotEmpty) ...[
                LedgerSection(categoryTypeLabel(type), note: '${shown.length}'),
                ...ledgerLines([for (final c in shown) tile(c)]),
              ],
            if (shownSystem.isNotEmpty || shownArchived.isNotEmpty)
              const LedgerSection('Others'),
            if (shownSystem.isNotEmpty)
              _Fold(
                key: const Key('categories-system'),
                icon: Icons.lock_outline,
                title: 'System',
                subtitle:
                    'Used by the app to keep the numbers right. Rename them; '
                    'they cannot be deleted or retyped. Each shows once used.',
                children: ledgerLines([for (final c in shownSystem) tile(c)]),
              ),
            if (shownSystem.isNotEmpty && shownArchived.isNotEmpty)
              const LedgerHair(),
            if (shownArchived.isNotEmpty)
              _Fold(
                key: const Key('categories-archived'),
                icon: Icons.inventory_2_outlined,
                title: 'Archived · ${shownArchived.length}',
                subtitle: 'Kept with their records; not offered for new ones.',
                children: ledgerLines([
                  for (final c in shownArchived)
                    LedgerRow(
                      key: Key('archived-${c.id}'),
                      title: byId[c.parentId] == null
                          ? c.name
                          : '${byId[c.parentId]!.name} › ${c.name}',
                      trailing: TextButton(
                        key: Key('restore-${c.id}'),
                        onPressed: () => restoreCategory(ref, c.id),
                        child: const Text('Restore'),
                      ),
                    ),
                ]),
              ),
            const LedgerNote(
              'Open a category to rename, move, merge or archive it.',
              top: 16,
            ),
          ],
        ],
      ),
    );
  }
}

/// A group that folds away, such as System: an icon in a soft circle, its
/// title and what it holds, and its lines once opened.
class _Fold extends StatelessWidget {
  const _Fold({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      childrenPadding: EdgeInsets.zero,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.selected,
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: colors.textMuted),
      ),
      title: Text(
        title,
        style: theme.textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall!.copyWith(color: colors.textMuted),
      ),
      children: [const LedgerHair(), ...children],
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
      // Ledger: what kind it is, its name as a line, and its
      // subcategories as lines under the category itself.
      body: LedgerPageList(
        top: 0,
        children: [
          LedgerNote(
            [
              categoryTypeLabel(category.type),
              if (category.isDailySpending) 'Counts toward safe to spend',
            ].join(' · '),
            top: 0,
          ),
          ListTile(
            title: const Text('Name'),
            subtitle: Text(category.name),
            trailing: IconButton(
              key: const Key('category-rename'),
              tooltip: 'Rename',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(context, category),
            ),
          ),
          const LedgerSection('Subcategories', note: 'Optional'),
          ListTile(
            title: Text(category.name),
            subtitle: Text('No subcategory · ${thisMonth(rowOf(null))}'),
          ),
          for (final sub in subs) ...[
            const Padding(
              padding: EdgeInsetsDirectional.only(
                start: _subStart - ledgerGutter,
              ),
              child: LedgerHair(),
            ),
            ListTile(
              key: Key('subcategory-${sub.id}'),
              contentPadding: const EdgeInsetsDirectional.only(
                start: _subStart,
                end: ledgerGutter,
              ),
              title: Text(sub.name),
              subtitle: Text(
                [
                  thisMonth(rowOf(sub.id)),
                  if (rowOf(sub.id) case final row?)
                    shownMoney(context, row.amountMinor, withCurrency: true),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _subcategory(context, category, sub),
            ),
          ],
          const LedgerHair(),
          LedgerPadded.tiles(
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('add-subcategory'),
                onPressed: _field.requestFocus,
                icon: const Icon(Icons.add),
                label: const Text('Add subcategory'),
              ),
            ),
            top: 4,
          ),
          LedgerNote(
            'Subcategories are yours to make. A transaction with none '
            'stays plain ${category.name}, and every subcategory still '
            'adds up into ${category.name} in Insights, budgets and Ask.',
          ),
          const LedgerSection('Add subcategory'),
          LedgerPadded.tiles(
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
            top: 4,
          ),
          LedgerPadded.tiles(
            FilledButton(
              key: const Key('add-to-category'),
              onPressed: _adding ? null : () => _add(category),
              child: Text('Add to ${category.name}'),
            ),
            top: 12,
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

/// Where a subcategory's line starts: in from the gutter, under its
/// category.
const _subStart = ledgerGutter + 24;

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
