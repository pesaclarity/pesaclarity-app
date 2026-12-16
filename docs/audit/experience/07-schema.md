# 07 · Proposed schema changes (all need owner approval)

Current schema: v87 (`latestSchemaVersion`). Each change below would be one
version, migrated with the existing helpers (`_createTablesIfMissing`,
`_addColumnIfMissing`, `_createIndexIfMissing` in `app_database.dart`),
inside the migration transaction, idempotent, with the pre-update copy
already kept by the upgrade safety path (doc 17). Nothing is destructive or
backfilled from guesses.

Already present, **no change needed**: `clients.archived_at`
(`tables.dart:2165`), `hour_entries.billable`, `timer_started_at`,
`invoice_id`, rate snapshots, `milestones`, per-space isolation (one DB per
space).

## V1 · `vendors` table (v88) — APPROVAL REQUIRED

```
vendors(id PK, name TEXT 1..120 NOT NULL, kind TEXT NULL  -- software|cloud|subcontractor|other
        kra_pin TEXT NULL (same CHECK as clients), email, phone, website,
        default_currency CHAR(3) NULL, notes, created_at, archived_at NULL)
index vendors_name (name COLLATE NOCASE)
reimbursable_expenses.vendor_id INTEGER NULL REFERENCES vendors(id) ON DELETE SET NULL
```

- `reimbursable_expenses.supplier` text stays the source of truth for
  what was written; `vendor_id` is an optional link (same pattern as
  `hour_entries.client` + `client_id`).
- No backfill by default. Optional, owner-triggered "Create vendors from
  past supplier names" shows a preview first.
- Rollback: older app ignores the table/column (additive); downgrade not
  supported, as today, but the pre-update copy restores v87.

## V2 · `import_batches` + `import_rows` (v89) — APPROVAL REQUIRED

```
import_batches(id PK, target TEXT  -- clients|vendors
               file_name, file_hash, format TEXT -- csv|xlsx
               mapping_json TEXT, created_at, committed_at NULL,
               added INT, merged INT, skipped INT, failed INT, undone_at NULL)
import_rows(id PK, batch_id FK cascade, row_number INT, action TEXT -- add|merge|skip|error
            record_id INT NULL, before_json TEXT NULL, error TEXT NULL)
```

- Commit is one DB transaction: either every accepted row lands or none.
- `before_json` keeps the prior values of a merged record so an import can
  be undone exactly (never silent overwrite; merge only fills empty fields
  unless the person ticks "replace" per field).
- Alternative without schema: no undo, summary only in memory (decision D5).

## V3 · Work log time fields (v90) — APPROVAL REQUIRED

```
hour_entries.started_at DATETIME NULL
hour_entries.ended_at   DATETIME NULL
CHECK (ended_at IS NULL OR started_at IS NULL OR ended_at > started_at)  -- app-level check (SQLite cannot add CHECK by ALTER)
```

- `minutes` stays authoritative for billing; start/end are optional
  context. Existing rows untouched.
- Work description reuses `what`/`task`. Billed state stays `invoice_id`.

## Not proposed

- No change to invoices, payments, FX snapshots, journal or balances.
- No "consulting" `SpaceKind` (the services flag already decides it;
  adding a kind would need a data migration of spaces – rejected).
- M-Pesa fixes need no schema change.
