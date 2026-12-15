# 17 — Upgrade safety

Owner requirement, December 2026: an app update must never leave the
person's data half changed, and must say so plainly when an upgrade of
the data cannot finish.

## 1. Pre-update copy

- When a database file on the phone is at an older schema version than
  the app (`PRAGMA user_version` < `AppDatabase.latestSchemaVersion`),
  the file is copied beside itself (`<file>.pre-update`) **before** it is
  opened (`openEncryptedDatabase`, `PreUpgradeCopy`). The copy is the
  file byte for byte, so it stays encrypted with the same SQLCipher key
  as the database. One per space database; only the latest is kept.
- It is removed after **3** clean starts on the new version
  (`PreUpgradeCopy.keepStarts`), unless a post-upgrade check found a
  difference (§3): then it stays until the person restores or removes it.
- "Restore pre-update copy" is offered on the failure screen and in
  Profile › Backup while a copy exists. Restoring swaps the copy in under
  the database file lock, like a backup restore; the app then upgrades it
  again.

## 2. All or nothing

- Drift does **not** wrap `onUpgrade` in a transaction (checked in drift
  2.35.4: `DelegatedDatabase._runMigrations` calls `beforeOpen` and sets
  the version afterwards). Every step now runs in one transaction; the
  version is set only after it commits. Foreign keys are off during the
  upgrade (they are turned on in `beforeOpen`), so `alterTable` needs no
  pragma inside the transaction.
- Test: a file at version 78 with a table blocking step 79's index; the
  upgrade fails, the table step 79 had already made is gone again and
  the version stays 78 (`test/data/upgrade_safety_test.dart`).
- On failure the app does not crash: "The update couldn't finish. Your
  data is unchanged." covers the app (under the app lock) with **Try
  again**, **Export backup** (an encrypted `.pcbackup` of the file as it
  lies, at its old version, made without opening it in the app; needs
  backups set up), **Restore pre-update copy** and **Send diagnostic
  report**. The report holds the schema versions, the failing step and the
  error type from a fixed list; it is shown in full and only shared when
  the person taps Send (share sheet). No message text, amounts or names.

Screenshot: `screenshots/upgrade-failed.png` (accessibility run, light,
1.0×).

## 3. Checks after an upgrade

- Before the first step: each account's balance (inflows less outflows,
  minor units), the rows in `accounts`, `transactions`, `invoices`,
  `invoice_payments`, `debts`, `goals`, `hour_entries`, and the journal's
  postings summed per currency (`UpgradeFigures`). After the upgrade
  (and the journal backfill) they are read again and compared.
- Income totals and categories are **not** compared: an intentional
  reclassification moves money between categories, never between
  accounts, so it is not a difference.
- A difference: the pre-update copy is kept, a notice says so above the
  app, and "Send report" shares what differed by name only ("balance of
  account 3", "rows in transactions").

## 4. Every shipped version

`test/data/upgrade_every_version_test.dart` upgrades from each version 1
to 86 to the latest (87) with the §3 checks, a clean integrity check and the
latest version. Limitation: no schema dumps of old releases exist in the
repository, so each fixture is the current schema with synthetic records,
taken back where the steps are known (2 and 4's columns, 66's, the
consulting steps 71–80 and every step from 81 to 87;
`test/data/old_schema.dart`) and stamped with the old version. Every
step is written to run on what is already there, so each run replays
every step from that version. The full suite (`tool/check`) runs it in CI.

Failure part way, a killed process, a full disk, an older backup
restored, journal duplicates and legacy invoices are each tested in
`test/data/migration_verification_test.dart`; the matrix is in
`migration-verification.md`.

A full disk (SQLITE_FULL, or no space for the pre-update copy) is named
`StorageFull` in the report, and the failure screen adds "Your phone is
out of storage. Free up some space, then tap Try again." The error from
the background isolate is judged by its cause, so the report names the
SQLite error rather than "Other". When the pre-update copy cannot be
written, the half copy is removed and the upgrade does not start.

## 5. Staged Play rollout

`.github/workflows/release-play.yml` releases as a staged rollout by
default: status `inProgress` to a share of users from the `user_fraction`
input (runs by hand), else the `PLAY_USER_FRACTION` variable, else 0.05.
The share is checked to be above 0 and below 1 before the build.
`completed` (everyone) and `draft` remain choices. A staged rollout works
on the production, beta and alpha tracks, not internal.

Suggested ladder: 0.05 → 0.2 → 0.5 → 1.0, a day or more apart, watching
crash reports and upgrade-failure reports in between.

- **Raise** a rollout: Play Console › the app › Release › Production (or
  the track) › *Manage rollout* › *Update rollout*, enter the new
  percentage; or *Complete rollout* for 100%. A new upload is not needed.
- **Halt** a rollout: same page › *Halt rollout*. Users already updated
  keep the release; nobody else gets it. Resume from the same page, or
  ship a fixed build with a new version code.
- The workflow never raises, halts or completes a rollout by itself and
  nothing here triggers a release.

## 6. Storage (Profile › Storage, mockup 19)

Approved 2026-12-14 with these defaults:

1. Shared and exported PDFs count as re-creatable; "Also clear exports
   older than 30 days" is an option in the clear-cache sheet.
2. The pre-update copy can be removed with its own button; when a check
   after the upgrade flagged a difference, the confirmation says so first.
3. Ask models: one row per model file actually in `ask-models/`; a
   half-fetched `.part` counts as cache.
4. **"Keep only in backup" is left out.** Receipts and documents are kept
   inside each space's database (`document_files.bytes`) and a backup
   restores a whole database, never a single file, so an original cannot
   be removed from the phone and fetched back on its own. The screen shows
   their size and says clearing never touches them.
5. Under 1 GB free the screen warns; under 500 MB the automatic backup
   (`BackupController.catchUp`) and Ask model downloads wait.
6. One row per space database (`pesaclarity.sqlite`,
   `pesaclarity-space-<id>.sqlite`).

Clearing (`clearPlan`, `StorageScanner.clear`) only ever removes cache
items and, when asked, exports older than 30 days, and refuses anything
outside the app's cache folder: money data, documents (including those of
unissued invoices), backups, the pre-update copy and Ask models are never
in it. "Clear cache automatically" (default on) clears the cache once a
start when it passes 200 MB.

## 7. Rollback

In-place schema downgrade is **not** supported. The supported ways back
are restoring an encrypted backup made before the upgrade, or
reinstalling the previous APK together with that backup; see
RELEASING.md §7. A file newer than the app is refused, never stamped
down.
