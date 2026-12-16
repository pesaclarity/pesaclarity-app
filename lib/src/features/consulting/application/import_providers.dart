import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/import/table_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/contact_import_repository.dart';
import '../../../domain/consulting/contact_import.dart';
import '../data/import_file_picker.dart';
import 'client_providers.dart';
import 'timesheet_providers.dart' show consultingClientsProvider;
import 'vendor_providers.dart';

export '../../../domain/consulting/contact_import.dart';

typedef ImportBatchRow = ImportBatchRecord;

/// A file read for import: its rows (header first) and where it came from.
class ImportFile {
  const ImportFile({
    required this.name,
    required this.format,
    required this.hash,
    required this.rows,
    this.sameAs,
  });

  final String name;
  final String format;
  final String hash;
  final List<List<String>> rows;

  /// An earlier import of the same file that is still in place.
  final ImportBatchRow? sameAs;
}

/// Asks for a file and reads it. Null when the person backed out. Throws
/// [FormatException] when it cannot be read.
Future<ImportFile?> pickImportFile(WidgetRef ref) async {
  final picked = await ref.read(importFilePickerProvider).pick();
  if (picked == null) return null;
  final xlsx = picked.name.toLowerCase().endsWith('.xlsx');
  final rows = xlsx
      ? readXlsx(picked.bytes)
      : readCsv(utf8.decode(picked.bytes, allowMalformed: true));
  if (rows.length < 2) {
    throw const FormatException('The file has no rows under its header');
  }
  final repo = ref.read(contactImportRepositoryProvider);
  final hash = ContactImportRepository.hashOf(picked.bytes);
  return ImportFile(
    name: picked.name,
    format: xlsx ? 'xlsx' : 'csv',
    hash: hash,
    rows: rows,
    sameAs: await repo.sameFile(hash),
  );
}

/// The records an import of [target] could match.
final importExistingProvider =
    FutureProvider.family<List<ExistingContact>, ImportTarget>(
      (ref, target) =>
          ref.watch(contactImportRepositoryProvider).existing(target),
    );

/// Committed imports, newest first.
final importBatchesProvider = FutureProvider<List<ImportBatchRow>>(
  (ref) => ref.watch(contactImportRepositoryProvider).batches(),
);

/// The template for [target] as CSV text.
String importTemplateCsv(ImportTarget target) => writeCsv(target.template);

/// Commits [rows] and returns the batch id.
Future<int> commitImport(
  WidgetRef ref, {
  required ImportTarget target,
  required ImportFile file,
  required Map<ImportField, int> mapping,
  required List<PreviewRow> rows,
}) async {
  final id = await ref
      .read(contactImportRepositoryProvider)
      .commit(
        target: target,
        fileName: file.name,
        fileHash: file.hash,
        format: file.format,
        mapping: mapping,
        rows: rows,
        at: ref.read(clockProvider)(),
      );
  _refresh(ref);
  return id;
}

/// Undoes import [id].
Future<void> undoImport(WidgetRef ref, int id) async {
  await ref
      .read(contactImportRepositoryProvider)
      .undo(id, at: ref.read(clockProvider)());
  _refresh(ref);
}

void _refresh(WidgetRef ref) {
  ref
    ..invalidate(importBatchesProvider)
    ..invalidate(importExistingProvider)
    ..invalidate(vendorListProvider)
    ..invalidate(clientListProvider)
    ..invalidate(consultingClientsProvider);
}
