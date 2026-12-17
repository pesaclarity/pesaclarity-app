import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/categories/category_info.dart';
import '../../../domain/enums.dart';
import '../../../domain/export/export_tables.dart';
import '../../../shared/adaptive/adaptive.dart' show GroupedSection;
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/category_controls_providers.dart';
import '../application/payee_providers.dart';
import '../application/system_category_providers.dart';

/// The stored row of category [id], when it is still here.
CategoryInfo? _row(WidgetRef ref, int id) =>
    ref.read(categoryInfosProvider).value?.where((c) => c.id == id).firstOrNull;

void _note(ScaffoldMessengerState messenger, String text) =>
    messenger.showSnackBar(SnackBar(content: Text(text)));

void _refused(ScaffoldMessengerState messenger, CategoryChangeRefused e) =>
    messenger.showSnackBar(SnackBar(content: ProblemNote(e.reason)));

/// "Food › Groceries" for a subcategory, else its name.
String _path(CategoryInfo c, Map<int, CategoryInfo> byId) =>
    switch (c.parentId) {
      final p? when byId[p] != null => '${byId[p]!.name} › ${c.name}',
      _ => c.name,
    };

/// Asks where [id] goes (07 B) and moves it. False when nothing moved.
Future<bool> moveCategoryFlow(
  BuildContext context,
  WidgetRef ref,
  int id,
) async {
  final c = _row(ref, id);
  if (c == null) return false;
  final messenger = ScaffoldMessenger.of(context);
  final target = await showAppSheet<_Parent>(
    context: context,
    builder: (_) => _MoveSheet(category: c),
  );
  if (target == null || target.id == c.parentId) return false;
  try {
    await moveCategory(ref, c.id, target.id);
    _note(messenger, 'Moved ${c.name}');
    return true;
  } on CategoryChangeRefused catch (e) {
    _refused(messenger, e);
    return false;
  }
}

/// Archives [id], with Undo. False when it was refused.
Future<bool> archiveCategoryFlow(
  BuildContext context,
  WidgetRef ref,
  int id,
) async {
  final c = _row(ref, id);
  if (c == null) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await archiveCategory(ref, id);
  } on CategoryChangeRefused catch (e) {
    _refused(messenger, e);
    return false;
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text('Archived ${c.name}'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => restoreCategory(ref, id),
      ),
    ),
  );
  return true;
}

/// Picks what [id] merges into, previews it (05 C) and merges, with Undo.
/// False when nothing merged.
Future<bool> mergeCategoryFlow(
  BuildContext context,
  WidgetRef ref,
  int id,
) async {
  final c = _row(ref, id);
  if (c == null) return false;
  final messenger = ScaffoldMessenger.of(context);
  final mergeId = await Navigator.of(
    context,
  ).push<int>(MaterialPageRoute(builder: (_) => CategoryMergeScreen(from: c)));
  if (mergeId == null) return false;
  messenger.showSnackBar(
    SnackBar(
      content: Text('Merged ${c.name}'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => undoCategoryMerge(ref, mergeId),
      ),
    ),
  );
  return true;
}

/// A place a category can go: under [id], or top level with null.
class _Parent {
  const _Parent(this.id);

  final int? id;
}

class _MoveSheet extends ConsumerStatefulWidget {
  const _MoveSheet({required this.category});

  final CategoryInfo category;

  @override
  ConsumerState<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<_MoveSheet> {
  late int? _chosen = widget.category.parentId;

  @override
  Widget build(BuildContext context) {
    final c = widget.category;
    final colors = PesaColors.of(context);
    final muted = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: colors.textMuted);
    final all =
        ref.watch(categoryInfosProvider).value ?? const <CategoryInfo>[];
    final system = ref.watch(systemCategoryIdsProvider);
    final hasChildren = all.any((x) => x.parentId == c.id);
    final isSystem = system.contains(c.id);
    final options =
        inOrder(
          all.where(
            (x) =>
                x.id != c.id &&
                x.type == c.type &&
                !x.archived &&
                !system.contains(x.id),
          ),
        )..sort(
          (a, b) => (a.parentId == null ? 0 : 1) - (b.parentId == null ? 0 : 1),
        );
    String? why(CategoryInfo x) => x.parentId != null
        ? 'Subcategories cannot hold subcategories'
        : isSystem
        ? 'A system category stays top level'
        : hasChildren
        ? 'It has subcategories of its own'
        : null;
    final budget = ref.watch(budgetedThisMonthProvider(c.id)).value ?? 0;
    Widget option(int? id, String name, {String? reason}) {
      final current = id == c.parentId;
      final chosen = id == _chosen;
      return ListTile(
        key: Key('move-to-${id ?? 'top'}'),
        enabled: reason == null,
        title: Text(name),
        subtitle: reason == null ? null : Text(reason),
        selected: chosen,
        trailing: current
            ? Text('current', style: muted)
            : chosen
            ? const Icon(Icons.check)
            : null,
        onTap: reason == null ? () => setState(() => _chosen = id) : null,
      );
    }

    return SheetBody(
      title: 'Move ${c.name} under',
      children: [
        Card(
          child: Column(
            children: [
              for (final x in options) option(x.id, x.name, reason: why(x)),
              option(null, 'Top level'),
            ],
          ),
        ),
        if (budget > 0) ...[
          const SizedBox(height: 8),
          Text(
            'Budget: ${c.name} '
            '${shownMoney(context, budget, withCurrency: true)} this month '
            'moves with it.',
            style: muted,
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('move-confirm'),
          onPressed: _chosen == c.parentId
              ? null
              : () => Navigator.of(context).pop(_Parent(_chosen)),
          child: const Text('Move'),
        ),
      ],
    );
  }
}

/// Categories › one category › Merge into (05 C): where it goes and what
/// moves, before anything does. Pops with the merge id.
class CategoryMergeScreen extends ConsumerStatefulWidget {
  const CategoryMergeScreen({required this.from, super.key});

  final CategoryInfo from;

  @override
  ConsumerState<CategoryMergeScreen> createState() =>
      _CategoryMergeScreenState();
}

class _CategoryMergeScreenState extends ConsumerState<CategoryMergeScreen> {
  int? _into;
  bool _busy = false;

  Future<void> _pick(List<CategoryInfo> all) async {
    final from = widget.from;
    final byId = {for (final c in all) c.id: c};
    final system = ref.read(systemCategoryIdsProvider);
    final hasChildren = all.any((x) => x.parentId == from.id);
    final targets = inOrder(
      all.where(
        (x) =>
            x.id != from.id &&
            x.type == from.type &&
            !x.archived &&
            !system.contains(x.id),
      ),
    );
    String? why(CategoryInfo x) => x.parentId == from.id
        ? 'One of its own subcategories'
        : hasChildren && x.parentId != null
        ? 'Its subcategories need a top-level category'
        : null;
    final picked = await showAppSheet<int>(
      context: context,
      builder: (context) => SheetBody(
        title: 'Merge ${from.name} into',
        children: [
          if (targets.isEmpty)
            Text(
              'No other ${categoryTypeLabel(from.type).toLowerCase()} '
              'category to merge into.',
            )
          else
            Card(
              child: Column(
                children: [
                  for (final x in targets)
                    ListTile(
                      key: Key('merge-into-${x.id}'),
                      enabled: why(x) == null,
                      title: Text(_path(x, byId)),
                      subtitle: why(x) == null ? null : Text(why(x)!),
                      onTap: () => Navigator.of(context).pop(x.id),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked != null) setState(() => _into = picked);
  }

  Future<void> _merge() async {
    final into = _into;
    if (into == null) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      navigator.pop(await mergeCategory(ref, widget.from.id, into));
    } on CategoryChangeRefused catch (e) {
      _refused(messenger, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.from;
    final colors = PesaColors.of(context);
    final all =
        ref.watch(categoryInfosProvider).value ?? const <CategoryInfo>[];
    final byId = {for (final c in all) c.id: c};
    final into = _into == null ? null : byId[_into];
    final preview = ref.watch(mergePreviewProvider(from.id)).value;
    String count(int n, String one, String many) =>
        n == 1 ? '1 $one' : '$n $many';
    return Scaffold(
      appBar: AppBar(title: Text('Merge ${from.name}')),
      body: ListView(
        padding: Layout.screenList(context, top: 0),
        children: [
          const SectionLabel('Into'),
          Card(
            child: ListTile(
              key: const Key('merge-into'),
              title: Text(
                into == null ? 'Choose a category' : _path(into, byId),
              ),
              trailing: Icon(into == null ? Icons.chevron_right : Icons.check),
              onTap: () => _pick(all),
            ),
          ),
          const SectionLabel('Preview'),
          if (preview == null)
            const LoadingView()
          else
            GroupedSection(
              children: [
                ListTile(
                  title: const Text('Transactions moved'),
                  subtitle: Text('${preview.transactions}'),
                ),
                ListTile(
                  title: const Text('Payee defaults moved'),
                  subtitle: Text('${preview.payees}'),
                ),
                ListTile(
                  title: const Text('Budget lines moved'),
                  subtitle: Text(
                    preview.budgetLines == 0
                        ? '0'
                        : '${count(preview.budgetLines, 'line', 'lines')} · '
                              '${shownMoney(context, preview.budgetedMinor, withCurrency: true)}',
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          Text(
            '${from.name} is archived, not deleted, and its subcategories '
            'follow. Every total stays the same. Undo right after merging.',
            style: TextStyle(color: colors.textMuted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('merge-confirm'),
            onPressed: into == null || _busy ? null : _merge,
            child: const Text('Merge'),
          ),
        ],
      ),
    );
  }
}

/// Categories › Reorganise (07 A): drag to reorder within each level, tap
/// to move. System categories keep their place.
class CategoryReorganiseScreen extends ConsumerStatefulWidget {
  const CategoryReorganiseScreen({super.key});

  @override
  ConsumerState<CategoryReorganiseScreen> createState() =>
      _CategoryReorganiseScreenState();
}

class _CategoryReorganiseScreenState
    extends ConsumerState<CategoryReorganiseScreen> {
  /// Orders just written, per sibling group, so a drop does not jump back
  /// before the stored order comes through.
  final _pending = <String, List<int>>{};

  List<CategoryInfo> _ordered(String group, List<CategoryInfo> items) {
    final pending = _pending[group];
    if (pending == null) return items;
    final index = {for (final (i, id) in pending.indexed) id: i};
    return [...items]..sort(
      (a, b) => (index[a.id] ?? 1 << 20).compareTo(index[b.id] ?? 1 << 20),
    );
  }

  Future<void> _reorder(
    String group,
    List<CategoryInfo> items,
    int from,
    int to,
  ) async {
    final ids = [for (final c in items) c.id];
    ids.insert(to, ids.removeAt(from));
    setState(() => _pending[group] = ids);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await reorderCategories(ref, ids);
    } on Object {
      if (mounted) setState(() => _pending.remove(group));
      messenger.showSnackBar(
        const SnackBar(content: ProblemNote('The order could not be saved.')),
      );
    }
  }

  Widget _group(
    String group,
    List<CategoryInfo> items,
    Widget Function(CategoryInfo c, int index) row,
  ) => ReorderableListView(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    buildDefaultDragHandles: false,
    onReorderItem: (from, to) => _reorder(group, items, from, to),
    children: [
      for (final (i, c) in items.indexed)
        KeyedSubtree(key: ValueKey('reorganise-${c.id}'), child: row(c, i)),
    ],
  );

  Widget _tile(CategoryInfo c, int index, {required bool sub}) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      key: Key('reorganise-row-${c.id}'),
      contentPadding: EdgeInsetsDirectional.only(start: sub ? 40 : 16, end: 4),
      leading: sub ? const Icon(Icons.subdirectory_arrow_right) : null,
      title: Text(c.name),
      onTap: () => moveCategoryFlow(context, ref, c.id),
      trailing: ReorderableDragStartListener(
        index: index,
        child: Semantics(
          label: 'Drag ${c.name}',
          child: SizedBox.square(
            key: Key('reorganise-handle-${c.id}'),
            dimension: Layout.minTouch,
            child: const Icon(Icons.drag_handle),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final async = ref.watch(categoryInfosProvider);
    final all = async.value;
    final appBar = AppBar(title: const Text('Reorganise'));
    if (all == null) {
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
    final system = ref.watch(systemCategoryIdsProvider);
    final live = inOrder(
      all.where((c) => !c.archived && !system.contains(c.id)),
    );
    List<CategoryInfo> childrenOf(int id) => _ordered(
      'sub-$id',
      inOrder(live.where((c) => c.parentId == id), byId: true),
    );
    return Scaffold(
      appBar: appBar,
      body: ListView(
        padding: Layout.screenList(context, top: 0),
        children: [
          Text(
            'Drag to reorder · tap to move',
            style: Theme.of(context).textTheme.bodyLarge!
                .copyWith(color: colors.textMuted),
          ),
          for (final type in CategoryType.values)
            if (live.any((c) => c.type == type && c.parentId == null)) ...[
              SectionLabel(categoryTypeLabel(type)),
              Card(
                clipBehavior: Clip.antiAlias,
                child: _group(
                  'top-${type.name}',
                  _ordered('top-${type.name}', [
                    for (final c in live)
                      if (c.type == type && c.parentId == null) c,
                  ]),
                  (c, i) {
                    final subs = childrenOf(c.id);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _tile(c, i, sub: false),
                        if (subs.isNotEmpty)
                          _group(
                            'sub-${c.id}',
                            subs,
                            (s, j) => _tile(s, j, sub: true),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          const SizedBox(height: 8),
          Text(
            'Subcategories stay under their category. System categories '
            'keep their place.',
            style: TextStyle(color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
