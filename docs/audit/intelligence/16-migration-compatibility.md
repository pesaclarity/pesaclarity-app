# 16 · Migration and backward compatibility

Rules (AGENTS.md "Financial rules"): transactional, idempotent,
non-destructive, tested; never silently rewrite history.

## 1. Per change

| Change | Strategy | Backward compatibility | Recovery | Performance | Tests |
|---|---|---|---|---|---|
| SC-1/2/8 additive columns | `addColumn` in one step | older app ignores? **No**: drift downgrade unsupported; backups from new app need new app (existing policy, `docs/audit/17-upgrade-safety.md`) | restore pre-upgrade backup | O(1) | upgrade-every-version, migration verification (`test/data/upgrade_every_version_test.dart`) |
| SC-3 `is_system` backfill | `UPDATE categories SET is_system=1 WHERE key IN (…system keys…)` | user-made (null key) untouched | idempotent; re-run safe | one UPDATE | assert user categories unchanged, keyed ones flagged |
| SC-4 unique rebuild | drift `TableMigration` copy | ids preserved; FK targets unchanged | transactional; abort keeps old table | O(n categories) | id stability test, FK integrity check |
| SC-5/6/7/9 new tables | `createTable` | empty = "not assessed / unclassified" | drop table restores prior behaviour | none | create + idempotent re-run |
| SC-10 refund FK | `addColumn` nullable, `ON DELETE SET NULL` | null for all history | – | index on `refund_of_id` | – |
| Tax business default | settings upgrade: business spaces lacking `optedIn` get `true` | preserves current behaviour | key-level, idempotent | per space at open | 18 §T |
| Category restructure (opt-in) | user action, preview, single transaction; merge records for undo | ids kept; only `parent_id`/`name` change | Undo from merge record; snapshots untouched | per user action | 18 §C |
| Settings move | none (routes and keys unchanged) | deep links resolve | – | – | route tests |

## 2. Seeding risk

`seedDefaultCategories` re-adds seeds missing **by key or name** on several
historic steps (`app_database.dart:221, 303, 1459, 1512`). For a space
created with **Custom categories**, a future seed run would re-create
defaults. Required before Custom categories ships:

- record the choice in `app_settings` (`categories.template` =
  `default|custom`), and
- make `seedDefaultCategories` seed **system** categories only when
  `custom`. New installs never run historic steps (onCreate at latest
  version), so only the onCreate path and future steps need the guard.

## 3. Existing users

- No forced reset; nothing renamed or moved without preview (brief §6.3).
- Categoriser keeps v3 labels; keys unchanged.
- Leak types and Begging no longer feed leakage totals: the Financial
  Health Index and Insights' leakage figure will **drop** for users with
  fees or leak-typed payees. This is a visible change to a reported metric;
  release notes and an in-app note ("Fees now show under Financial costs")
  are required. **Owner approval** (C-4).

## 4. Shared spaces

Mixed app versions in one shared space: older members ignore unknown
share changes for new tables (existing share protocol tolerates unknown
tables? — must be verified in Phase 5; flagged as risk R-SH).
