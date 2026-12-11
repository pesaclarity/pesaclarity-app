# 0005 — The chosen time zone from the first frame, and SACCO loan parts out of saving

**Status:** Implemented
**Date:** 2026-12-08

## Problem

**A. The chosen time zone is applied late, and only sometimes.** `UserTimeZone.set` is called only
when `timeZoneControllerProvider` builds, and the only thing that builds it is the Profile screen
(`profile_screen.dart:162`). Until Profile is opened in a session, every `CalendarDate.local`,
`YearMonth.local` and `startInstant` uses the phone's own offset. After it opens, they use the
saved one, but the providers already computed keep their old figures. With "Device location"
(`isAuto`), the saved offset is the one from first run and is never refreshed.

So for anyone whose phone zone differs from their chosen one, or who has travelled since first
run, the period a transaction counts in depends on whether Profile was opened. For example, phone
on GMT, chosen zone EAT: a spend at 1 Nov 01:30 EAT counts in October after a cold start and in
November after opening Profile. Two writes turn this into wrong records:

- **SACCO check-offs are taken twice** (`sacco_links.dart:393-412`). `takeCheckOffs` looks for
  the payday's payment between `payday.startInstant` and the next day's, at the current offset. A
  payment written at +3 sits at 21:00Z the day before, so a session at offset 0 doesn't find it
  and inserts another instalment. The loan drops by an extra instalment.
- **Day closes go missing or are saved twice** (`day_closes_repository.dart:36,45`). The close is
  stored at `day.startInstant` and looked up by an exact match, so at another offset it isn't
  found and saving again inserts a second row.

**B. A SACCO payment that includes a loan instalment is counted twice.** `_syncOne`
(`sacco_links.dart:277-331`) mirrors the whole M-Pesa payment into the SACCO as an own transfer,
and adds a separate outflow on the SACCO (`sacco-loan:<paymentId>`, kind `loanRepayment`, linked
to the loan) for the loan's share. The M-Pesa side is filed under Savings, so `isSavedByTransfer`
counts the whole payment as saved, and the loan part counts again as debt repayment. For a 10,000
payment (4,000 contribution plus a 6,000 instalment), totals show 10,000 saved and 6,000 repaid.
Plan meets its Savings line with 10,000 and its loan line with 6,000. It should be 4,000 saved and
6,000 repaid. The SACCO's balance (+10,000 − 6,000) is already right.

## Goals / Non-goals

Goals:
- The chosen time zone is in force before the first frame of every session, so no figure is ever
  computed at the wrong offset.
- With Device location, the offset follows the phone at each start.
- Changing the time zone recomputes every figure.
- A SACCO check-off is never taken twice for one payday, and a day close is found and replaced,
  whatever offset it was written at, including the duplicates already written.
- Saving counts only the part of a SACCO payment that stayed in the SACCO, in totals, Plan and
  Your year.

Non-goals:
- Moving every date-only store (invoices, lending, goals, Plan, hours, debts) to offset-free
  dates. With A fixed they only move when the person really changes zone; that is a follow-up.
- Per-instant offsets (DST history). EAT has none; `currentOffset` stays one offset.
- Changing how SACCO payments are split or mirrored, or what the SACCO's balance shows.

## Approach

### A1. Read the time zone before the first frame

Follow the look's existing pattern (`readStartupLook`): the encrypted settings in Personal stay the
source of truth, and a copy is kept in `SecureStore` so it can be read before unlock.

- New `readStartupTimeZone(SecureStore)` in `timezone_controller.dart` reads the copy
  (`timezone.startup`, the same JSON as `TimeZoneSettings`). `startApp()` reads it alongside the
  look, then calls `UserTimeZone.set`, before `runApp`.
  - No copy (first start after this update, or a fresh install): keep the device offset, as today.
  - `isAuto`: use the device's offset and name now, not the stored ones.
- The copy read at startup is passed in as `startupTimeZoneProvider`, which `main` overrides, as
  the look does. `TimeZoneController.build()` writes the copy only when the settings differ from
  it, so a normal start doesn't touch the keystore again. When `isAuto` is set, it also refreshes
  the stored offset from the device.
- The app root (`PesaClarityApp`) listens to `timeZoneControllerProvider`, so the settings are
  read in every session, not only when Profile opens. Until the lock releases the key, `build()`
  returns the zone already in force and reads nothing, as `LookSettingsController` does. The first
  build put this listener in `AppShell`, but then it ran only on reaching Home. That was after
  setup had already worked out figures, and the setup test's slow keystore was still waiting on it
  when the test ended.
- If the settings read after unlock give a different offset from the one already in force (the
  first start after this update, or the copy is stale), the app restarts its provider scope through
  `appRestarterProvider`, as Delete all my data and the storage way out already do. Every figure is then computed
  afresh at the right offset. This happens once at most.

### A2. Changing the time zone

`setTimeZone` and `useDeviceLocation` write the settings and the copy, then restart the provider
scope as above. Hundreds of call sites read `UserTimeZone.currentOffset` directly (it's a static),
so invalidating some of them by hand would miss others. A restart is how the app already starts
afresh after Delete all my data.

### A3. Writes that must not depend on the offset

- **SACCO check-offs:** the "already taken" search covers the payday at any offset the app offers:
  from `payday.startInstantAt(+14h)` to `payday.addDays(1).startInstantAt(−12h)`. Paydays are a
  month apart, so the wider window can't reach another payday. New payments are still written at
  `payday.startInstant`.
- **Day closes:** `day` is stored as UTC midnight of the date (`startInstantAt(Duration.zero)`),
  which doesn't depend on the offset. Migration 64 moves each existing row to the nearest UTC
  midnight. For every offset in (−12h, +12h) that is the right date; the app's list runs from −8h
  to +5:30. Where two rows land on one day, the one with the latest `closedAt` is kept. Reads use
  `CalendarDate.of(r.day, Duration.zero)`.

### B. Saving counts what stayed in the SACCO

- `LedgerEntry` gets `loanPartMinor` (int?, null if none). For a payment into a SACCO, it is the
  part of it that repaid the SACCO loan: the amount of the `sacco-loan:<id>` row, converted like
  the entry's own amount.
- `ledgerEntries` reads those rows once (`dedupeKey LIKE 'sacco-loan:%'`) into a map from payment
  id to amount, and passes it to `_toLedgerEntry`. A per-row subquery was tried and dropped: the
  only index on `dedupe_key` leads with `account_id`, so it would scan the table for every row.
  The read starts alongside the method's other reads and is awaited later. Awaiting it in sequence
  made a widget test on Home stop finishing, since every extra wait in a fake-async test needs
  another pump.
- New `savedByTransferOf(LedgerEntry)` in `ledger_role.dart` returns the amount less
  `loanPartMinor` when `isSavedByTransfer`, otherwise 0. Every place that adds `entry.amountMinor`
  as saved uses it instead:
  - `ledger_totals.dart:87,116`
  - `month_plan.dart:318,327`
  - `year_figures.dart:85`
- The loan part keeps counting as debt repayment, which is right. The SACCO's balance and the
  loan's remaining balance don't change.

## Alternatives considered

- **A: keep the time zone in the encrypted database only, and hold the first frame until it's
  read.** The database opens only after unlock, so the lock screen and setup would still compute
  at the device offset, and the shell would need a loading gate. Rejected: the look already solved
  this with a copy in the secure store.
- **A: on a change, invalidate the providers that watch `ledgerChangesProvider` instead of
  restarting.** That covers 81 providers, but more than 500 places read dates. Anything not
  watching it (reminders, Plan periods, cached ones) would keep the old offset. Rejected as
  incomplete.
- **A3: store every date-only value as UTC midnight now.** This is right, but it means 7 more
  tables and their migrations, and with A1 those only move when the person really changes zone.
  Deferred; done for day closes only, because there a mismatch writes a duplicate row.
- **B: mirror only the contribution into the SACCO.** The two sides of the pair would then have
  different amounts. The journal books such a difference as a fee lost on the way, which would add
  6,000 of fees. Rejected.
- **B: count any loan repayment out of a savings account as negative saving.** This is arguably
  right in general, but it changes figures for people who repay a bank loan from savings, which
  nobody has reported as wrong. Rejected as wider than the bug; can be revisited.

## Changes

- `lib/main.dart`: reads the time zone copy with the look and sets `UserTimeZone` before `runApp`.
- `lib/src/features/timezone/application/timezone_controller.dart`:
  - `readStartupTimeZone`;
  - the copy is written on build and on set;
  - with `isAuto`, the offset is refreshed from the device;
  - the app restarts when the offset in force changes.
- `lib/src/app.dart`: listens to `timeZoneControllerProvider`.
- `startupTimeZoneProvider` (in `timezone_controller.dart`), overridden in `main`.
- `lib/src/data/repositories/sacco_links.dart`: wider "already taken" window in `takeCheckOffs`.
- `lib/src/data/repositories/day_closes_repository.dart`: reads and writes `day` at UTC midnight.
- `lib/src/data/database/app_database.dart`: **migration 63 → 64** moves `day_closes.day` to UTC
  midnight and removes duplicates; `schemaVersion` becomes 64.
- `lib/src/domain/ledger/ledger_entry.dart`: `loanPartMinor`, carried through the entry's copying
  method (`_with`).
- `lib/src/data/repositories/transactions_repository.dart`: the loan-part map, passed to
  `_toLedgerEntry`.
- `lib/src/domain/ledger/ledger_role.dart`: `savedByTransferOf`.
- `ledger_totals.dart`, `month_plan.dart`, `year_figures.dart`: use `savedByTransferOf`.

## Acceptance criteria

- [ ] On a cold start with a saved time zone that differs from the phone's, the first frame and
      every provider already use the saved offset, without opening Profile.
- [ ] With Device location, after the phone's zone changes, the next start uses the new offset,
      and Profile shows it.
- [ ] Choosing another time zone in Profile recomputes Home's month totals: a transaction at 1 Nov
      01:30 EAT moves between October and November as the zone changes.
- [ ] `takeCheckOffs` run at +3 and then at 0 (and the reverse) for the same payday inserts one
      payment, not two.
- [ ] A day close saved at +3 is found with `on(day)` at 0, and saving it again replaces it.
- [ ] After migration 64, a database with one day close saved at +3 and a duplicate at 0 for the
      same day has one row for that day, the later one.
- [ ] A 10,000 SACCO payment with a 4,000 contribution and a 6,000 instalment gives LedgerTotals
      saving 4,000 and repayment 6,000. Plan's Savings line shows 4,000 and the loan line 6,000.
      The SACCO's balance is +4,000, and the loan's remaining balance drops by 6,000.
- [ ] A SACCO payment with no loan, and a transfer into a savings account that isn't a SACCO,
      count as saved in full, as before.
- [ ] `tool/check` passes, and the tests below pass at `TZ=UTC` and `TZ=Africa/Nairobi`.

## Edge cases

- **No copy in the secure store** (first start after this update, after a restore, or after a
  secure store wipe): the device offset is used until unlock; the settings are then read, and if
  the offset differs the app restarts once.
- **The secure store can't be read:** fall back to the device offset, as `readStartupLook` does.
  Never block the start.
- **A different time zone per space:** not possible. The settings live in Personal
  (`mainSettingsRepositoryProvider`), so every space uses one zone, as today.
- **Restart loop:** a restart happens only when the offset after the read differs from the one in
  force, and the copy is written before restarting, so the next start matches and doesn't restart.
- **A loan part in a different currency from the payment:** `loanPartMinor` is converted like the
  entry's amount. If it can't be converted, the entry keeps its own currency as today and the part
  is subtracted in that currency.
- **A loan part larger than the payment:** can't happen, because `splitSaccoPayment` caps it. If it
  did, `savedByTransferOf` clamps at 0.
- **The person unmatched the SACCO pair:** the payment is no longer an own transfer into savings,
  so `savedByTransferOf` is 0 and the loan part isn't subtracted twice.
- **Day close duplicates with the same `closedAt`:** the one with the higher id is kept.

## Test plan

- Unit, `test/features/timezone/startup_time_zone_test.dart`:
  - the copy is read;
  - with no copy, or one that can't be read, the device offset is used;
  - with `isAuto`, the device offset is used;
  - building the controller writes the copy;
  - a different offset triggers a restart, through a fake `AppRestarter`, and the same offset
    doesn't.
- Data, `test/data/day_closes_offset_test.dart`:
  - save at +3, find at 0, save again, one row;
  - the migration test, from v63 with a duplicate pair, leaves one row with the later close.
- Data, in `test/data/sacco_and_account_edits_test.dart`: a 9,500 payment (3,000 contribution
  and a 6,500 instalment) and a 3,000 one, through the real `ledgerEntries`. `loanPartMinor` is
  carried; LedgerTotals saving is 6,000 and repayment 6,500; Plan's Savings line and Your year's
  saved amount are both 6,000. Plan's loan line isn't checked there: without the auto-categoriser
  the loan part has no category, which this change doesn't touch.
- The check-off tests are in the same file: +3 then 0, 0 then +3, and +3 then −5.
- Run the new and the touched tests at `TZ=Africa/Nairobi` as well as UTC.

## Rollout & rollback

Ships in the next release, with no flag. Migration 64 rewrites only `day_closes`, a small table.

Rollback: revert the commit. Migration 64 isn't reversible in code, but the old code still reads
UTC-midnight rows: they show on the right day for offsets ≥ 0 (EAT), and its lookups miss them at
other offsets, as they do today. Totals go back to counting SACCO payments in full.

## Open questions

1. **Restarting on a time zone change** reloads the app in a new provider scope, which most
   likely brings the lock screen back. Is that acceptable for a setting changed this rarely? The
   alternative is the partial refresh rejected above.
2. **Day closes migration:** it is in scope here, because duplicates are a data error. It can be
   split out if you'd rather ship A1, A2 and B without a schema change.
