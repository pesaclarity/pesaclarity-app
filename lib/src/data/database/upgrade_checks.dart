import 'dart:convert';

import 'package:drift/drift.dart';

/// The app setting naming what an upgrade step left in a setting (or in
/// `rate_snapshots`) rather than lose it: `{"kept": ["<name>: <why>"]}`,
/// where why is `conflict` (the table says otherwise), `unparsable` (an
/// entry the app could not read) or `unstorable` (a rate the exact store
/// cannot hold). Names only, never a value or amount.
const upgradeLeftoversKey = 'upgrade.leftovers.v1';

/// The names saved as [upgradeLeftoversKey]'s [value]; empty for none.
Set<String> upgradeLeftovers(String? value) {
  if (value == null) return {};
  try {
    return switch (jsonDecode(value)) {
      {'kept': final List<Object?> kept} => {
        for (final name in kept)
          if (name is String) name,
      },
      _ => {},
    };
  } on FormatException {
    return {};
  }
}

/// Figures read before and after an upgrade to show it changed no money
/// (docs/audit/17-upgrade-safety.md): each account's balance in minor
/// units, the number of rows in the main tables and the journal's total
/// per currency. Income totals are not compared: an upgrade may sort
/// income again on purpose, which moves money between categories, never
/// between accounts.
class UpgradeFigures {
  const UpgradeFigures({
    required this.balances,
    required this.counts,
    required this.journal,
    this.leftovers = const {},
  });

  /// Account id → inflows less outflows, in the account's minor units.
  final Map<int, int> balances;

  /// Table → rows.
  final Map<String, int> counts;

  /// Currency → the journal's postings summed (zero when balanced); empty
  /// before the journal existed.
  final Map<String, int> journal;

  /// What upgrade steps left in settings rather than lose it, by name
  /// ([upgradeLeftoversKey]).
  final Set<String> leftovers;

  /// The tables whose rows an upgrade must keep.
  static const tables = [
    'accounts',
    'transactions',
    'invoices',
    'invoice_payments',
    'debts',
    'goals',
    'hour_entries',
  ];

  /// Reads [db] as it is, on any schema version: a table or column that
  /// is not there yet is left out.
  static Future<UpgradeFigures> read(GeneratedDatabase db) async {
    Future<Set<String>> columns(String table) async => {
      for (final r in await db.customSelect('PRAGMA table_info($table)').get())
        r.read<String>('name'),
    };
    final counts = <String, int>{};
    for (final t in tables) {
      if ((await columns(t)).isEmpty) continue;
      counts[t] =
          (await db.customSelect('SELECT count(*) AS n FROM $t').getSingle())
              .read<int>('n');
    }
    final balances = <int, int>{};
    final tx = await columns('transactions');
    if (tx.containsAll(['account_id', 'amount_minor', 'direction'])) {
      for (final r
          in await db
              .customSelect(
                "SELECT account_id AS a, sum(CASE direction WHEN 'inflow' THEN "
                'amount_minor ELSE -amount_minor END) AS b FROM transactions '
                'GROUP BY account_id',
              )
              .get()) {
        balances[r.read<int>('a')] = r.read<int>('b');
      }
    }
    final journal = <String, int>{};
    if ((await columns('postings')).contains('currency')) {
      for (final r
          in await db
              .customSelect(
                'SELECT currency AS c, sum(amount_minor) AS s FROM postings '
                'GROUP BY currency',
              )
              .get()) {
        journal[r.read<String>('c')] = r.read<int>('s');
      }
    }
    var leftovers = <String>{};
    if ((await columns('app_settings')).containsAll(['key', 'value'])) {
      final row = await db
          .customSelect(
            'SELECT value FROM app_settings WHERE key = ?',
            variables: [Variable.withString(upgradeLeftoversKey)],
          )
          .getSingleOrNull();
      leftovers = upgradeLeftovers(row?.read<String>('value'));
    }
    return UpgradeFigures(
      balances: balances,
      counts: counts,
      journal: journal,
      leftovers: leftovers,
    );
  }

  /// What differs in [after], named without any amount: "balance of
  /// account 3", "rows in transactions", "journal in KES", and each thing
  /// an upgrade step newly left in a setting, as "kept currency.rates:
  /// unstorable". A table or journal that did not exist before is not
  /// compared.
  List<String> differences(UpgradeFigures after) => [
    for (final id in {...balances.keys, ...after.balances.keys})
      if ((balances[id] ?? 0) != (after.balances[id] ?? 0))
        'balance of account $id',
    for (final MapEntry(key: t, value: n) in counts.entries)
      if (after.counts[t] != n) 'rows in $t',
    for (final MapEntry(key: c, value: s) in journal.entries)
      if ((after.journal[c] ?? 0) != s) 'journal in $c',
    for (final name in after.leftovers)
      if (!leftovers.contains(name)) 'kept $name',
  ];
}
