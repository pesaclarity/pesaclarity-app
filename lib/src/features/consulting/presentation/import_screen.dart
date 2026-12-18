import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/import_providers.dart';
import 'more_ledger_parts.dart';

/// Import (doc 07 V2): clients or vendors from a CSV or Excel file.
/// Template, column mapping, preview with duplicates to merge or skip,
/// one commit, and undo for each import.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({this.target = ImportTarget.clients, super.key});

  final ImportTarget target;

  @override
  ConsumerState<ImportScreen> createState() => _ImportState();
}

class _ImportState extends ConsumerState<ImportScreen> {
  late var _target = widget.target;
  ImportFile? _file;
  var _mapping = <ImportField, int>{};
  final _skip = <int>{};
  String? _error;
  int? _done;
  var _busy = false;

  Future<void> _pick() async {
    setState(() => _error = null);
    try {
      final file = await pickImportFile(ref);
      if (file == null || !mounted) return;
      setState(() {
        _file = file;
        _mapping = guessMapping(_target, file.rows.first);
        _skip.clear();
        _done = null;
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  List<PreviewRow> _preview(List<ExistingContact> existing) {
    final file = _file;
    if (file == null || !_mapping.containsKey(ImportField.name)) return [];
    return [
      for (final r in buildPreview(
        target: _target,
        rows: file.rows,
        mapping: _mapping,
        existing: existing,
      ))
        r.action == RowAction.merge && _skip.contains(r.rowNumber)
            ? r.withAction(RowAction.skip)
            : r,
    ];
  }

  Future<void> _commit(List<PreviewRow> rows) async {
    setState(() => _busy = true);
    try {
      final id = await commitImport(
        ref,
        target: _target,
        file: _file!,
        mapping: _mapping,
        rows: rows,
      );
      if (mounted) {
        setState(() {
          _done = id;
          _file = null;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = 'Nothing was imported: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing =
        ref.watch(importExistingProvider(_target)).value ??
        const <ExistingContact>[];
    final rows = _preview(existing);
    final count = {
      for (final a in RowAction.values)
        a: rows.where((r) => r.action == a).length,
    };
    final writes = count[RowAction.add]! + count[RowAction.merge]!;
    final file = _file;
    return Scaffold(
      appBar: AppBar(title: const Text('Import')),
      body: ListView(
        padding: EdgeInsets.only(top: 12, bottom: Layout.listEnd(context)),
        children: [
          const MoreNote(
            'Clients or vendors from a CSV or Excel file. You see every row '
            'before it is saved.',
          ),
          MoreGutter(
            Wrap(
              spacing: 8,
              children: [
                for (final t in ImportTarget.values)
                  ChoiceChip(
                    key: Key('import-target-${t.name}'),
                    label: Text(t.label),
                    selected: _target == t,
                    onSelected: file != null
                        ? null
                        : (_) => setState(() => _target = t),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          MoreGutter(
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: Layout.minTouch,
                    ),
                    child: FilledButton(
                      key: const Key('import-pick'),
                      onPressed: _busy ? null : _pick,
                      child: const Text('Choose file'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: Layout.minTouch,
                    ),
                    child: OutlinedButton(
                      key: const Key('import-template'),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await Clipboard.setData(
                          ClipboardData(text: importTemplateCsv(_target)),
                        );
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Template copied')),
                        );
                      },
                      child: const Text('Template'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ledgerGutter,
                12,
                ledgerGutter,
                0,
              ),
              child: Text(
                _error!,
                key: const Key('import-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_done != null)
            const MoreGutter(
              Notice(
                'Import saved. Undo it below under Imports.',
                key: Key('import-done'),
              ),
              top: 12,
            ),
          if (file != null) ...[
            LedgerSection(file.name, note: '${file.rows.length - 1} rows'),
            if (file.sameAs != null)
              const MoreNote('This file was imported before.'),
            Column(
              key: const Key('import-mapping'),
              children: hairlined([
                for (final f in _target.fields)
                  // The column choice drops below the label when large
                  // text leaves no room beside it.
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ledgerGutter,
                      vertical: 4,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Text(f.label),
                          DropdownButton<int?>(
                            key: Key('import-map-${f.name}'),
                            value: _mapping[f],
                            underline: const SizedBox.shrink(),
                            items: [
                              const DropdownMenuItem(child: Text('Not used')),
                              for (final (i, h) in file.rows.first.indexed)
                                DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                    h.isEmpty ? 'Column ${i + 1}' : h,
                                  ),
                                ),
                            ],
                            onChanged: (v) => setState(() {
                              _mapping = {..._mapping}..remove(f);
                              if (v != null) _mapping[f] = v;
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
              ]),
            ),
            if (!_mapping.containsKey(ImportField.name))
              const MoreNote('Choose the column with the name.')
            else ...[
              const LedgerSection('Preview'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
                child: Text(
                  [
                    '${count[RowAction.add]} new',
                    '${count[RowAction.merge]} to merge',
                    '${count[RowAction.skip]} skipped',
                    '${count[RowAction.error]} with errors',
                  ].join(' · '),
                  key: const Key('import-counts'),
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: PesaColors.of(context).textMuted),
                ),
              ),
              Column(
                key: const Key('import-preview'),
                children: hairlined([for (final r in rows) _rowTile(r)]),
              ),
              MoreGutter(
                SizedBox(
                  height: Layout.minTouch,
                  child: FilledButton(
                    key: const Key('import-commit'),
                    onPressed: _busy || writes == 0
                        ? null
                        : () => _commit(rows),
                    child: Text('Import $writes rows'),
                  ),
                ),
                top: 12,
              ),
            ],
          ],
          const LedgerSection('Imports'),
          const _History(),
        ],
      ),
    );
  }

  Widget _rowTile(PreviewRow r) {
    final name = r.values['name'] as String? ?? '';
    final (tag, tone) = switch (r.action) {
      RowAction.add => ('New', Tone.info),
      RowAction.merge => ('Merge', Tone.info),
      RowAction.skip => ('Skip', Tone.info),
      RowAction.error => ('Error', Tone.warning),
    };
    final detail = [
      'Row ${r.rowNumber}',
      if (r.matchName != null) 'matches ${r.matchName}',
      ?r.error,
    ].join(' · ');
    return LedgerRow(
      key: Key('import-row-${r.rowNumber}'),
      title: name.isEmpty ? 'No name' : name,
      subtitle: detail,
      trailing: r.isDuplicate
          ? TextButton(
              key: Key('import-toggle-${r.rowNumber}'),
              onPressed: () => setState(() {
                if (!_skip.remove(r.rowNumber)) _skip.add(r.rowNumber);
              }),
              child: Text(r.action == RowAction.merge ? 'Skip' : 'Merge'),
            )
          : Tag(tag, tone: tone),
    );
  }
}

class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final batches = ref.watch(importBatchesProvider).value ?? const [];
    if (batches.isEmpty) return const MoreNote('No imports yet.');
    return Column(
      children: hairlined([
        for (final b in batches)
          LedgerRow(
            key: Key('import-batch-${b.id}'),
            icon: Icons.upload_file_outlined,
            title: b.fileName,
            subtitle:
                '${b.added} new · ${b.merged} merged · ${b.skipped} skipped'
                '${b.undoneAt != null ? ' · undone' : ''}',
            trailing: b.undoneAt != null
                ? null
                : TextButton(
                    key: Key('import-undo-${b.id}'),
                    onPressed: () => undoImport(ref, b.id),
                    child: const Text('Undo'),
                  ),
          ),
      ], indent: true),
    );
  }
}
