# Audit B — Journal posting, opening/closing balances and reconciliation

Repository (branch ledger-phase-1). Synthetic data only. Nothing under `lib/`, `test/`, `docs/`, `tool/` was changed.
Reproducing tests: `test_audit/` (4 files). Each asserts the **correct** behaviour, so a failure proves the defect.

Run: `flutter test --no-pub test_audit/<file>_test.dart`

| File | Result at time of audit |
|---|---|
| `test/domain/books/journal_domain_audit_test.dart` | 4 fail (B2, B3, B6, B9), 1 pass (invariant control) |
| `test_audit/reconciliation_repo_test.dart` | 6 fail (B1 ×2, B4, B5, B7, B8) |
| `test_audit/explanations_test.dart` | 3 fail (B10, B11, B12) |
| `test_audit/journal_property_test.dart` | P1 pass, P3b pass (controls); P2 fail 101/300 seeds, P3 fail 101/300, P4 fail 64/300 |

What holds (verified, good news): every entry `postJournal` produces balances per currency; the stored journal refuses an unbalanced entry (`_JournalWrites.post` → `checkBalanced`, journal_repository.dart:1078-1088); the journal ends at the bank's own figure (P1, 300 random histories); after the first reported balance, each unexplained segment posts exactly one `balanceDifference` of exactly the missing net (P3b); `(source, sourceId)` was unique in every tested output. Closed months are not rewritten in the *journal* (post-forward works for `balances(at:)`).

---

## Confirmed defects

### B1 — `openGaps()` nets opposing differences and counts confirmed corrections as open
- **Severity:** Medium (no direct balance error; false "reconciled" signal, used as the reconciliation oracle in 8 existing tests and in upgrade logging).
- **Location:** `lib/src/data/repositories/journal_repository.dart:912-926` (sums every `balanceDifference` posting to `money:<id>`, then `out.removeWhere((_, gap) => gap == 0)`; filters only by source, not by the contra account).
- **Tests:** `test_audit/reconciliation_repo_test.dart` "B1 … opposing differences" → **FAIL** (`{}` returned while 2 live `balanceDifference` entries exist); "B1 … confirmed correction" → **FAIL** (`{1: 330000}`).
- **Example:** bank opened 0; 5 Sep −100 balance 9,900; 1 Oct −100 balance 14,800 (records 9,800 → +5,000); 1 Nov −100 balance 9,700 (records 14,700 → −5,000). Expected: two open items (+5,000, −5,000). Actual: `openGaps() == {}`. Second case: two M-Pesa balances in the same minute with a same-minute "It's just a correction" (posted to Balance corrections, Not yet sorted = 0). Expected `{}`; actual `{mpesa: 3,300}`.
- **Root cause:** suspense is read as an account balance, not as a list of items; source kind used instead of contra account.
- **Affected:** `JournalRepository.backfill` logging (jr.dart:951-972), all tests asserting `openGaps(), isEmpty` (test/data/journal_sync_test.dart:295, currency_transfers_month_test.dart:254, journal_replay_month_test.dart:314, savings_repository_test.dart:598, money_in_another_currency_test.dart:302/328/571, features/spaces/money_repair_test.dart:207) — they cannot detect offsetting errors. Books' Not yet sorted balance nets the same way.
- **Fix:** return per-entry items `{entryId, accountId, at, gapMinor, contra}` where contra == `notYetSorted`; "reconciled" = zero open items. Make `reconciliation_exceptions` (or a derived view) the item list (see B13).
- **Migration:** none for stored data (read-only change). Tests relying on `openGaps` must be re-read; some may start failing legitimately.

### B2 — The first reported balance silently replaces the opening balance (typed, statement or bank-set)
- **Severity:** High. Any amount of missing history before the first balance-bearing message is absorbed into Opening balances with no gap, no item and no flag, even when the person typed the opening.
- **Location:** `lib/src/domain/books/journal.dart:249-256` (`start = walk.checkpoints[first] - upToFirst`, regardless of `account.openingSource`); `lib/src/domain/ledger/balance_check.dart:235` (`previous != null` — the first checkpoint is never compared with the opening). `AccountOpening.openingSource` exists (balances.dart:34) but neither reads it.
- **Tests:** `test/domain/books/journal_domain_audit_test.dart` "B2" → **FAIL** (opening posted 13,000 instead of typed 10,000; no Not yet sorted; no gap). Property P2 in `journal_property_test.dart` → **FAIL in 101/300 random histories**; P3 fails on exactly the same seeds while the control P3b (segments after the first balance) passes — the defect is isolated to the opening.
- **Example:** opening typed 10,000 on 1 Nov (`userSet`); 5 Nov payment 1,000, bank says 12,000. Expected: opening 10,000; unexplained +3,000 (Not yet sorted) shown in the balance check. Actual: opening 13,000; Not yet sorted 0; `checkAccount(...).gaps` empty.
- **Root cause:** design choice "the first reported balance says what the account started from" applied unconditionally; no distinction between *known* and *derived* openings.
- **Affected:** Opening balances equity, income/expense completeness, Not yet sorted, Books, balance check, Financial health. Displayed balances/net worth are not wrong (they follow the bank) — the *explanation* is invented. Note the test oracle `test/helpers/balance_oracle.dart:41-48` walks back from the first checkpoint too, so the existing suite agrees with itself.
- **Fix:** if `openingSource` ∈ {userSet, statementImported, bankReported}: keep it, post the difference at the first checkpoint as a `balanceDifference` to Not yet sorted and show it as a gap ("Your opening balance and the first message don't agree"). If `unknown`/null: derive it, but mark the opening entry `derived` (memo/flag) and expose "opening inferred from first balance on <date>".
- **Migration:** reposting changes Opening balances and Not yet sorted for affected accounts (money balances unchanged). Must be preceded by a before/after report per account listing the new open item; never auto-resolve it. Accounts created before `openingBalanceSource` existed (null) should be treated as derived to avoid flooding users.

### B3 — Balance-check tolerance disagrees with journal postings
- **Severity:** Medium (≤ 1 currency unit per gap, but unbounded in count; silent "matches").
- **Location:** `balance_check.dart:195, 237` (`(reported - expected).abs() > tolerance`, tolerance = `claimToleranceMinor` = 1 unit, balances.dart:67-73); `journal.dart:304` posts any `gap != 0` to Not yet sorted. `home_health.dart:43` labels ≤1 unit "rounding". `balances.dart:293-299`: a claimed balance within tolerance becomes a checkpoint, so a reader-guessed figure can move the journal by up to 1 unit.
- **Tests:** `journal_domain_test.dart` "B3" → **FAIL** (journal holds 148 minor in Not yet sorted; check says `matches`, 0 gaps). Property P4 → **FAIL 64/300** seeds (any missing amount < KES 1).
- **Example:** M-Pesa 5,800 → pay 50.50, message says 5,749.99 (records 5,749.50) → pay 100, says 5,650.98 (records 5,649.99). Expected: check and journal agree (two items of 0.49 and 0.99, or none if a documented rounding account exists). Actual: badge "matches"; Not yet sorted 1.48.
- **Root cause:** two independent definitions of "reconciled".
- **Fix:** one function decides "gap" for both; tolerance 0 for reported balances (M-Pesa/bank prints exact cents). If a rounding policy is wanted, post sub-unit differences to an explicit "Rounding differences" account with the rule named, and show it.
- **Migration:** repost; small new items may appear; show as low significance.

### B4 — Unresolved differences older than 90 days disappear; a latest balance that is off shows "matches"
- **Severity:** High (status badge contradicts the journal; Home/Balances stop warning).
- **Location:** `lib/src/features/balances/application/balances_providers.dart:36` (`balanceCheckDays = 90`), `:274`, `:323-341` (gaps filtered by `g.to` in window; `check.status == off` with no gap in window becomes `BalanceStatus.matches`), `:371` (`unresolvedGap` false → `BalanceState.known`).
- **Test:** `reconciliation_repo_test.dart` "B4" → **FAIL**: journal Not yet sorted −5,000 for the account, overview `status == matches`, `needsALook == false`.
- **Example:** bank opened Jun; 1 Jul balance 10,000; 1 Aug −100, bank says 4,900 (its last message). Today 20 Dec. Expected: status off / needs a look. Actual: "matches".
- **Root cause:** a display window is applied to the *existence* of unresolved items instead of to which items are listed first.
- **Affected:** Balances overview, Home warnings, `balanceState`, Financial health; quiet accounts (savings, rarely-messaging banks) are the most exposed.
- **Fix:** never drop an unresolved item by age; the window may only sort/collapse ("Older differences (3)"). `latestOff` must come from the unfiltered check.
- **Migration:** none (read-side). Users may see old items reappear — explain as "older differences that were never resolved".

### B5 — Closed-period totals change: post-forward protects journal balances but not the period totals the app shows
- **Severity:** High for business/tax users (closed month's spending/income/fees change after close).
- **Location:** `lib/src/domain/books/journal_balances.dart:145-157` (`partsOf` sums all of a transaction's entries regardless of date, including the forwarded reversal and repost), consumed by `domain/ledger/ledger_totals.dart:149`, `domain/plan/month_plan.dart:350/524/561`, `domain/insights/spending_charts.dart:245`, `domain/tags/tag_totals.dart:44`, which bucket by the *transaction's* date. No guard on editing a transaction dated in a closed month.
- **Test:** `reconciliation_repo_test.dart` "B5" → **FAIL**: after closing Oct and editing an Oct payment 2,500 → 3,000, `journal.balances(at: 1 Nov)` keeps 7,500 (correct) but `LedgerTotals.of(Oct, journal: …)` spending = 3,000 (expected 2,500, with the +500 in December).
- **Root cause:** two period models: journal by entry date (post-forward) vs totals by transaction date with net-of-all-time parts.
- **Fix:** `partsOf(e, asOf/period)` — sum only entries whose (logical/forwarded) date falls in the period; or have period totals read `flowOf` per account over the period. Optionally block or warn on edits inside a closed month (owner decision).
- **Migration:** none to stored data; reports for closed months return to their closed snapshot; compare against `period_closes.snapshot_json` on first run.

### B6 — A difference between paired transfer amounts is booked as a fee
- **Severity:** Medium–High (overlaps the transfers reviewer; lives in journal.dart).
- **Location:** `lib/src/domain/books/journal.dart:357-368` (`lost > 0 ? BookAccount.fees : notYetSorted`), `own_transfers.dart:139-148` (`transferShortfall = out − in`, no cap), auto-pairing allowance `own_transfers.dart:76-81` (KES 100 or 2% with no printed fee).
- **Test:** `journal_domain_test.dart` "B6" → **FAIL**: `findOwnTransfers` auto-pairs 20,400 out / 20,000 in (no fee printed) and the journal posts **KES 400 to Fees**. A manual `match()` of any two amounts books the whole difference as a fee.
- **Root cause:** classification chosen because it closes transit.
- **Fix:** only the printed fee (or a fee from a confirmed tariff table) is a fee; the rest of the shortfall stays in Money in transit / Not yet sorted as an "amount differs" item requiring confirmation.
- **Migration:** repost moves those amounts from Fees to an open item; spending-on-fees totals drop; report per transfer.

### B7 — Corrections can be removed without a trail; gap corrections carry no reason or link
- **Severity:** Medium.
- **Location:** `lib/src/data/repositories/balances_repository.dart:193-207` (`undoCorrection` hard-deletes; no `deletedTransactions` row, no reason); `:176-190` `addGapCorrection` and `:157-172` `setBalance` store no reason/actor/gap reference (only optional `item`).
- **Test:** `reconciliation_repo_test.dart` "B7" → **FAIL** (`deleted_transactions` empty after undo). (Journal keeps a reversal row, but the record of *what the person authorised and why* is gone.)
- **Fix:** route undo through `TransactionEdits.delete(id, reason:)`; add `reason`, `authorisedAt`, and `gap_from_id/gap_to_id` (or exception id) on corrections; keep corrections beyond the 30-day "Recently deleted" purge.
- **Migration:** additive columns; existing corrections get `reason = null (legacy)`.

### B8 — One-tap "Cash withdrawal" (KES 50 multiple) creates unverifiable cash
- **Severity:** Medium. Assessed honestly: it is labelled a guess (`CashLead.exact == false`, gap_leads.dart:90-98), never applied automatically, needs a tap, posts as an own transfer (not spending) and has Undo. Those are right.
- **Problems (confirmed):** (a) the only evidence is `minor % 5000 == 0` (gap_leads.dart:101, offered at :205-210) — true of most round KES gaps, including missed payments; (b) accepting it adds the amount to the Cash account, which has no checkpoints, so On hand and net worth rise by the gap and nothing will ever contradict it; (c) the two rows are plain `source: manual` (features/balances/data/missing_entries.dart:7-25, balance_actions.dart:182-224) with no flag that they were inferred or link to the gap.
- **Test:** `reconciliation_repo_test.dart` "B8" → **FAIL**: before, M-Pesa + Cash = 4,000 (gap −1,000 in Not yet sorted); after applying what the button does, gap closes and total = **5,000**.
- **Fix:** keep the lead but require the person to confirm they hold the cash (or prompt a cash count); mark rows `origin = inferredFromGap` with the gap reference; if Cash is later counted, show the difference against this inference.
- **Migration:** none mandatory; optionally tag existing manual withdrawals created at `missingAt(gap)` times.
- **Status (2026-12-21):** fixed in part, repro retired by owner decision. P0.1 (58ad40f) removed the one-tap offer: a round gap is no lead (`test/domain/ledger/gap_leads_test.dart`, `test/features/balances/gap_fixes_test.dart`). An entry the person adds in Add what's missing, a cash withdrawal included, is linked to the gap's item (`reconciliation_exceptions` status `explained`, `resolution_transaction_id`; `test/data/gap_link_audit_test.dart`). The repro expected M-Pesa + Cash to stay at 4,000 after the person records a 1,000 cash withdrawal; with the guess gone, that withdrawal is the person's own statement, so Cash rising by 1,000 is correct. No cash-count prompt was built.

### B9 — Confirmed gaps are not linked to the correction that authorised them
- **Severity:** Low.
- **Location:** `journal.dart:304-322` keys the Balance-corrections entry to the *message* id; authorisation is inferred at read time by `confirmedByCorrection` (balances.dart:94-108: same instant, later order, equal wallet).
- **Test:** `journal_domain_test.dart` "B9" → **FAIL** (sourceId 2, the SMS, not 3, the correction).
- **Fix:** explicit link (correction → gap item), part of B7/B13.

### B10 — A coincidental arithmetic hint downgrades a large unexplained gap to "explained"
- **Severity:** Medium (Financial health misranks; the person is told the cause is known).
- **Location:** `lib/src/domain/home/home_health.dart:43-46` (any first hint other than missed/doubtful ⇒ `explained`); hints in `balance_check.dart:375-381` (`-2 * e.signedMinor == gap`) and `:404-415` (gap equals any Fuliza amount or fee).
- **Test:** `explanations_test.dart` "B10" → **FAIL**: unrecorded 10,000 receipt; unrelated 5,000 payment in between → `wrongDirection` → `explained` (expected `significant`).
- **Fix:** a hint is a *candidate*, not an explanation; significance only becomes "explained" when the person confirms or the hint is evidence-based (same receipt code, same message hash).

### B11 — Automatic repairs hard-delete stored transactions with no trail
- **Severity:** Medium (silent history rewrite; runs again whenever reader versions change — balances_providers.dart `pairHistoryOnceProvider`, balances_repair.dart:101-148).
- **Location:** `lib/src/data/repositories/balances_repair.dart:496-514` (`_removeInto` deletes), used by `removeMessageCopies` (:298-366) and `mergeStatementCopiesAbroad` (:370-480, 0.1% amount tolerance).
- **Test:** `explanations_test.dart` "B11" → **FAIL** (row removed, `deleted_transactions` empty).
- **Fix:** soft-delete into a `repair_log` / `deleted_transactions` with reason, repair version, kept id; produce a per-run before/after balance comparison; allow undo.
- **Migration:** additive table; past repairs cannot be reconstructed (document).

### B12 — "It went to Fuliza" lead is offered as exact on gap size alone
- **Severity:** Medium (one tap books a loan repayment because it closes a gap).
- **Location:** `gap_leads.dart:56-65` (`FulizaLead.exact => true`), condition `:186-200` (money in ≥ gap and gap ≤ owed + charge allowance); applied via `addFulizaRepayment` (balance_check_screen.dart:742-754, balances_repository.dart:116-132).
- **Test:** `explanations_test.dart` "B12" → **FAIL** (lead offered, `exact == true`, for a 600 gap that could equally be a missed payment).
- **Fix:** `exact` only when a Fuliza repayment message or the balance arithmetic of the money-in message itself proves it; otherwise present as a candidate with the other explanations.

### B13 — `reconciliation_exceptions` is not the source of truth and can orphan
- **Severity:** Low (confirmed by code path).
- **Location:** `ledger_controls_repository.dart:16-74`: rows keyed by `(accountId, gap.from.occurredAt, gap.to.occurredAt)`; `exceptions()` (:79) has no caller; `openGaps()` does not read it. A message inserted inside a window changes both keys → the "still waiting"/"ignored" answer detaches and the old row stays `open` forever; "ignored" does not change any posting (gap stays in Not yet sorted).
- **Worked example:** gap 1 Oct→1 Nov marked "Ignore: bank error"; a statement import adds a 15 Oct balance line → gaps become 1 Oct→15 Oct and 15 Oct→1 Nov; `exceptionFor` returns null for both; the ignored item reappears unannotated.
- **Fix:** key exceptions to the journal `balanceDifference` entry (source id = checkpoint transaction id) and carry them across reposts; `openGaps` = items with status open.

### Still present from earlier audits (code evidence, not re-tested)
- **LG-09 float FX:** journal_repository.dart:1242, 1252 (`/` then `.round()` on doubles), :777, :791 (`fxRateMicros / 1e6`, `amountMinor * rateMicros / 1e6`), and a silent residue plug to the largest line (:801-816).
- **LG-12 manual ids:** journal_repository.dart:1147-1170.

---

## Hypotheses (not confirmed)

| ID | Hypothesis | Where | What would confirm it |
|---|---|---|---|
| H1 | Double-tap on a gap fix ("Correct", "Cash withdrawal", "It went to Fuliza") applies it twice before the sheet pops | balance_check_screen.dart `act`/`undoable` (:415-445) | widget test tapping twice quickly; expect one correction |
| H2 | Key collision `(exchange, e.id)` between `_postOne(accountSide)` and `_exchange` for a foreign-currency transaction that is also half of a cross-currency transit pair → repost churn each sync | journal.dart:96-104, 160-205, 375-385; jr.dart `byKey.remove` :531 | property test asserting unique keys with mixed `moved` + cross-currency pairs; sync twice, expect 0 posted |
| H3 | Entries before the opening date post into P&L and make pre-opening balances negative; Opening balances equity shifts when older history is imported | journal.dart:236-247, 257-268 | import statement lines before opening; read `balanceOf(money, at: before opening)` and month income |
| H4 | WalletWalk treats any shortfall on money-in while Fuliza is owed as repayment + charges up to owed + allowance (classification closes gap); journal posts the remainder to Fuliza charges via `fulizaWork` | balances.dart:256-266; journal.dart:378-395 | test: owed 1,010, money in 2,000 with balance short by 1,500 for an unrelated missing payment → charges booked. (Fuliza reviewer's area.) |
| H5 | `mergeStatementCopiesAbroad` 0.1% tolerance deletes a genuine same-day statement line | balances_repair.dart:427-441 | two real lines, one within KES 129 of a USD 1,000 card payment |
| H6 | Day close save replaces the earlier close (no history); a stale `cash` value could book the cash difference twice | day_closes_repository.dart:45-63; close_day_screen.dart:66-98 | close the same day twice in one session |
| H7 | `stateSameMinuteCorrectionsOnce` rewrites stored corrections (adds a stated balance) once per space without a log | correction_repair.dart:25-90 | upgrade fixture: compare before/after; check no trail |
| H8 | `rebuild()`/`markForRebuild` on upgrades reposts everything with no before/after position report (LG-08) | jr.dart:951-985; balances_providers.dart `pairHistoryOnceProvider` | upgrade test that snapshots `balances()` before and after |

---

## Prior audit findings — status

| ID | Finding | Status | Evidence |
|---|---|---|---|
| LG-01 | Unbalanced entries storable | **Fixed** (stored journal); constructor still accepts | `_JournalWrites.post/postRated` call `checkBalanced()` (jr.dart:1078-1088); `JournalEntry` ctor (books.dart:98-106) does not assert |
| LG-02 | `openGaps()` nets opposing differences | **Still present** (+ counts confirmed corrections) | B1 tests fail |
| LG-03 | No period close; backdated reversals | **Partly fixed** | `period_closes`, `ClosedPeriods`, post-forward in `_place` (jr.dart:1063-1076); but B5 (totals by transaction date change), no edit guard |
| LG-04 | No uniqueness of live entry per source | **Partly fixed** | trigger guard v82/v85 (journal_guard.dart); keyed by memo+currency, not a constraint on `(source, sourceId)` |
| LG-05 | Business-book entries generated, not stored | **Fixed** (books read stored journal) | books_providers.dart builds `Books.of(const [], journal: …)`; doc 13 run 52 |
| LG-06 | Restock depends on role at read time | **Fixed with LG-05** (posted, reposted with history) | — |
| LG-07 | Corrections lack actor/reason | **Partly fixed** | `journal_entries.reason` only for forwarded closed-period entries; ordinary reversals and balance corrections have none (B7) |
| LG-08 | `rebuild()` rewrites history wholesale | **Still present** | backfill only logs in debug (jr.dart:951-972); no before/after |
| LG-09 | Float FX revaluation | **Still present** | jr.dart:1242, 1252, 777, 791 |
| LG-10 | Currency boundary in consumers | Not re-verified (other reviewer) | — |
| LG-11 | P2P money-in as income | Not my area | — |
| LG-12 | Manual ids in flush | **Still present** | jr.dart:1147-1170 |
| 07 "Reconciliation exceptions" | Each gap an item; `openGaps` reads open rows | **Partly built** | table + per-gap answer exist; `openGaps` ignores it; orphaning (B13) |
| 07/08 "opening unknown ≠ 0, incomplete" | — | **Partly** | `openingSource` exists but journal/check ignore it (B2) |
| 13 run 34 "still waiting kept per gap … not netted" | — | **True for the answers table; false for `openGaps` and Not yet sorted** | B1 |
| 13 run 49/52 "closed periods verified for every journal path" | — | **True for journal balances; not for period totals** | B5 |
| 14 N01–N04 | payday, loan reconciliation, v66, savings estimates | Out of area B; N02's "never call a lower lender balance interest" principle is the right model for B2/B6/B10/B12 | — |
| 18 | consulting postings | Out of area B except: the journal funnel (`_JournalWrites`) and `_ratedShape` reviewed, float conversion at jr.dart:791 applies to consulting lines | — |

---

## Proposed enhancements (not defects)

### Reconciliation state model
Make each reconciliation decision a stored, typed item linked to evidence:

| State | Meaning | Posting | Evidence required | Who can move it |
|---|---|---|---|---|
| `verified` | Movement proven by a primary source | normal posting | message code / statement line / receipt | system |
| `inferredSupported` | Derived but backed by independent evidence (e.g. M-Pesa balance arithmetic on the *same* message, Fuliza repayment SMS, matching receipt codes on both sides) | normal posting, `origin=inferred` | ≥2 independent facts, named | system; person can reject |
| `ambiguousNeedsConfirmation` | A candidate explanation exists (size match, time window, KES-50 multiple) | stays in Not yet sorted / transit | the candidate list | person only |
| `pendingSettlement` | Money left one account, not yet seen on the other, within a window | Money in transit; **not** in displayed balances | the outgoing side | system (expires to unexplained) |
| `unexplainedDifference` | Reported balance ≠ records | Not yet sorted, one item per checkpoint | the two checkpoints | person |
| `authorisedCorrection` | Person accepted a figure | Balance corrections | reason, time, link to the item, original values | person; undo keeps trail |

Rules: no item is netted with another; age never hides an open item; a candidate never becomes a classification without a person or `inferredSupported` evidence; every state change is logged (who, when, why, before/after amounts).

### Other enhancements
- One `reconcile(account, entries)` function used by both journal and balance check (fixes B3 class permanently).
- Opening model: `{amount, source, asOf, derived: bool}`; derived openings carry the checkpoint they came from.
- `partsOf(e, period)` / period flows so every period figure is a journal flow (B5).
- Repair framework: dry-run → diff report (rows, balances per account, P&L per month) → apply in one transaction → log → undo; idempotent by version.
- Integer-only FX with explicit rounding rule and a named rounding account; no residue plug into the largest line.
- Replace `openGaps()` with `openItems()` returning items; Books shows Not yet sorted as an item list.

---

## Test ideas (invariants and property tests)

Generators should maintain an independent TRUE ledger and derive reported balances from it (as `test_audit/journal_property_test.dart` does), never from the app.

Invariants:
1. Every entry sums to zero per currency (passes today).
2. `money(a)` at the last checkpoint == the checkpoint's figure (passes).
3. **Opening preserved:** if `openingSource` is known, opening entry == typed opening (fails, B2).
4. **Item-exactness:** for each checkpoint segment, Σ `balanceDifference` == Σ missing movements in that segment; count of items == count of non-zero segments; no netting across segments (passes after first checkpoint; fails for first, B2).
5. **One definition of gap:** `checkAccount` gaps == journal `balanceDifference` items to Not yet sorted (fails, B3).
6. **No age hiding:** overview open items == all unresolved items irrespective of date (fails, B4).
7. **Closed periods:** for a closed month, every period total (LedgerTotals, month plan, tag totals, tax) == closed snapshot after any edit (fails, B5).
8. **Fees are evidenced:** Σ Fees == Σ printed fees + Σ confirmed tariffs (fails, B6).
9. **No invented money:** total money across accounts changes only by recorded movements or authorised corrections; inferred leads accepted without confirmation do not change it (fails, B8).
10. **Trail completeness:** every removed or changed transaction has a log row (fails, B7, B11).
11. **Idempotency:** `sync()` twice → second posts 0, reverses 0, for random histories including cross-currency and foreign-moved entries (probe H2).
12. **Replay determinism:** shuffle insert order / ids → same journal shape and balances.
13. **Opposing discrepancies:** random pairs of equal-and-opposite missing movements in different segments must yield two items each time.
14. Rounding: many small FX withdrawals sum exactly with integer conversion (LG-09).

Sequence features to randomise: missing / duplicated / delayed SMS, statement overlaps, equal-amount unrelated payments, transfers with and without fees, Fuliza draws/repayments, corrections (same-minute and later), unknown vs typed openings, closed months with later edits, quiet accounts (> 90 days without messages).
