// CSV and XLSX reading for imports (doc 07 V2). Synthetic data.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/export/export_table.dart';
import 'package:pesaclarity/src/core/export/xlsx_encoder.dart';
import 'package:pesaclarity/src/core/import/table_reader.dart';

void main() {
  test('CSV: quotes, doubled quotes, line breaks, BOM and blank lines', () {
    expect(
      readCsv(
        '﻿Name,Notes\r\n"Kito, Ltd","Said ""hi""\nthen left"\n\n'
        'Plain,x',
      ),
      [
        ['Name', 'Notes'],
        ['Kito, Ltd', 'Said "hi"\nthen left'],
        ['Plain', 'x'],
      ],
    );
  });

  test('CSV round trip through writeCsv', () {
    final rows = [
      ['a', 'b,c', 'd"e'],
      ['1', '', 'line\nbreak'],
    ];
    expect(readCsv(writeCsv(rows)), rows);
  });

  test('XLSX: shared and inline strings, numbers and gaps', () {
    const sheet = '''
<worksheet><sheetData>
<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t>Due days</t></is></c></row>
<row r="2"><c r="A2" t="s"><v>1</v></c><c r="C2"><v>30</v></c></row>
</sheetData></worksheet>''';
    const sst =
        '<sst><si><t>Name</t></si><si><r><t>Kito </t></r><r><t>&amp; Co</t></r></si></sst>';
    final a = Archive()
      ..add(ArchiveFile.bytes('xl/worksheets/sheet1.xml', utf8.encode(sheet)))
      ..add(ArchiveFile.bytes('xl/sharedStrings.xml', utf8.encode(sst)));
    expect(readXlsx(Uint8List.fromList(ZipEncoder().encodeBytes(a))), [
      ['Name', '', 'Due days'],
      ['Kito & Co', '', '30'],
    ]);
  });

  test('XLSX written by the app reads back', () {
    final bytes = encodeXlsx(
      ExportWorkbook(
        title: 'Clients',
        tables: [
          ExportTable(
            title: 'Clients',
            columns: const ['Name', 'Email'],
            rows: const [
              ['Kito Labs', 'a@example.com'],
            ],
          ),
        ],
      ),
    );
    final rows = readXlsx(bytes);
    expect(rows.first, ['Name', 'Email']);
    expect(rows.last, ['Kito Labs', 'a@example.com']);
  });

  test('a file that is not a workbook is refused', () {
    expect(
      () => readXlsx(Uint8List.fromList(utf8.encode('Name,Email'))),
      throwsFormatException,
    );
  });
}
