import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../routing/app_router.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../application/storage_providers.dart';

/// Profile › Storage (mockup 19): what the app keeps on this phone, what
/// clearing each part does, and safe housekeeping. Clearing only ever
/// touches files the app can make again.
class StorageScreen extends ConsumerWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(storageProvider);
    final view = loaded.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Storage')),
      body: view == null
          ? loaded.hasError
                ? ErrorView(
                    'Storage could not be read.',
                    onRetry: () => ref.invalidate(storageProvider),
                  )
                : const LoadingView()
          : _Body(view),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.view);

  final StorageView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    final actions = ref.read(storageActionsProvider);
    final free = view.freeBytes;
    final copies = view.of(StorageKind.preUpdateCopy).toList();
    final models = view.of(StorageKind.askModel).toList();
    final cache = view.bytesOf(StorageKind.cache);
    return LedgerPageList(
      lazy: false,
      top: 0,
      children: [
        KeyedSubtree(
          key: const Key('storage-used'),
          child: LedgerHero(
            label: 'On this phone',
            text: formatBytes(view.usedBytes),
            caption: free == null
                ? null
                : 'Phone free space: ${formatBytes(free)}',
          ),
        ),
        if (isLowOnSpace(free))
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ledgerGutter,
              12,
              ledgerGutter,
              0,
            ),
            child: Notice(
              'Your phone is low on space. Below 500 MB, backups and Ask '
              'model downloads wait. Clearing the cache frees '
              '${formatBytes(cache)}.',
              tone: Tone.warning,
              key: const Key('storage-low'),
            ),
          ),
        const SizedBox(height: 12),
        ...ledgerGroup([
          for (final db in view.of(StorageKind.moneyData))
            _Row(
              icon: Icons.storage_outlined,
              title: db.space == 'personal'
                  ? 'Your money data'
                  : 'Money data: space ${db.space}',
              size: db.bytes,
              detail:
                  'Accounts, transactions, plans and invoices. It is your '
                  "records, so it can't be cleared here.",
            ),
          _Row(
            icon: Icons.receipt_long_outlined,
            title: 'Receipts and documents',
            size: view.documentsBytes,
            detail:
                '${view.documentsCount} files, kept with your money data '
                'and in its backups. Clearing never touches them.',
          ),
          for (final c in copies)
            _Row(
              key: const Key('storage-copy'),
              icon: Icons.history,
              title: 'Pre-update copy',
              size: c.bytes,
              detail: view.copyFlagged
                  ? 'Taken before the last update. Kept because a check '
                        'after the update found something to look at.'
                  : 'Taken before the last update. Kept until 3 good '
                        'starts (${view.copyStarts} of 3 so far), then '
                        'removed by itself.',
              action: 'Remove now',
              onAction: () => _removeCopy(context, ref),
            ),
          _Row(
            icon: Icons.cloud_outlined,
            title: 'Backups kept on phone',
            size: view.bytesOf(StorageKind.backups),
            detail:
                'Copies made to share. Your other backups are not '
                'affected.',
          ),
          _Row(
            icon: Icons.file_download_outlined,
            title: 'Exports and shared PDFs',
            size: view.bytesOf(StorageKind.exports),
            detail:
                'Invoice packages and reports you shared. They can be '
                'made again.',
          ),
          _Row(
            key: const Key('storage-cache'),
            icon: Icons.inventory_2_outlined,
            title: 'Cache and temporary files',
            size: cache,
            detail:
                'Previews, picked statements, partial downloads. '
                'Made again when needed.',
            action: 'Clear',
            onAction: () => _clear(context, ref),
          ),
        ]),
        if (models.isNotEmpty)
          ...ledgerGroup(
            title: 'Ask models',
            [
              for (final m in models)
                _Row(
                  icon: Icons.auto_awesome_outlined,
                  title: m.name,
                  size: m.bytes,
                  action: 'Remove',
                  onAction: () async {
                    await actions.removeModel(m);
                  },
                ),
            ],
            footer:
                'Removing a model stops Ask answering offline with it '
                'until you download it again.',
          ),
        ...ledgerGroup(title: 'Clean up', [
          SwitchListTile.adaptive(
            key: const Key('storage-auto-clear'),
            title: const Text('Clear cache automatically'),
            subtitle: Text(
              'When it passes 200 MB. Never touches money data, receipts '
              'or backups.',
              style: muted,
            ),
            value: ref.watch(autoClearCacheProvider).value ?? true,
            onChanged: actions.setAutoClear,
          ),
        ]),
      ],
    );
  }

  Future<void> _removeCopy(BuildContext context, WidgetRef ref) async {
    final yes = await confirmDelete(
      context,
      title: 'Remove the pre-update copy?',
      body: view.copyFlagged
          ? 'A check after the last update found something to look at. '
                'Without this copy you cannot go back to how your data was '
                'before the update.'
          : 'You will not be able to go back to how your data was before '
                'the last update.',
      action: 'Remove',
    );
    if (yes) await ref.read(storageActionsProvider).removePreUpdateCopy();
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final freed = await showAppSheet<int>(
      context: context,
      builder: (_) => _ClearSheet(view),
    );
    if (freed != null && context.mounted) {
      showNote(context, 'Cleared ${formatBytes(freed)}.');
    }
  }
}

class _ClearSheet extends ConsumerStatefulWidget {
  const _ClearSheet(this.view);

  final StorageView view;

  @override
  ConsumerState<_ClearSheet> createState() => _ClearSheetState();
}

class _ClearSheetState extends ConsumerState<_ClearSheet> {
  bool _exports = false;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final plan = clearPlan(widget.view.items, now: now, oldExports: _exports);
    final old = clearPlan(
      widget.view.of(StorageKind.exports),
      now: now,
      oldExports: true,
    );
    return SheetBody(
      title: 'Clear cache and temporary files',
      subtitle:
          'Frees ${formatBytes(totalBytes(plan))}. Your money data, receipts '
          'and backups are not touched.',
      children: [
        CheckboxListTile.adaptive(
          key: const Key('storage-old-exports'),
          contentPadding: EdgeInsets.zero,
          value: _exports,
          onChanged: (v) => setState(() => _exports = v ?? false),
          title: const Text('Also clear exports older than 30 days'),
          subtitle: Text(
            '${old.length} files, ${formatBytes(totalBytes(old))}. You can '
            'export them again; anything you already sent is unaffected.',
          ),
        ),
        const SizedBox(height: 8),
        const Notice(
          'Nothing you entered is removed. The pre-update copy and Ask '
          'models have their own Remove buttons.',
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('storage-clear'),
          onPressed: () async {
            final freed = await ref
                .read(storageActionsProvider)
                .clearCache(oldExports: _exports);
            if (context.mounted) Navigator.of(context).pop(freed);
          },
          child: Text('Clear ${formatBytes(totalBytes(plan))}'),
        ),
      ],
    );
  }
}

/// A part of the app's storage: its name, what clearing it does, and its
/// size, with its own button where it can go.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.size,
    this.detail,
    this.action,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final int size;
  final String? detail;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return ListTile(
      leading: Icon(icon),
      title: Text(
        title,
        style: theme.textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (detail != null)
            Text(
              detail!,
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LedgerChip(label: action!, onPressed: onAction),
            ),
        ],
      ),
      trailing: Text(
        formatBytes(size),
        style: AppTypography.rowAmount(theme.colorScheme.onSurface),
      ),
    );
  }
}

/// Clears the cache once a start when it passed 200 MB and the person
/// allows it. Shows nothing; best effort.
class CacheClearOnStart extends ConsumerStatefulWidget {
  const CacheClearOnStart({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<CacheClearOnStart> createState() => _CacheClearOnStartState();
}

class _CacheClearOnStartState extends ConsumerState<CacheClearOnStart> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // Only once the app is unlocked and open: the setting lives in the
    // database, which stays shut until then.
    ref.listenManual(launchGateProvider, (_, gate) {
      if (!(gate.value ?? false) || _done) return;
      _done = true;
      ref
          .read(storageActionsProvider)
          .autoClearIfDue()
          .then<void>((_) {}, onError: (Object _) {});
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
