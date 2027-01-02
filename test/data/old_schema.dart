// Takes a current database back to an older schema version, as the
// upgrade tests know how (test/data/upgrade_every_version_test.dart): the
// steps whose changes are known are undone and the file is stamped with
// the old version. Every upgrade step runs on what is already there, so
// opening the file replays every step from that version.
import 'package:pesaclarity/src/data/database/app_database.dart';

import 'begging_seed_migration_test.dart' as begging;
import 'bill_allocations_schema_test.dart' as v109;
import 'borrowing_items_schema_test.dart' as v108;
import 'budget_moves_schema_test.dart' as v93;
import 'budget_parts_schema_test.dart' as v94;
import 'budget_rollovers_schema_test.dart' as v95;
import 'consulting_billing_migration_test.dart' as consulting;
import 'contact_import_test.dart' as v89;
import 'correction_trail_schema_test.dart' as v99;
import 'deletion_lifecycle_schema_test.dart' as v110;
import 'evidence_tombstones_schema_test.dart' as v100;
import 'functional_minor_schema_test.dart' as v106;
import 'fx_rate_exact_schema_test.dart' as v105;
import 'fx_snapshot_inverse_schema_test.dart' as v107;
import 'gap_answer_item_schema_test.dart' as v98;
import 'hardening_schema_test.dart' as v114;
import 'intelligence_schema_test.dart' as v92;
import 'interest_screens_migration_test.dart' as v66;
import 'journal_guard_migration_test.dart' as guard;
import 'ledger_controls_migration_test.dart' as ledger;
import 'links_and_foundations_schema_test.dart' as v101;
import 'message_rules_schema_test.dart' as v111;
import 'move_fingerprint_schema_test.dart' as v117;
import 'null_memo_guard_migration_test.dart' as v85;
import 'phase_2_columns_schema_test.dart' as v112;
import 'phase_3_schema_test.dart' as v113;
import 'phase_d_schema.dart' as v102;
import 'retire_rate_settings_schema_test.dart' as v116;
import 'retire_settings_schema_test.dart' as v115;
import 'sacco_shares_set_schema_test.dart' as v96;
import 'schema_v87_migration_test.dart' as v87;
import 'schema_v88_vendors_test.dart' as v88;
import 'tax_kes_columns_migration_test.dart' as kes;
import 'tax_obligation_amendments_test.dart' as v86;
import 'work_times_test.dart' as v90;

/// The statements that take the current schema back to [version].
List<String> downgradesTo(int version) => [
  if (version < 117) ...v117.v117Downgrades,
  if (version < 116) ...v116.v116Downgrades,
  if (version < 115) ...v115.v115Downgrades,
  if (version < 114) ...v114.v114Downgrades,
  if (version < 113) ...v113.v113Downgrades,
  if (version < 112) ...v112.v112Downgrades,
  if (version < 111) ...v111.v111Downgrades,
  if (version < 110) ...v110.v110Downgrades,
  if (version < 109) ...v109.v109Downgrades,
  if (version < 108) ...v108.v108Downgrades,
  if (version < 107) ...v107.v107Downgrades,
  if (version < 106) ...v106.v106Downgrades,
  if (version < 105) ...v105.v105Downgrades,
  if (version < 103) ...v102.v103Downgrades,
  if (version < 102) ...v102.v102Downgrades,
  if (version < 101) ...v101.v101Downgrades,
  if (version < 100) ...v100.v100Downgrades,
  if (version < 99) ...v99.v99Downgrades,
  if (version < 98) ...v98.v98Downgrades,
  if (version < 96) ...v96.v96Downgrades,
  if (version < 95) ...v95.v95Downgrades,
  if (version < 94) ...v94.v94Downgrades,
  if (version < 93) ...v93.v93Downgrades,
  if (version < 92) ...v92.v92Downgrades,
  if (version < 91) ...v92.v91Downgrades,
  if (version < 90) ...v90.v90Downgrades,
  if (version < 89) ...v89.v89Downgrades,
  if (version < 88) ...v88.v88Downgrades,
  if (version < 87) ...v87.v87Downgrades,
  if (version < 86) ...v86.v86Downgrades,
  if (version < 85) ...v85.v85Downgrades,
  if (version < 84) ...kes.v84Downgrades,
  if (version < 83) ...begging.v83Downgrades,
  if (version < 82) ...guard.v82Downgrades,
  if (version < 81) ...ledger.v81Downgrades,
  if (version < 71) ...consulting.downgrades,
  if (version >= 71 && version < 80) ...consulting.v80Downgrades,
  if (version < 70) ...v66.downgrades(version),
  // Versions 2 and 4 added these columns outright.
  if (version < 4) ...[
    'DROP INDEX transactions_counterparty',
    'ALTER TABLE transactions DROP COLUMN counterparty_kind',
    'ALTER TABLE transactions DROP COLUMN counterparty_value',
    'DROP INDEX IF EXISTS categories_key',
    'ALTER TABLE categories DROP COLUMN key',
  ],
  if (version < 2) ...[
    'ALTER TABLE transactions DROP COLUMN kind',
    'ALTER TABLE transactions DROP COLUMN fee_minor',
  ],
];

/// Takes the open [db] back to [version] and stamps it; close it after.
Future<void> takeBack(AppDatabase db, int version) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  if (version < 4) {
    // Triggers came long after; later steps make them again.
    for (final r
        in await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'trigger'",
            )
            .get()) {
      await db.customStatement('DROP TRIGGER ${r.read<String>('name')}');
    }
  }
  for (final s in downgradesTo(version)) {
    await db.customStatement(s);
  }
  await db.customStatement('PRAGMA user_version = $version');
}

/// The balances [seedBalances] leaves, account by account (minor units).
const seededBalances = [6550000, 25500];

/// Two accounts with money in and out; their balances are [seededBalances].
Future<void> seedBalances(AppDatabase db) async {
  final bank = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'Sample bank',
          type: AccountType.bank,
          openingDate: DateTime.utc(2026),
        ),
      );
  final cash = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'Cash',
          type: AccountType.cash,
          openingDate: DateTime.utc(2026),
        ),
      );
  var day = 1;
  for (final (account, amount, dir) in [
    (bank, 8000000, TransactionDirection.inflow),
    (bank, 250000, TransactionDirection.outflow),
    (bank, 1200000, TransactionDirection.outflow),
    (cash, 30000, TransactionDirection.inflow),
    (cash, 4500, TransactionDirection.outflow),
  ]) {
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 2, day++),
            amountMinor: amount,
            direction: dir,
            source: TransactionSource.manual,
          ),
        );
  }
}
