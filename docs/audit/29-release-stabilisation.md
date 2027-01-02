# 29. Release stabilisation and verification

Branch `feat/release-integrity-stabilisation`, from `dev` at `0c96643`
(schema 116, the 0.10.0 release plus Dependabot #668). It answers the audit
of `d53e6cc`: moves between spaces, accrued against paid interest, Your
year, the settings migrations 114 to 116, and the release gates.

Passing tests do not prove the money is right. They show that each fix does
what its test says, on synthetic records. What is not proved is in section
6; what needs a real phone is in section 8.

## 1. Findings matrix

Severity: **critical** can lose, duplicate or wrongly count money; **high**
misstates a figure or a state; **medium** misleads or weakens a check;
**low** wording or tidiness.

| ID | Finding (verified on `0c96643`) | Severity | Status |
|---|---|---|---|
| MV-1 | A stopped move was finished by deleting the original before checking the copy was still there and whole (`finishRecorded`; `_switchBack` also dropped the home balance record early) | critical | Fixed |
| MV-2 | "Is this the original?" compared amount and date only; a re-filed, re-split or re-dated original was deleted as if unchanged | critical | Fixed (v117 fingerprints) |
| MV-3 | An owner could be confirmed with a move still unfinished or failed: only `copied` moves out of home were counted, post-check failures were swallowed, the owner was written confirmed before `setPending`, Undo with no previous owner had no tracking | high | Fixed, except Undo with no previous owner (L-3) |
| MV-4 | The move lock was keyed by the database object; each `SpaceDatabases.open` returns a new object, so recovery, owner changes, M-Pesa line moves and bulk moves did not exclude each other; `forMe` took no lock | critical | Fixed for one process (L-4) |
| MV-5 | `failed` was terminal and shown nowhere; no way to keep, settle or retry | high | Fixed: Moves to check |
| MV-6 | Notes claimed all or nothing: "Nothing moved" after a partial owner change, "Moved to X" from the transaction sheet whatever happened, no note at all when Move chosen stopped | medium | Fixed |
| MV-7 | A hand-typed payment moved outright from two connections at once could be copied twice | high | Fixed (lock by space id) |
| MV-8 | A split payment moves whole: its parts are not carried, and parts it had placed in other spaces are removed so it counts once (as `split_books_and_spaces_test` pins). The categories of the split are not kept | medium | Open by design (L-10); a hold was tried and reverted because it broke that behaviour |
| MV-9 | An account present in two databases is listed once (first space wins) and not reconciled | medium | Open (L-5) |
| IN-1 | Interest a lender adds (Dr Loan interest / Cr Borrowed) counted as money out though no money moved | high | Fixed (D-40) |
| IN-2 | Added interest later paid through a repayment's interest part was a cost twice, and Borrowed stayed raised | critical | Fixed (D-40) |
| IN-3 | A principal-only repayment of added interest is never shown as interest paid | medium | Open by rule (L-7) |
| IN-4 | Insights' costs card counted hand-paid interest twice (1,000 for 500) | high | Fixed |
| IN-5 | Doc 28 calls that card "interest paid"; it shows interest incurred | low | Fixed (doc 28 note) |
| WR-1 | Business "Net cash flow" included only operating cash, under a name that implies all cash | high | Fixed: Operating cash flow, with Borrowed, Debt repaid and Owner money beside it |
| WR-2 | Friend comparison matched on year and day count, not dates; no minimum coverage | high | Fixed: `pcyear3` codes with dates and an enough-records flag |
| WR-3 | Savings rate over 100% copy implied missing income was the only cause | low | Fixed |
| WR-4 | `year_figures.dart` doc said Personal Money out was spending only | low | Fixed |
| MG-1 | Own rates: the setting and the `own_rates` table were written in two steps, so a stop between them left them disagreeing | medium | Fixed: one transaction |
| MG-2 | A setting with one unreadable entry was deleted whole once the rest was carried (arrears, own-move answers, pairs, own rates; a non-list arrears value was deleted outright) | medium | Fixed: unread entries kept under the same key |
| MG-3 | Rates the store cannot hold exactly were skipped, then their snapshot or setting deleted as if carried | medium | Fixed: kept, and never taken as carried |
| MG-4 | Own-rate rows were compared and read without their base; a leftover `ownRates` was wiped at the next currency save | medium | Fixed: base checked; leftover kept as a conflict |
| MG-5 | A rate day with any row was never completed; missing currencies then fell back to the latest rates; reads could mix bases | medium | Fixed in part: days completed without overwriting, reads keep one base; the silent fallback in `rateOn` remains (L-15) |
| MG-6 | Nothing told anyone a migration had kept something back | low | Fixed: `upgrade.leftovers.v1`, names only, shown by the upgrade check |
| RL-1 | Screenshot publishing fails on a transient GitHub 500 | low | Fixed: retries |
| RL-2 | The only PDF statement import tests skip silently when PDFium is missing | medium | Fixed: fail in CI, named skip elsewhere |
| RL-3 | 377 skipped tests | — | Explained (section 7) |

## 2. Moves between spaces (D-41, schema v117)

### 2.1 Rule

A moved original is removed only when all of these hold at that moment:

1. the copy is still in the target space and holds the money it was written
   with (account, time, amount, direction, kind, fee, currency, exchange
   rate, interest part, transfer pair, left out of totals, split amounts);
2. the original is unchanged in money and in filing (category, payee, debt,
   loan, split categories, spaces and cost types) since the copy was written.

If the copy is gone or changed, or the original changed, nothing is removed:
the copy (if there) is left out of totals (decision 0036: the journal posts
it against Left out of totals, balances unchanged), the move stops at once as
`failed`, and the account's owner stays not confirmed. The money counts once,
in the space it came from. A copy that was only re-filed (another category)
is still whole and the move finishes.

If both are gone the move stops with nothing to remove or hide.

### 2.2 What the person can do (Account ownership, Moves to check)

Approved mockup. Each stopped move shows the name, amount, date, from and
to, why it stopped and where it counts.

| Action | Effect |
|---|---|
| Keep in {from} | Original stays and counts; marked as placed by the person, so no rule or owner moves it again. The copy stays left out of totals. `resolution = kept_here`. A later move that reuses that copy makes it count again |
| Use the copy (only when the copy is there) | The copy counts again; the original is removed by the normal finish step. `resolution = used_copy` |
| Try again | The copy counts again and the move is retried under the checks above; if the doubt is still there it stops again, counted once |

Reasons shown: "Changed in {from} after it was copied.", "The copy in {to}
is gone.", "The copy in {to} was changed.", "Gone from both spaces. Recently
deleted in each may have it.", "It could not finish."

### 2.3 Locks

`MoveLock` is keyed by the source space id in one process: every move out of
a space (recovery, owner changes, line moves, Move chosen, the transaction
sheet, Paid for me, For the business) takes its turn, whichever database
object it holds. The app has no background isolate or Workmanager entry that
moves transactions (checked). Two processes at once are not covered (L-4).

### 2.4 Owner changes

Owner and not confirmed are written in one statement
(`AccountOwnersRepository.set(pending:)`). An owner is confirmed only when
no move of that account is copied, waiting or stopped and unsettled, out of
or back into home. Each move reports `moved`, `unchanged`, `waiting` or
`stopped`; notes count them:

- "Moved to Duka." / "Nothing moved: it stays here."
- "3 moved to Duka. 1 stayed here. 1 stopped: see Account ownership."
- "KCB ••4410 now counts in Duka. 2 payments still to move."
- "That stopped part way. What moved stays moved; the rest moves when the
  app opens again."

### 2.5 Schema v117

Two nullable columns on `space_moves`: `fingerprint` (three 32-hex SHA-256
prefixes, `m:…;f:…;c:…`) and `resolution` (`kept_here` or `used_copy`,
CHECK). Owner approved ("Approve v117"; presented as one column, built as
two small additive columns, both nullable). Additive, one transaction, each
column checked before it is added, nothing rewritten. Moves recorded before
117 have no fingerprint and keep the old amount-and-time check. Tests:
`test/data/move_fingerprint_schema_test.dart`; the upgrade-every-version test
now starts from 117 (`test/data/old_schema.dart`).

### 2.6 Rule-change test

`test/data/space_move_journal_test.dart`, "an original changed since the
copy is never deleted": state `'copied'` (tried again up to five times) is
now `'failed'` at once, and the copy is left out of totals. Commented in the
test.

## 3. Accrued against paid interest (D-40)

Owner decision (2 Jan 2027): a repayment's interest part first clears
interest a lender already added to that loan.

- **Interest incurred (capitalised):** the lender adds 10,000. Debt +10,000,
  financial costs +10,000 in the month it is dated, cash out 0, balances
  unchanged, spending unchanged.
- **Cleared:** a later repayment's interest part, up to what was added
  (oldest first, same debt and currency, dated on or before the repayment)
  reduces the debt, counts as interest paid (cash out) and is not a new cost.
- **Excess:** only interest beyond what was added is a new cost.
- Hand-paid interest, principal, Fuliza (D-33) and D-36 (interest is never
  spending) are unchanged.

Posting: no stored transaction posting changes. The adjustments journal
posts one entry per (adjustment, repayment) pair, Dr Borrowed / Cr Loan
interest, dated at the repayment (`interestAdjustment/<adj>/paid-<tx>/<cur>`).
`LedgerTotals` gains `capitalisedInterestMinor`,
`capitalisedInterestPaidMinor`, `interestIncurredMinor`, `interestPaidMinor`
and `moneyOutMinor` (spending + fees − capitalised + capitalised paid);
`debtRepaymentMinor` stays principal. Home, Insights, Health, Ask, Activity
and Your year read `moneyOutMinor`.

Tests: `test/money_audit/interest_incurred_vs_paid_test.dart` (the 10,000
case, no double recognition, each figure on each screen, rebuild gives the
same), `test/domain/debts/added_interest_test.dart`. Protected and unchanged:
`loan_interest_cost_test`, `hand_payment_interest_test`,
`loan_interest_from_lender_test`, every Fuliza test, `fuliza_savings_spaces`.

Rule-change tests (money out only; each commented `D-40 rule change: was …`):

| Test | Was | Now |
|---|---|---|
| `test/features/home/loan_interest_adjustment_out_test.dart` | out 1,000,000 | 0 |
| `test/data/loan_interest_adjustment_test.dart` (Dec and Nov) | Home out 1,000,000 | 0 |
| `test/data/cross_feature_agreement_test.dart` | money out 16,030 (Home, Insights, Health, Ask); Activity week 2,000 | 14,030; 0 |
| `test/features/home/health_layer_test.dart` | 32,000 | 30,000 |
| `test/features/ledger/ledger_queries_test.dart:170` | 13,030 | 12,030 |
| `test/features/activity/activity_week_queries_test.dart` | '3,000' | '1,000' |

Books costs and profit are unchanged (costs 16,030).

## 4. Settings migrations 114 to 116

No schema change. Each step stays in one transaction and checks before it
writes, so a second run changes nothing (tested from 114 and from 115). No
table row is overwritten and no new source of truth is added: the tables
stay authoritative, the settings are evidence.

- **Atomic own rates** (`currency_service.dart` `_write`,
  `RateHistoryRepository.atomically`): the currency setting and `own_rates`
  are written in one transaction; a failing `setOwn` rolls the setting back.
- **Nothing deleted on a doubt** (`app_database.dart`, steps 115 and 116):
  when every readable entry is in its table, the setting keeps only the
  entries that could not be read, under the same key and shape, so a re-run
  cannot bring back rows the table has since removed. A setting with nothing
  readable, or of the wrong shape, stays untouched.
- **Unstorable rates** (`RateStore.unstorable`, `keeps`): a snapshot or
  `currency.rates` holding a rate the store cannot keep exactly stays; no
  rate is made up. Codes that are not three letters are skipped instead of
  stopping the upgrade.
- **Bases** (`RateStore.own(base:)`, `_ratesOf`, `completeDay`): own rates and
  day rates are read against one base; a table row against another base is a
  conflict and the setting keeps its `ownRates`; a save carries a leftover
  `ownRates` through. A partial day is completed only with the currencies it
  lacks, only when the snapshot's base matches, never replacing a row.
- **Diagnostics** (`upgrade_checks.dart`): `upgrade.leftovers.v1` holds
  `{"kept": ["<setting>: conflict|unparsable|unstorable"]}`, sorted, names
  only (never values, amounts or dates). The upgrade check reports each new
  name as a difference, so the existing upgrade notice shows and the
  pre-update copy is kept.

Tests: `test/data/settings_leftovers_schema_test.dart` (14),
`test/data/rate_store_bases_test.dart` (6),
`test/data/currency_settings_atomic_test.dart` (3). Fifteen of them fail on
the old code. No existing expectation changed.

## 5. Your year

Owner decisions (2 Jan 2027):

- **Operating cash flow:** the business figure keeps its value and is named
  for what it is: cash received less spending, fees, interest, tax and
  supplier payments. Borrowed, Debt repaid and Owner money in and out sit
  beside it, never netted in. Debt repaid excludes supplier payments already
  in cash out (L-9).
- **Friend comparison:** new codes `pcyear3` carry the first and last day
  covered, the months covered and an enough-records flag (at least 90 days
  and three months of spending). Figures are compared only when both sides
  have enough records over the same dates and months; otherwise the screen
  says why ("Not enough records", different dates or months). `pcyear2`
  codes compare the spending personality only, with "Your friend's code has
  no dates, so the figures can't be matched."; `pcyear1` stays refused.
- **Savings over 100%:** "…more than the KES X of income recorded. It may
  have come from earlier balances, borrowed money or income not yet sorted."

Changed expectations (each commented `Owner decision 2027-01-02: was …`):
`business_year_cash_test` (field rename and label), `year_balance_label_test`
(label and explainer), `year_compare_test` (code prefix and the date
wording), `your_year_test` (dated card), the Your year screenshot constructor.
No money value changed.

## 6. Limitations still open

| ID | Limitation | Severity |
|---|---|---|
| L-3 | Undo of a first owner (no previous owner): the owner record goes first, so if the app stops part way back, payments not yet returned stay in the other space and are not carried on by themselves (a copy already written is still finished by recovery) | medium |
| L-4 | The move lock covers one process; two app processes on one file (none exist today) are not excluded | low |
| L-5 | An account present in two databases is listed once and not reconciled | medium |
| L-6 | While a move waits for the next start (copied, not stopped), the payment is in both spaces and counts in both until it finishes | medium |
| L-7 | A repayment nobody split stays all principal: added interest it paid stays in the debt as capitalised (`capitalisedInterestOutstanding`), never shown as paid | medium |
| L-8 | Interest paid not linked to a loan, in another currency from its debt, on the cash basis or in single-account views clears nothing and counts as a cost when paid | low |
| L-9 | Business Debt repaid assumes supplier payments are filed under a debt-type category (clamped at 0) | low |
| L-10 | A split payment moved to another space arrives whole, filed as the payment was; the split's own categories stay behind (the money counts once) | medium |
| L-11 | A debt-linked payment filed under Loan interest with no split posts as principal (changing it needs a repost) | low |
| L-12 | Own-rate rows against a base other than the one the settings name are no longer read, and the next own-rate save replaces them (before, they were read against the wrong base). Only data the old two-step write left inconsistent is affected | medium |
| L-13 | If an upgrade step re-ran after the app deleted a row, a setting kept whole because of a conflict could refill kept aside, answers or dismissed matches (steps do not re-run in practice) | low |
| L-14 | Kept-aside amounts present but invalid read as 0, as the app always read them; not flagged | low |
| L-15 | The day-rate lookup still falls back to the latest rates without saying so when a day lacks a currency (`exchange_rates.dart`); completing days makes it rarer | low |

### Parser and account limitations (samples needed, not defects)

Nothing was invented for these; each needs a genuine, anonymised message.

| Case | Needed | State |
|---|---|---|
| Partial Fuliza repayment with debt still owed | One message showing a part payment and the amount still owed | Owner checking |
| Ziidi balance enquiry | The reply to a balance enquiry | Owner to share |
| M-Shwari balance enquiry | The reply to a balance enquiry | Owner to share |
| Fuliza balance enquiry | — | Dropped: the owner has not seen one |
| KCB M-Pesa | A KCB M-Pesa deposit, withdrawal and loan message | Missing |
| Own Till or Paybill received | — | Not available yet (owner) |
| Identity ambiguity (one account seen under two names) | Two messages naming the same account differently | Not merged automatically, by rule |

## 7. Skipped tests (377)

| Group | Count | Why | Risk |
|---|---|---|---|
| Screenshot harness (`skip: !generateScreenshots`) | about 374 | Drawn only with `ACCESSIBILITY=true`; CI's Accessibility job runs them | none: covered there |
| PDFium (`kcb_statement_import_test`, `pdfium_text_extractor_test`) | 2 placeholders | Skip when no PDFium was fetched for the host | was medium; now fails in CI (`REQUIRE_PDFIUM`), and CI does run them (checked on the dev run of 26 Dec) |
| Firefly live | 1 | Needs a live server | low |

None covers migrations, SQLCipher, backup, moves or the money audit. Some
tests return early instead of skipping (e.g.
`manifest_permissions_test.dart`); they are not counted as skipped.

## 8. Real-device checklist (not run: no device here)

Device verification has not been done. For the owner, on an Android phone
with 0.10.0 (or 0.9.0) installed and real data:

1. **Back up first.** Settings → Backup. Copy the file off the phone.
2. **Upgrade in place** to the build from this branch (test APK). Open it.
   Expect: it opens with the lock, no error, Home figures as before the
   upgrade except money out where the lender added interest (D-40).
   This opens SQLCipher 4.22 on a file written by 4.20 and runs 117.
3. **Every space opens.** Switch to each space; each shows its records.
4. **Restart.** Kill the app, reopen. Same figures.
5. **Backup and restore.** Make a backup; restore it; figures unchanged.
   Restore the pre-upgrade backup from step 1: it opens and upgrades again.
6. **Move and stop.** In airplane mode, change an account's space with
   several payments; kill the app during the move (right after tapping
   Move). Reopen: the note or Account ownership shows what moved and what
   waits; after a minute every payment is in one space, counted once, and
   the owner is confirmed.
7. **Moves to check.** Start a move, kill the app; in the target space
   delete the copied payment; reopen: Account ownership lists it under Moves
   to check ("The copy in … is gone."), the original still counts. Tap
   Keep in …: the list empties, nothing else changes.
8. **Interest.** On a loan, add interest the lender charged: debt goes up,
   money out unchanged, Insights costs show it. Split a later repayment with
   that interest: money out rises by that interest, costs do not rise again.
9. **Your year.** Share a code, scan it on another phone; the comparison
   names the dates. Scan an old code: personality only.
10. **Accessibility.** TalkBack on Account ownership and Moves to check:
    each card and button is read.

Also needed before release and not doable here: a Play internal build, a
FOSS build from this branch, the iOS build and model tests (workflows), and
screenshot publishing on merge.

## 9. Release readiness

Checks on a 4-CPU Linux container:

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `dart run tool/layers.dart` | No new breaks; 13 old ones in the baseline |
| Full suite (`flutter test -j 6`) at `733fed2` | 6,926 passed, 379 skipped, 1 failed (`split_books_and_spaces_test`: the split hold, reverted in `ee4b0e3`; that file and the move tests then pass) |
| `tool/check --fast` | All checks passed (434 s) |
| `tool/accessibility.sh` | 3,261 screenshots passed (26 min); text contrast 1,420 of 1,420 screens |

| Gate | State |
|---|---|
| Moves never remove an original on a doubt; stopped moves shown and settleable | Yes, tested at each stage (section 2) |
| Interest counted once, incurred and paid apart | Yes (section 3) |
| Your year figures named for what they hold; comparisons on dates | Yes (section 5) |
| Migrations keep evidence, idempotent, no schema change beyond v117 | Yes (sections 2.5 and 4) |
| Approved mockup matched (Moves to check) | Yes; the owner-change notes say "Account ownership", the screen's real name, where the mockup said "Space accounts" |
| Real device: SQLCipher 4.22 upgrade to 117, backup and restore, restart, interrupted move | **Not done** (section 8) |
| Play, FOSS and iOS builds from this branch; screenshot publishing | **Not done here**: run by the workflows after merge |
| Genuine samples | Missing (section 6) |

Assessment: the branch is ready for review into `dev`. It is not ready for
a release to `main` until the device checklist in section 8 has been run by
the owner and the builds have passed.
