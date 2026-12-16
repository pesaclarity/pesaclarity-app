import 'kra_pin.dart';

/// What an import adds to: clients or vendors (doc 07 V2).
enum ImportTarget {
  clients('Clients'),
  vendors('Vendors');

  const ImportTarget(this.label);

  final String label;

  /// The fields a row can fill, in template order. `name` is required.
  List<ImportField> get fields => switch (this) {
    clients => const [
      ImportField.name,
      ImportField.kraPin,
      ImportField.email,
      ImportField.phone,
      ImportField.address,
      ImportField.currency,
      ImportField.dueDays,
      ImportField.notes,
    ],
    vendors => const [
      ImportField.name,
      ImportField.kind,
      ImportField.kraPin,
      ImportField.email,
      ImportField.phone,
      ImportField.website,
      ImportField.currency,
      ImportField.notes,
    ],
  };

  /// The template's header row and one synthetic example row.
  List<List<String>> get template => [
    [for (final f in fields) f.label],
    [
      for (final f in fields)
        switch (f) {
          ImportField.name => this == clients ? 'Example Ltd' : 'Example host',
          ImportField.kraPin => 'P000000000X',
          ImportField.email => 'accounts@example.com',
          ImportField.currency => 'KES',
          ImportField.dueDays => '30',
          ImportField.kind => 'cloud',
          _ => '',
        },
    ],
  ];
}

/// A field a column can map to; `column` is the database column.
enum ImportField {
  name('Name', 'name', ['name', 'client', 'vendor', 'supplier', 'company']),
  kraPin('KRA PIN', 'kra_pin', ['kra pin', 'pin', 'kra', 'tax pin']),
  email('Email', 'email', ['email', 'e-mail', 'mail']),
  phone('Phone', 'phone', ['phone', 'mobile', 'tel', 'telephone']),
  address('Address', 'address', ['address', 'location']),
  website('Website', 'website', ['website', 'web', 'url', 'site']),
  currency('Currency', 'default_currency', ['currency', 'ccy']),
  dueDays('Due days', 'default_due_days', ['due days', 'terms', 'due']),
  kind('Kind', 'kind', ['kind', 'type', 'category']),
  notes('Notes', 'notes', ['notes', 'note', 'comments']);

  const ImportField(this.label, this.column, this.aliases);

  final String label;
  final String column;
  final List<String> aliases;
}

/// What the commit does with a row.
enum RowAction { add, merge, skip, error }

/// Column index for each field, guessed from the header row by name.
Map<ImportField, int> guessMapping(ImportTarget target, List<String> header) {
  final out = <ImportField, int>{};
  final names = [for (final h in header) h.trim().toLowerCase()];
  for (final f in target.fields) {
    final i = names.indexWhere(
      (n) => n == f.label.toLowerCase() || f.aliases.contains(n),
    );
    if (i >= 0 && !out.values.contains(i)) out[f] = i;
  }
  return out;
}

/// An existing record a row may match.
class ExistingContact {
  const ExistingContact({
    required this.id,
    required this.name,
    this.kraPin,
    this.values = const {},
  });

  final int id;
  final String name;
  final String? kraPin;

  /// Current values by database column; null or missing when empty.
  final Map<String, Object?> values;
}

/// One data row of the file, as the preview shows it.
class PreviewRow {
  const PreviewRow({
    required this.rowNumber,
    required this.values,
    required this.action,
    this.matchId,
    this.matchName,
    this.error,
  });

  /// 1-based, counting the header as row 1.
  final int rowNumber;

  /// Clean values by database column (empty fields left out).
  final Map<String, Object?> values;
  final RowAction action;
  final int? matchId;
  final String? matchName;
  final String? error;

  bool get isDuplicate => matchId != null;

  PreviewRow withAction(RowAction a) => PreviewRow(
    rowNumber: rowNumber,
    values: values,
    action: a,
    matchId: matchId,
    matchName: matchName,
    error: error,
  );
}

const _kinds = {'software', 'cloud', 'subcontractor', 'other'};

/// The preview of [rows] (header first) under [mapping]. A row matching an
/// existing record by KRA PIN, or else by name ignoring case, is a
/// duplicate and defaults to merge (fill empty fields only). A row
/// repeating an earlier row of the same file is skipped. A row without a
/// name or with a bad value is an error and is never written.
List<PreviewRow> buildPreview({
  required ImportTarget target,
  required List<List<String>> rows,
  required Map<ImportField, int> mapping,
  required List<ExistingContact> existing,
}) {
  final byPin = {
    for (final e in existing)
      if (e.kraPin != null) e.kraPin!: e,
  };
  final byName = {for (final e in existing) e.name.toLowerCase(): e};
  final seen = <String>{};
  final out = <PreviewRow>[];
  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    String? cell(ImportField f) {
      final i = mapping[f];
      if (i == null || i >= row.length) return null;
      final t = row[i].trim();
      return t.isEmpty ? null : t;
    }

    final values = <String, Object?>{};
    String? error;
    for (final f in target.fields) {
      final raw = cell(f);
      if (raw == null) continue;
      switch (f) {
        case ImportField.kraPin:
          final pin = normalKraPin(raw);
          if (pin != null && !isKraPinShape(pin)) {
            error ??= 'KRA PIN $raw';
          }
          values[f.column] = pin;
        case ImportField.currency:
          final c = raw.toUpperCase();
          if (!RegExp(r'^[A-Z]{3}$').hasMatch(c)) error ??= 'Currency $raw';
          values[f.column] = c;
        case ImportField.dueDays:
          final d = int.tryParse(raw);
          if (d == null || d < 0) error ??= 'Due days $raw';
          values[f.column] = d;
        case ImportField.kind:
          final k = raw.toLowerCase();
          if (!_kinds.contains(k)) error ??= 'Kind $raw';
          values[f.column] = k;
        case ImportField.name:
          values[f.column] = raw.length > 120 ? null : raw;
          if (raw.length > 120) error ??= 'Name longer than 120';
        default:
          values[f.column] = raw;
      }
    }
    final name = values['name'] as String?;
    if (name == null && error == null) error = 'No name';
    if (error != null) {
      out.add(
        PreviewRow(
          rowNumber: r + 1,
          values: values,
          action: RowAction.error,
          error: error,
        ),
      );
      continue;
    }
    final pin = values['kra_pin'] as String?;
    final keys = {?pin, name!.toLowerCase()};
    if (keys.any(seen.contains)) {
      out.add(
        PreviewRow(
          rowNumber: r + 1,
          values: values,
          action: RowAction.skip,
          error: 'Repeats an earlier row',
        ),
      );
      continue;
    }
    seen.addAll(keys);
    final match =
        (pin != null ? byPin[pin] : null) ?? byName[name.toLowerCase()];
    out.add(
      PreviewRow(
        rowNumber: r + 1,
        values: values,
        action: match == null ? RowAction.add : RowAction.merge,
        matchId: match?.id,
        matchName: match?.name,
      ),
    );
  }
  return out;
}

/// The fields a merge fills: those empty on [existing] and given in
/// [incoming]. The name and existing values are never overwritten.
Map<String, Object?> mergeFill(
  Map<String, Object?> existing,
  Map<String, Object?> incoming,
) => {
  for (final MapEntry(:key, :value) in incoming.entries)
    if (key != 'name' && value != null && existing[key] == null) key: value,
};
