# 10 · Significance of balance differences, and reported issues

Owner decision 6, as revised: **nothing automatic interrupts Home.** Balance
differences, unreadable messages and messages to check are listed in
Financial health below Safe to spend. Only an issue the person reports
rises to a banner, and that banner sits **below** Safe to spend.

## 1. Significance rule (implemented, `lib/src/domain/home/home_health.dart`)

`significanceOf(gap, currency)` grades a balance difference. It never
creates or edits an entry.

| Order | Test | Result |
|---|---|---|
| 1 | `|gap| ≤ 1 unit` of the currency (`claimToleranceMinor`, from its minor-unit digits: KES 1.00, UGX 1) | `rounding` (already not a gap in the balance check) |
| 2 | first hint is a known pattern: counted twice, wrong account, wrong way round, own transfer missing a side, Fuliza draw/fee timing | `explained` (the fix is named in Balance check) |
| 3 | `|gap| ≥ 1,000 units` | `significant` |
| 4 | `|gap| < 100 units` | `minor` |
| 5 | otherwise: `|gap| ≥ 5 %` of max(\|reported balance\|, flow between the two checkpoints) | `significant`, else `minor` |

Effects: a `significant` current gap is titled in the error colour in
Financial health. Every grade stays discoverable in Financial health and
Balance check; none is hidden and none interrupts Home. Constants:
`significanceFloorUnits = 100`, `significanceCeilingUnits = 1000`,
`significanceSharePercent = 5`. Tests: `test/domain/home/home_health_test.dart`.

## 2. Reported issues (mockups 08 and 09: awaiting approval, not built)

- Safe to spend stays first; "Calculation" shows the real
  calculation from `homeSafeProvider` with records per line.
- "Report issue" opens an auto-filled sheet (about, account,
  period, the value the app shows; expected value and note optional).
- One consolidated banner below Safe to spend: "Open issues (n)" + Review. Actions on
  an issue: Review, Hide from Home (still open in Financial
  health), Resolved.
- Status shown apart: *acknowledged/resolved by you* vs *verified by the
  engine* (the account's current gap is null and the fingerprint changed).
- Re-evaluation: each issue stores a fingerprint (hash of ids, amounts and
  balances of the entries on its account in its period). When the
  fingerprint differs, the issue shows "N records changed since you
  reported" and the engine check is re-run.

### Storage decision (no schema change)

Issues are stored as one JSON document under the app settings key
`reported_issues.v1` in the **space's own encrypted database** (each space
already has its own database, `space_databases.dart`). Each issue carries
`accountId` (nullable for space-wide totals), period, kind, shown value,
expected value, note, fingerprint, status, `dismissedFromHome`,
`createdAt`, `resolvedAt`.

- Isolated by space: a different database per space.
- Isolated by account: every query filters on `accountId`; an account's
  issues are dropped from the document when the account is deleted.
- Survives restart: stored in the database, not in memory.
- Backup restore: travels with the encrypted backup, because app settings
  are in the database the backup copies. Restoring brings back the issues
  as they were at backup time; their fingerprints are re-checked on the
  next load, so a restored issue whose records differ says so. Test planned:
  backup → restore round trip keeps the document.
- Nothing leaves the device.

A table is **not** needed while the list stays small (tens of issues) and
is read whole. If the owner wants querying, history across years or sync
of issues to group spaces, propose a `reported_issues` table instead
(needs approval).

Copy rule (owner): titles and labels are short nouns; never questions or
How/What/Why openings.
