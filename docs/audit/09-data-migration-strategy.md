# 09 — Data migration strategy (ledger)

## 1. Current schema and migration history
- Drift, SQLCipher; `schemaVersion = 64` (lib/src/data/database/app_database.dart:113). Single `onUpgrade` with `if (from < N)` steps (:124-640), mostly idempotent (`_exists`, `_addColumnIfMissing`, `_createIndexIfMissing`).
- Ledger milestones: v34 creates `journal_entries`, `postings` + indexes (:327-344); v35 adds `account_id`, `journal_dirty`, triggers, `tagAccounts` when from==34 (:346-354); `beforeOpen` runs `JournalRepository.backfill` (full rebuild) when upgrading from <35 (:642-652). v63 `repairDebtOrphans`; v64 rewrites/deletes `day_closes` rows (:621-631) — a **destructive** data step.
- No drift schema snapshots (`drift_schemas/` absent), so no `SchemaVerifier`-based tests.

## 2. Migration test coverage
- test/data/app_database_test.dart and friends hand-build old DBs and set `PRAGMA user_version` N, then open and assert `userVersion == schemaVersion`. Versions covered: 1, 3-11, 14-37, 39-63.
- **Gaps**: 2, 12, 13, 38 and 64 as starting versions (v64 day_closes covered separately in test/data/day_closes_offset_test.dart — verify it starts from 63). No test asserts financial position before/after upgrade; no test of `backfill` failure path (`markForRebuild`).

## 3. Risks
| Risk | Ref |
|---|---|
| Full journal rebuild on upgrade silently changes historical balances | app_database.dart:647-651; 03 LG-08 |
| Destructive DELETE in v64 without backup row | :622-627 |
| Backfill failure swallowed; app opens on stale journal | journal_repository.dart:707-720 |
| Unbalanced legacy entries would block a new hard balance check | 03 LG-01 |
| No uniqueness: legacy duplicates would violate a new unique index | 03 LG-04 |
| Generated business entries have no stored baseline to compare against | 03 LG-05 |

## 4. Proposed non-destructive, transactional migrations (owner review before implementation)
All steps additive, inside the drift migration transaction, idempotent.

4.1 **Persistent business postings (v65)** — no schema change needed for the tables; add JournalSource values already present. Post creditSale/creditPurchase/owedBefore/stock/withheld/restock via the normal `_repostOnce` diff. Before: compute and store snapshot (§5); after: rebuild; compare. Expected difference: zero (same entries, now stored). **Owner review:** restock currently depends on read-time role.

4.2 **Reconciliation exceptions (v66)** — `CREATE TABLE reconciliation_exceptions(id, account_id, journal_entry_id, source_id, occurred_at, gap_minor, currency, status TEXT CHECK(status IN ('open','explained','confirmed')), resolved_at, resolution_note)`. Seed one row per live `balanceDifference` entry: status `confirmed` when its contra is `balanceCorrections`, else `open`. Does not change balances. `openGaps()` reads open rows (fixes LG-02 netting).

4.3 **Period close (v67)** — `CREATE TABLE period_closes(id, space_id?, closed_through DATE, closed_at, closed_by, note, reopened_at NULL)`. No rows inserted: behaviour unchanged until the owner closes a period. Posting guard redirects changes in closed periods to the first open date. **Owner review:** policy for edits in closed periods (block vs. post-forward), and whether tax filings auto-close.

4.4 **Integrity columns (v68)** — `journal_entries.reversal_reason TEXT NULL`, `is_live INTEGER NOT NULL DEFAULT 1` backfilled (`0` for reversed and reversal rows), then `CREATE UNIQUE INDEX ... (source_kind, source_id, account_id) WHERE is_live = 1` **only after** a dedupe pass that reverses (never deletes) extras. Abort index creation and log if duplicates remain.

4.5 **Balance enforcement** — run `unbalanced()`; for each unbalanced legacy entry post a reversal + `notYetSorted` balancing entry with memo `migration:v68 unbalanced`, then enable the hard check. **Owner review.**

## 5. Pre/post financial-position validation
Inside the migration transaction:
1. Pre-snapshot: `JournalRepository.balances()` per (account, currency) + trial balance per currency + `Books.of(...)` totals (receivables, payables, stock, tax, P&L per month) + open-gap list. Store in a `migration_snapshots(version, taken_at, json)` table (kept, small).
2. Apply migration.
3. Post-snapshot; diff. Allowed differences must be enumerated per migration (4.1, 4.2, 4.4: none; 4.5: only `notYetSorted` and affected accounts). Any other diff → roll back the transaction (throw) and mark for retry; do not open on a half-migrated journal.
4. Every trial balance must sum to 0 per currency post-migration.

## 6. Explaining corrected balances to users
When post-migration balances differ (rule fixes such as P2P-in no longer income): write a `balance_change_notes` row per affected account/month (before, after, reason, migration version) and show a one-time "Your books were corrected" sheet listing them; link from the affected report. Reversal rows carry `reversal_reason = 'rule_change:vNN'`.

## 7. Migration test plan
- Add drift schema snapshots (`dart run drift_dev make-migrations`) and `SchemaVerifier` tests from every shipped version (at least the oldest supported production version through 64) to 68.
- Fill gaps: starting versions 2, 12, 13, 38, 64.
- Golden fixture DB (synthetic) at v63/v64 with: multi-currency accounts, own transfer with fee, Fuliza, credit sale + payment, stock, WHT, two opposing balance gaps, a confirmed correction. Assert: pre/post snapshot equality (4.1-4.4); two open exceptions after 4.2; unique index created; zero unbalanced entries; idempotence (run migration twice).
- Failure injection: throw mid-migration → DB stays at old version, no partial rows.
- Backup/restore: restore a v60 backup into v68 app → same checks.

## 8. Needs owner review before implementation
4.1 restock semantics; 4.3 closed-period policy; 4.5 handling of legacy unbalanced entries; §6 user messaging copy; which versions are "supported" for upgrade.
