import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../database/app_database.dart';

/// A fingerprint of every column of every row in [tables], after [extra]
/// (such as the space kind): when it is unchanged, whatever is posted from
/// those tables is too; any edit to a row, whatever its count or id,
/// changes it.
Future<String> tablesFingerprint(
  AppDatabase db,
  List<String> tables, {
  List<String> extra = const [],
}) async {
  final all = StringBuffer();
  void add(String text) => all
    ..write(text)
    ..write('\u0000');
  extra.forEach(add);
  for (final table in tables) {
    add('table=$table');
    for (final row
        in await db.customSelect('SELECT * FROM $table ORDER BY rowid').get()) {
      add(jsonEncode(row.data, toEncodable: (v) => '$v'));
    }
  }
  return sha256.convert(utf8.encode(all.toString())).toString();
}
