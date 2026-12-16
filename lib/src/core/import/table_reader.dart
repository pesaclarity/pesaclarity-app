import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Rows of a CSV file (RFC 4180: quoted fields, doubled quotes, line
/// breaks inside quotes). A leading byte-order mark is dropped; empty
/// lines are skipped.
List<List<String>> readCsv(String text) {
  final s = text.startsWith('﻿') ? text.substring(1) : text;
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      endCell();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
      endRow();
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// Rows of the first sheet of an Excel workbook (.xlsx), as text. Shared
/// and inline strings and numbers are read; formulas give their cached
/// value. Throws [FormatException] when the file is not a workbook.
List<List<String>> readXlsx(Uint8List bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } on Object {
    throw const FormatException('Not an Excel workbook');
  }
  String? text(String name) {
    final f = archive.findFile(name);
    return f == null ? null : utf8.decode(f.content as List<int>);
  }

  final sheet =
      text('xl/worksheets/sheet1.xml') ??
      (throw const FormatException('Not an Excel workbook'));
  final shared = <String>[];
  final sst = text('xl/sharedStrings.xml');
  if (sst != null) {
    for (final si in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(sst)) {
      shared.add(_runs(si.group(1)!));
    }
  }
  final rows = <List<String>>[];
  final rowRe = RegExp(r'<row\b[^>]*>(.*?)</row>', dotAll: true);
  final cellRe = RegExp(r'<c\b([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true);
  for (final r in rowRe.allMatches(sheet)) {
    final row = <String>[];
    for (final c in cellRe.allMatches(r.group(1)!)) {
      final attrs = c.group(1)!;
      final body = c.group(2) ?? '';
      final ref = RegExp(r'r="([A-Z]+)\d+"').firstMatch(attrs)?.group(1);
      final col = ref == null ? row.length : _column(ref);
      while (row.length < col) {
        row.add('');
      }
      final type = RegExp(r't="(\w+)"').firstMatch(attrs)?.group(1);
      final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body);
      final value = switch (type) {
        's' => shared.elementAtOrNull(int.tryParse(v?.group(1) ?? '') ?? -1),
        'inlineStr' => _runs(body),
        _ => v == null ? '' : _unescape(v.group(1)!),
      };
      row.add(value ?? '');
    }
    if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
  }
  return rows;
}

String _runs(String xml) => _unescape(
  RegExp(
    r'<t\b[^>]*>(.*?)</t>',
    dotAll: true,
  ).allMatches(xml).map((m) => m.group(1)!).join(),
);

int _column(String letters) {
  var n = 0;
  for (final code in letters.codeUnits) {
    n = n * 26 + (code - 64);
  }
  return n - 1;
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// [rows] as CSV text, quoting where needed.
String writeCsv(List<List<String>> rows) => rows
    .map(
      (r) => r
          .map(
            (c) => RegExp(r'[",\r\n]').hasMatch(c)
                ? '"${c.replaceAll('"', '""')}"'
                : c,
          )
          .join(','),
    )
    .join('\r\n');
