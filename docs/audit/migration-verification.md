# Migration verification (release gate §5)

This covers schema 87, the final version. Every scenario runs on synthetic data.
The result is from running each test file with Flutter 3.50.1 on 2026-12-15.
The test file paths are relative to `test/`.

| # | Scenario | Test | Result | Commit |
|---|----------|------|--------|--------|
| 1 | Upgrade from every version 1 to 86 → 87. Balances per account, row counts, journal totals and integrity are unchanged. | `data/upgrade_every_version_test.dart` (86 cases). Fixture: `data/old_schema.dart` | Pass | 299be13 |
| 2 | A step fails part way: the whole upgrade rolls back, the file stays at the old version and is readable with its rows unchanged, and the next start upgrades cleanly. | `data/migration_verification_test.dart`, "a step that fails…" (steps 2, 35, 66, 71, 80, 82, 85 and 87, each run from version 1). Also `data/upgrade_safety_test.dart`, "all or nothing" | Pass | 3718cc2 |
| 3 | The process is killed between steps. A fault-injecting step copies the file and its journal exactly as they lie on disk, then stops. Opening that copy rolls back the hot journal and leaves the old version with its rows. The next start upgrades with the same balances. | `migration_verification_test.dart`, "a process killed…" (from 1 at 40, 70 at 79, 79 at 82, 84 at 87) | Pass | 3718cc2 |
| 4 | An encrypted backup made at an older version is restored, then upgraded, with balances unchanged. | Same file, "an encrypted backup…" (versions 1, 50, 79, 86). Uses the export, check and re-key, and swap steps of the app's restore. | Pass | 3718cc2 |
| 4b | A wrong backup key: the restore stops with "The backup data is unreadable." Neither the live file nor the backup changes. | Same file, "the wrong key fails safely…" | Pass | 3718cc2 |
| 5 | Out of storage during the upgrade. The test uses SQLite's own SQLITE_FULL, from `max_page_count` on the background isolate as on a phone. The error is reported as `StorageFull`, the file stays at its version with integrity ok, and a retry finishes. | Same file, "SQLITE_FULL…". Screen text: `features/app_status/upgrade_failed_screen_test.dart` | Pass | 3718cc2 |
| 5b | Out of storage while taking the pre-update copy: the half copy is removed, the upgrade does not start, and ENOSPC is reported as a full disk. | Same file, "a full disk while copying…" and "no space for a file…" | Pass | 3718cc2 |
| 6 | Journal duplicates already in the file (both the v82 key and the v85 null-memo key): neither guard is installed, no journal or posting row changes, and the conflicting ids come from the provider that Data health shows. | Same file, "journal duplicates…". Also `data/journal_guard_migration_test.dart` and `data/null_memo_guard_migration_test.dart`. Display: `features/balances/data_health_test.dart` | Pass | 3718cc2 |
| 7 | Invoices from before v80 (from 79 and 75) keep identical totals and appear in the legacy report as legacy only. | Same file, "invoices from before version 80". Also `data/books_links_migration_test.dart` and `features/consulting/legacy_report_test.dart` | Pass | 3718cc2 |
| 8 | A file newer than the app is refused and keeps its version and rows (there is no in-place downgrade). | Same file, "a newer file is refused…" | Pass | 3718cc2 |

## Defects found and fixed (3718cc2)

1. **Errors in background-isolate upgrades were reported as "Other".** The app
   opens with `NativeDatabase.createInBackground`, so drift hands every error
   over as a `DriftRemoteException`. As a result, the diagnostic report never
   named the actual error. The error is now classified by its cause.
2. **A full disk was not named.** SQLITE_FULL and ENOSPC are now reported as
   `StorageFull`. The failure screen adds "Your phone is out of storage. Free
   up some space, then tap Try again."
3. **The pre-update copy failed silently on a full disk.** The half-written
   `.tmp` copy stayed on the phone, taking up space, and the error was never
   recorded for the failure screen. Now the copy is removed, the failure is
   recorded, and the upgrade does not start.
4. **A newer file was stamped down.** Drift calls `onUpgrade` whenever the
   versions differ, so a file from a newer app was given this app's version.
   It is now refused and left as it was.

## Limits

- No schema dumps of old releases exist. Each old version is the current
  schema taken back by the steps that are known and stamped with the old
  version (see `data/old_schema.dart`).
- The kill test copies the on-disk state from inside the transaction; it does
  not kill an OS process. Recovering a real hot journal is SQLite's own
  guarantee.
- The full-disk test of the database uses `max_page_count`. A real ENOSPC on a
  file copy is covered by classification and cleanup tests. A 64 KB tmpfs
  works on a root development machine but not in CI.

The rollback procedure is in RELEASING.md §7. In-place schema downgrade is not
supported.
