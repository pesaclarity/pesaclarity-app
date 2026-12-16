# 15 · Data model and persistence

Every change below is a **proposal requiring owner approval** (AGENTS.md
"Approval gates"). Current schema: 88 (`app_database.dart:146`). The
concurrent experience work is also adding schema versions (vendors etc.);
version numbers are assigned at implementation time, after theirs.

## Summary

| # | Change | Kind | Needed for | Approval |
|---|---|---|---|---|
| SC-1 | `categories.archived_at` (nullable datetime) | additive column | archive/restore | owner (small additive) |
| SC-2 | `categories.position` (nullable int) | additive column | reorder | owner (small additive) |
| SC-3 | `categories.is_system` (bool, default false; backfilled true for keyed system seeds) | additive + backfill | protect accounting categories | **owner (backfill)** |
| SC-4 | drop global unique on `categories.name`, add unique `(parent_id, name)` | table rebuild | same name under two parents | **owner (destructive rebuild)** — optional, see C-5 |
| SC-5 | `category_merges` + `category_merge_moves` | new tables | merge with undo | **owner (new tables)** |
| SC-6 | `spending_priorities` | new table | priorities | **owner (new table)** |
| SC-7 | `leakage_assessments` + `leakage_events` | new tables | leakage lifecycle | **owner (new tables)** |
| SC-8 | `transaction_parts.cost_type` (nullable text) | additive column | penalties, investment costs | owner (small additive) |
| SC-9 | `budget_revisions`, `budget_snapshots.original_planned_minor` | new table + column | original vs revised | **owner**; optional (D-7) |
| SC-10 | `transactions.refund_of_id` | additive FK | refund netting | **owner (FK)**; optional |
| — | Tax computation | none (`tax.settings` key) | 09 | settings only |
| — | Settings restructure | none | 02 | navigation approval |

## Proposed schemas

```sql
-- SC-6
CREATE TABLE spending_priorities (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  target_kind TEXT NOT NULL CHECK (target_kind IN
    ('category','payee','transaction','part')),
  target_id INTEGER NOT NULL,          -- category/payee/transaction id
  part_position INTEGER,               -- for 'part'
  priority TEXT NOT NULL CHECK (priority IN ('basic','secondary','luxury')),
  effective_from INTEGER,              -- null = all time
  updated_at INTEGER NOT NULL,
  share_uid TEXT,
  UNIQUE (target_kind, target_id, part_position)
);
CREATE INDEX spending_priorities_target ON spending_priorities(target_kind, target_id);
```
Subcategory and category share `target_kind = 'category'`; precedence uses
`parent_id` at read. Deleting a category or payee: rows cascade by
repository code (no FK because the target is polymorphic); transaction
rows are deleted with the transaction by trigger.

```sql
-- SC-7
CREATE TABLE leakage_assessments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  transaction_id INTEGER NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
  component TEXT NOT NULL CHECK (component IN
    ('whole','fee','interest','fuliza_charge','exchange_cost','part')),
  part_position INTEGER,
  amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
  state TEXT NOT NULL CHECK (state IN ('potential','confirmed','dismissed')),
  rules TEXT NOT NULL,                 -- comma list, e.g. 'R1,R4'
  evidence_hash TEXT,
  created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
  share_uid TEXT,
  UNIQUE (transaction_id, component, part_position)
);
CREATE INDEX leakage_assessments_state ON leakage_assessments(state);
CREATE TABLE leakage_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  assessment_id INTEGER NOT NULL REFERENCES leakage_assessments(id) ON DELETE CASCADE,
  from_state TEXT, to_state TEXT NOT NULL, reason TEXT,
  at INTEGER NOT NULL, by TEXT NOT NULL
);
```

```sql
-- SC-5 (modelled on payee_merges, tables.dart:182-224)
CREATE TABLE category_merges (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  from_id INTEGER NOT NULL, into_id INTEGER NOT NULL REFERENCES categories(id),
  from_name TEXT NOT NULL, merged_at INTEGER NOT NULL, undone_at INTEGER
);
CREATE TABLE category_merge_moves (
  merge_id INTEGER NOT NULL REFERENCES category_merges(id) ON DELETE CASCADE,
  table_name TEXT NOT NULL, row_id INTEGER NOT NULL
);
```

## Not changed

`transactions`, `journal_entries`, `postings`, `balance_records`,
`budget_items` (except SC-9), `tax_*`, invoices. `payees.leak_type` stays
(read-only) until a later, separate removal; Insights stops reading it.

## Persistence, backup, sharing

- All new tables live in the **space DB**: isolated per space, included in
  the encrypted backup and restore (`features/backup/data/local_database_backup.dart`).
- Shared spaces: new tables get `share_uid` and share triggers like
  categories (`createShareTriggers`, `app_database.dart:172`).
- Firefly export: unaffected (no new categories; priorities/leakage not
  exported). CSV/Excel export adds optional Priority and Leakage columns
  (`domain/export/export_tables.dart`).
- Restoring an older backup into a newer app runs the migrations; tables
  start empty (nothing assessed = "Not assessed").
