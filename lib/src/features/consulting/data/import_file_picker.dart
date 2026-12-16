import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A CSV or Excel file the person picked, held in memory.
class PickedTable {
  const PickedTable({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Opens the system file picker for one CSV or Excel file.
abstract interface class ImportFilePicker {
  /// The picked file, or null if the person backed out.
  Future<PickedTable?> pick();
}

class SystemImportFilePicker implements ImportFilePicker {
  static const _types = XTypeGroup(
    label: 'CSV or Excel',
    extensions: ['csv', 'xlsx'],
    mimeTypes: [
      'text/csv',
      'text/comma-separated-values',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ],
    uniformTypeIdentifiers: ['public.comma-separated-values-text'],
  );

  @override
  Future<PickedTable?> pick() async {
    final file = await openFile(acceptedTypeGroups: const [_types]);
    if (file == null) return null;
    return PickedTable(name: file.name, bytes: await file.readAsBytes());
  }
}

final importFilePickerProvider = Provider<ImportFilePicker>(
  (ref) => SystemImportFilePicker(),
);
