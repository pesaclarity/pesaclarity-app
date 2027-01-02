# 27. Final hardening: audit matrix and plan

Audited against `dev` at `6ece7cf` (schema 113), which is the commit the brief
names. Nothing merged to `dev` since then, so every status below holds for the
branch base. Status: **Open** (still true), **Part** (partly fixed), **Fixed**
(already fixed, with evidence), **N/A**.

Passing tests do not make any of this "achieved". Each fix lists the test that
would fail without it.

## 1. Audit matrix

### 1.1 Moves between spaces (workstream 1)

| ID | Finding | Status | Evidence | Fix |
|---|---|---|---|---|
| HX-1 | A move writes two databases in two separate transactions, with no record of the move | Open | `space_move_repository.dart`: `_switchAway` insert 432-482, then remove 484-522; `_switchBack` deletes outside a transaction 671-676; `_moveHome` 706-783 and `_moveOutright` 797-846 follow the same pattern. No journal table | Move journal (S-1), replayed at startup |
| HX-2 | Not every path is idempotent | Part | `_switchAway` skips if the target has the `linkId` (440-443). `_switchBack` and `_moveHome` dedupe only on `accountId+dedupeKey`, so a row without a key duplicates. `_moveOutright` has no check | Every target insert gets a deterministic link key from the operation id |
| HX-3 | Ownership is saved before the transactions move, and nobody checks they did | Open | `space_accounts.dart` `apply`: `owners.set` 348, `_rules` 358, `_place` 363; `undo` 375-389. `_place` does not survive a space that fails to open | Owner saved as pending, confirmed only after a check that nothing is left behind (S-2) |
| HX-4 | Ownership changes work only for accounts whose home is Personal | Fixed | `space_accounts.dart:66` (`movable => homeSpaceId == personal`), preview 275-281, `_place` 411; `applyOwners` reads only Personal accounts (`routing_providers.dart:367`) | Source is the account's home space, not Personal |
| HX-5 | Moving to a third space silently does nothing | Open | `space_move_repository.dart` 320-341 looks the row up in the home space by `linkId`, but `_switchBack`'s insert never sets `linkId`. Business A to business B leaves the row in Personal. No test | Carry the link key; test A to B |
| HX-6 | Uncategorised money in, moved to a business, becomes Sales | Open | `space_move_repository.dart` 446-451 (`salesSeed`), bypassing D15 (unfiled money in waits for review, `ledger_role.dart:204`) | Leave it waiting unless the person chose a category |
| HX-7 | Linked records are lost or left dangling on a move | Open | Cascades delete tags, split parts, bill and tax allocations; goal/debt/loan links nulled (753-756, 827-831); `invoice_payments.transaction_id` has no FK and dangles (`tables.dart:2184`); `move()` never calls `_holdOf` (`transaction_edits.dart:853`), so a transaction paying an invoice moves | Refuse a move that `_holdOf` refuses; carry tags and parts; list the rest in the move preview |
| HX-8 | Edit history and the balance from the message are lost on a move | Fixed | `transaction_versions` not copied (`tables.dart` 4019-4021); trigger `balance_observations_transaction_gone` deletes the message balance (`integrity_triggers.dart` 644-650); `messageHash` stays in the source `balance_records` | Copy versions and observations with the row |
| HX-9 | Columns dropped on a move | Fixed | `_switchAway`/`_switchBack` omit `hiddenFromTotals`, `interestPartMinor`, `taxKes*`, `otherBalanceMinor`, `transferAccountId`, `linkedReceiptNo`, `shareUid`, `addedBy`/`recordedBy`. A hidden transaction starts counting in the business | One row copier used by every path, with a test that compares every column |
| HX-10 | The person's own category is dropped when the other space has no category with the same key | Open | `space_move_repository.dart` 406-420; custom categories have a null key (`tables.dart:122`); RouteMemory restores `route_source` only | Ask for the category in the target, never fall back to Sales |
| HX-11 | Owner contributions and withdrawals are written in an order that a crash can split | Open | `between_own_spaces.dart` `infer` 413-459 moves the business side before Personal's category and the saved entry; `keepTogether` 476-478; `forTheBusiness`/`forMe` write two databases (896-904, 919-949) | Same journal as HX-1 |
| HX-12 | Two runs of the routing rules can overlap | Open | `applyRules` from `sms_capture_providers.dart:320` and `every_space_catch_up.dart:155`, no lock | One lock around routing and moves |
| HX-13 | Transfers between own spaces never count as income or spending | Fixed | Put money in / Paid yourself are transfer types, posted as own transfers (`space_categories.dart` 102-115, `ledger_role.dart` 156-159). Except HX-6 | — |

### 1.2 Account identity (workstream 2)

| ID | Finding | Status | Evidence | Fix |
|---|---|---|---|---|
| HX-20 | Savings products (Ziidi, M-Shwari) are identified by product name only, so two lines share one account | Fixed (D-31) | `account_ownership.dart` 75-77 `AccountIdentity(product, product)`; `savings_links.dart` 317-321 takes the first account with that product; `accounts.familyOf` exists but is unused for identity | Identity = product + line (`familyOf`), never merged automatically (S-3) |
| HX-21 | Till and paybill identity | Fixed | By number (`account_ownership.dart` 203-224) | — |
| HX-22 | Pochi per line | Fixed | D-27 (`account_ownership.dart` 77-80) | — |
| HX-23 | Ownership states | Part | `OwnerState {exclusive, shared, unassigned}`. The brief's Personal / Business / Consulting are exclusive owners with a space kind, so no new state is needed | Show the space kind in labels |
| HX-24 | The person's choice beats inferred routing | Fixed | `route_source = user` excluded (`space_queries.dart` 83-84). Except HX-10 | — |

### 1.3 Calculations (workstream 3)

| ID | Finding | Status | Evidence | Fix |
|---|---|---|---|---|
| HX-30 | Safe to spend and Home On hand look complete when a foreign-currency account has no rate | Open | `on_hand.dart:156` `known` ignores `leftOutAccountIds`; Safe to spend (`safe_to_spend_provider.dart:106`), Until next money (`income_providers.dart:498`) go on; Home tile has no note (`your_month_section.dart` 101-113) | A `partial` state; Home and Safe to spend say "without …" |
| HX-31 | Financial health adds savings across currencies and counts unanchored accounts as zero | Open | `health_index_provider.dart` 73-77 → `journal_balances.dart` 440-444; non-base entries dropped (`health_inputs.dart:78`) | Convert; leave unanchored out and say so |
| HX-32 | Space summaries mix currencies and show a failed read as "no transactions" | Open | `spaces_providers.dart` 254-260; `home_screen.dart` 738-743 | Convert or flag; own error message |
| HX-33 | Net worth, Money tab | Fixed | `ledger_queries.dart` 416-419; `balances_screen.dart` 133-136 | — |
| HX-34 | Borrowing, principal, transfers, savings, owner equity, receivables | Fixed | `books.dart` 521-596; `books_journal.dart` 156-191 | — |
| HX-35 | Loan interest counts in Spending, and missing interest is read as all principal | Part | `books.dart` 568-570; `ledger_role.dart:244`; `ledger_entry.dart` 299-301 | Interest beside fees as a financial cost; unknown split asked for |
| HX-36 | An unpaired refund and a fee refund do not reverse the original | Part | `books.dart` 606-609; `ledger_role.dart` 175-176 | Reverse against the original's account; fee refunds to Fees |
| HX-37 | Money out filed under an income category counts as spending | Open (minor) | `ledger_role.dart` 222-226 | Reduce income instead |
| HX-38 | Business Home puts accrual totals beside cash rows | Open | Totals from books (`spaces_providers.dart` 262-268), rows from raw entries (`space_summary.dart` 88-99, 177-185); "Payments from customers" shown as income; no basis label | Rows from the P&L; label the basis |
| HX-39 | Business Home "Owed to you" reads the lending register, not the books | Open | `home_screen.dart` 619-624 vs `ledger_queries.dart:619` | Read the books |
| HX-40 | Goals kept aside and carried arrears are written twice (table and settings JSON) | Done | `tables.dart` 3845-3850 | Stop the JSON write after a checked migration |
| HX-41 | Staged deletion and restore | Fixed (one caveat) | `transaction_edits.dart` 1046-1196, 1365-1475. Deleting one side of a transfer unpairs the other, which then counts as spending (1145-1147) | Default to both sides |
| HX-42 | Rate kind and compounding are never saved; the estimate can compound real interest | Part | `account_rates_repository.dart` 39-46, 61; `rate_history.dart:110` | Kind and interval on Add rate; stop compounding once interest lands |

### 1.4 Messages, Fuliza, interest (workstream 4)

| ID | Finding | Status | Evidence | Fix |
|---|---|---|---|---|
| HX-50 | The 29 Dec sequence: 2,900 in, 871.12 repaid, 2,028.88 left, no false gap | Fixed | `test/money_audit/fuliza_sequence_test.dart`: unexplained 0, owed 0 | Add a direct check on 2,028.88 |
| HX-51 | Fuliza credit limit never read as debt or cash | Fixed | No reader of `limitMinor`; the sequence test reads the limit message | Add an app-level check |
| HX-52 | Fuliza repaid from savings, and across spaces | Open (tests) | No tests | Add tests |
| HX-53 | Balance enquiries make no transaction | Fixed | `balance_observation_test.dart`; `balance_observations.kind/measure` | — |
| HX-54 | No bundled pack produces balance observations yet | Open | ujumbe 43feb8c: "No pack uses either yet" | Needs genuine enquiry samples |
| HX-55 | Message rules do not reach transactions already recorded, and have no breadth guard beyond "moves money" | Part | `review_inbox_repository.dart:344` | Preview against history; refuse a pattern with no fixed words |
| HX-63 | A Fuliza repayment whose borrowing is older than the records counted in no total (found by HX-52: 871.12). Earlier messages read in later stayed outside the wallet's walk, leaving the draw as debt still owed | Fixed | `test/money_audit/fuliza_before_records_test.dart` (500 in, 213 repaid, 287 left; then the earlier send and draw read in) | Owed from before the records is repaid when it is paid; an account its messages opened moves its opening back to its earliest message |
| HX-56 | Genuine samples missing | Open | Only the 29 Dec sequence is genuine (D-26) | See section 4 |

### 1.5 Your year (workstream 5)

| ID | Finding | Status | Evidence | Fix |
|---|---|---|---|---|
| HX-60 | "Net cash flow" is income less spending and fees; savings, principal, tax and borrowing are left out | Open (label) | `year_figures.dart` 223-225; `wrapped_cards.dart` 505-536. The card serves Business too | Personal: "Income and spending balance" |
| HX-61 | Business cash out leaves out supplier payments, tax and stock; no owner money in or out | Open | `year_review.dart` ~219, ~236-255 | Add them |
| HX-62 | The current year need not be complete; the friend comparison allows covered days 7 apart | Part | `year_review.dart` 403-409; `year_compare.dart` 69-71 | Say when either side is incomplete; match days exactly |
| HX-63 | No-spend days and savings rate over 100% | Fixed | `year_figures.dart` 174-177; `wrapped_cards.dart` 525-550 | — |
| HX-64 | Shared query layer | Fixed | Your year reads LedgerQueries (#664, `3140d32`) | — |

### 1.6 Naming (workstream 6)

Every "current" label in the brief is still in the app except "Said KES",
which is built as `Said <amount> · <when>` (`balance_text.dart:27`). There are
no l10n files; strings are inline or in small per-feature text classes, and the
settings search keywords are a separate list (`profile_screen.dart:140+`).
About 200 quoted strings in about 120 test files assert these labels. Full
matrix in section 3.

## 2. Schema (approved 31 Dec 2026)

| # | Change | Where | Why |
|---|---|---|---|
| S-1 | New table `space_moves`: operation id (UUID), transaction key, from space, to space, kind, state (`planned`, `copied`, `removed`, `verified`, `failed`), attempts, error, timestamps | Personal database (it already holds `account_owners`) | Durable record written before either database changes; replayed at startup until `verified` |
| S-2 | `account_owners.state`: `pending` or `confirmed` (existing rows become `confirmed`) | Personal | Ownership complete only after the check |
| S-3 | No new column for identity: `accounts.family_of` already exists | Every space | Use it for savings identity; a one-off check lists any product held on two lines for the person to separate, nothing merged |

All three are additive and backward compatible. Migration v114 with tests from
113, on every space kind.

### 2a. As built (v114)

This differs from S-1 and S-2 above in three ways. Each keeps the same
guarantee.

- `space_moves` is kept in the database of the space the transaction moved
  **to**. It is written in the same SQLite transaction as the copy, so a row
  exists exactly when the copy does.
  - A record in Personal would sit in a different file from the copy, so the
    two writes could not be one transaction.
- The states are `copied`, `verified` and `failed`.
  - There is no `planned` state: nothing exists before the copy.
  - There is no `removed` state: removal is checked as part of `verified`.
- The owner column is `account_owners.placement` (`pending` or `placed`), not
  `state`. `state` already holds exclusive, shared or unassigned.

How a move runs:
1. Copy the row and write its record, in one transaction in the target space.
2. Finish the source side: remove the row (with its balance record), unpair
   it, or link it.
3. Check both sides, then mark the record `verified`.

How recovery works:
- On every catch-up, each space's `copied` records are finished from the
  space they came from (`SpaceMoveRecovery`).
- An original whose amount or time changed since the copy is never deleted.
- After five tries a record is `failed`, and both rows stay for the person.
- Then owners still `pending` are placed again
  (`SpaceAccounts.finishPending`). Nothing moves twice: every path finds its
  earlier copy, by link key or by its record.

Moves out of one database run one at a time (`MoveLock`).

## 3. Naming matrix

See `27a-naming-matrix.md`. Approved 31 Dec 2026, including "Account
ownership" (replacing the earlier "Space accounts") and "Unrecognised
messages". Firefly's "Not yet sorted" category name stays, as it is sync output.

## 3a. Decisions (31 Dec 2026)

| # | Decision |
|---|---|
| D-29 | Schema v114: `space_moves` and `account_owners.state`, as section 2 |
| D-30 | Safe to spend is withheld when an account in it has no rate, with Add rate or Leave out this account. On hand shows its figure with "Without …" |
| D-31 | Savings identity is product plus line; two lines are never merged without the person's answer |
| D-32 | The naming matrix (27a) and the before/after screens are approved |
| D-33 | A Fuliza repayment counts even when its borrowing is older than the records. It settles a liability: debt repaid, a cash outflow, never income, spending or a cost. No borrowing is made up. Interest and fees count as costs only where a message shows them; with no breakdown it stays one amount owed from before the records. Missing history affects how complete the records are, never the M-Pesa balance. Earlier messages read in later update the figures without counting the repayment twice |
| D-34 | Savings on two lines: after "Keep two", earlier history stays in the shared account and only new moves go to each line's own account. A Ziidi line with no balance in its messages shows "No balance in its messages" |
| D-37 | Schema v115 approved for HX-40: goals kept aside and carried arrears in their tables alone (owner, 1 Jan 2027) |
| D-38 | Naming questions in §7 approved: "Create …" buttons, "Record business expense", the Unrecognised messages detail and "Invoice appearance" (owner, 2 Jan 2027) |
| D-39 | Schema v116 approved: rates, own rates, own-move answers and dismissed matches in their tables alone (owner, 2 Jan 2027) |
| D-36 | Loan interest, however recorded, is a financial cost: not ordinary spending; in financial costs, total expenses and cash outflow; not principal reduction; leakage only if deemed avoidable. Counted exactly once (owner, 1 Jan 2027) |
| D-35 | An account a business keeps, set to Shared or No space yet, keeps its payments in that business. Only a business of its own, or Personal as its own, moves them. One rule (`paymentsGoTo`) for the preview, the change, finishing after a stop, later payments and Undo |

## 4. Genuine samples needed

Partial Fuliza repayment with debt still owed (owner checking); Ziidi and
M-Shwari balance enquiries (owner to share); KCB M-Pesa. Real wording and
amounts, with every name, number, reference and link replaced.

Dropped (owner, 2 Jan 2027): a Fuliza balance enquiry (the owner has not seen
one; none is assumed to exist) and money received through your own Till or
Paybill (not available yet).

## 5. Order of work

1. Moves (HX-1 to HX-12) behind S-1 and S-2.
2. Identity (HX-20).
3. Calculations (HX-30 to HX-42).
4. Messages and Fuliza tests (HX-50 to HX-55).
5. Your year (HX-60 to HX-62).
6. Naming, last, in one pass with the test updates.

## 6. Progress (31 Dec 2026)

Branch `feat/financial-integrity-hardening`.

| Item | State | Commit / note |
|---|---|---|
| v114 schema | Done | `f1164cdf`. Tests from 113: rows kept, runs again safely, values outside their lists refused |
| HX-1, HX-2, HX-12 | Done | `003a46e0`. Journal, recovery, lock |
| HX-5 | Done | `003a46e0`. On to a third space moves the row it became at home |
| HX-6, HX-10 | Done | `003a46e0`. Never Sales by default. Tests that asserted Sales were changed to the new rule |
| HX-7 | Done | `003a46e0`. A payment an invoice, receipt, credit or reimbursable expense holds does not move |
| HX-8 | Done | Tags and edit history move with it. The balances its message printed and a typed one stay on the balance record left behind, which the walk reads, and come back as observations when it comes back. An open balance item ending at a typed balance keeps the figure as what the person said. A loan's balance from the message goes with the unlinked repayment, as the loan no longer counts it. Tests in `space_move_repository_test.dart` |
| HX-9 | Done | `space_move_repository_test.dart` group "every column (HX-9)" fills every column, switches the row away and back, and compares each against an explicit list of columns set apart with the reason. A new column fails the test until it is carried or listed. The copiers for whole-row moves (`toCompanion`) already carry every column |
| Move preview | Done | Approved mockup: "Move to {space}", Transactions from the account's space, then what moves (with tags, splits and edit history), what stays and why (held by an invoice, receipt, credit, reimbursable expense or savings account, by the move's own checks), categories not in the target, and money in arriving with no category. Held payments are no longer counted as moving. Test in `space_accounts_test.dart` compares the preview with the move it previews |
| HX-3 | Done | `06f60d36`. Owner pending until its moves are verified; finished on the next catch-up |
| HX-11 | Done | Put money in and Pay yourself: Personal's side and the saved move are written in one transaction before the business's side moves, which the journal makes recoverable; a run that stopped is found again and finished once. A transfer one business owns is saved before either side moves, and a run that stopped between the sides moves the other and pairs them there. "For the business" and "for me" were journaled earlier (kinds `for_business`, `for_me`). Tests in `between_own_spaces_test.dart` group "a stop part way (HX-11)" |
| HX-4 | Done | The source of an owner change is the account's home space: preview, apply, Undo and finishing after a stop all read and move from there, journaled. A payment following its account's owner to Personal is copied, not filed as This was for me. Owners recorded before this keep their payments where they are until changed again (`ownership.followingOwner`); later payments follow at catch-up. Tests in `space_accounts_test.dart` group HX-4 |
| HX-30, 31, 32, 36, 37, 38, 39, 41 | Done | Merged from `feat/hx-calculations`. After review, goal dips and the make-it-last card also wait for a complete On hand |
| HX-42 | Done | The interest kind and interval are saved, and `savingsEstimate` passes the days real interest landed, so the estimate never compounds on its own interest once real interest is in the balance. It also counts only money in and out when working back what was held: interest and corrections come from a reading and are already in the balance (interest was counted as money out, harmlessly). Interest is only recorded from a reading, where the estimate starts, so today's figures do not change: this is a guard. `savings_estimate_test.dart`, `rate_history_test.dart` |
| HX-32 follow-up | Done | The space summary counts the month's records in another currency (own transfers aside), which In, out and profit leave out as the books do, and Home says "Without N records in another currency". `space_summary_test.dart` |
| Review, low | Done | Financial health names what it leaves out as "records in another currency": it converts none, rate or not. The Personal Your year card reads "Money in less spending and fees", as its money in includes payments not yet classified |
| HX-35 | Done | D-36. Loan interest is a financial cost however it was recorded: filed under Loan interest (role `loanInterest`), a repayment's interest part, or added by a lender or paid by hand (journal adjustments). Counted once in `LedgerTotals.feesMinor` (`loanInterestMinor` names it); out of spending, categories and priorities; still in money out, the books' expenses (postings unchanged, nothing reposted) and a category's own plan; never off what is owed; leakage only under a leakage category. Home's "fees" and Insights' "in fees" show fees alone; Insights financial costs and Your year list Loan interest, which Your year no longer adds twice. A payment with no interest given reads "Interest not given": nothing is made up. Tests that asserted the old rule assert the new one, each noting the old value: `accounting_invariants_characterisation_test`, `loan_interest_adjustment_test`, `cross_feature_agreement_test`, `ledger_queries_test` (three tests), `system_category_visibility_test`, `loan_interest_adjustment_out_test`. Interest added by a lender or paid by hand is flagged on its stand-in record too, so reading without the journal agrees. `loan_interest_cost_test.dart`. Not done: a count of payments with no interest given, as only the last payment carries it |
| HX-40 | Done | D-37. Schema v115, no table or column change. Each setting (`goals.keptAside`, `plan.carried_arrears`) gives its table what the table lacks, never replacing a row, and is removed only if both then read the same; one that differs stays, unread, and the table is what the app goes by. The app no longer writes either setting. `retire_settings_schema_test.dart`. Two tests that asserted the dual write assert the table alone (`phase_d_settings_test`, `goals_aside_test`). The other version-102 settings followed in v116 (D-39) |
| v116 | Done | D-39. Schema v116, no table or column change. Each day's rates (`rate_snapshots`), the latest rates (`currency.rates`), own rates (in `currency.settings`), own-move answers (`ledger.ownMoveAnswers`) and dismissed matches (`plan.notSamePayment`, `debts.notSameRepayment`) give their tables what the tables lack, never replacing a row, and leave only if both then read the same; one that differs stays, unread. A day's snapshot leaves on its own; own rates leave `currency.settings`, whose base and currencies stay. The app writes the tables alone. `retire_rate_settings_schema_test.dart`. Rule-change updates, old values in each comment: `phase_d_settings_test` (the two settings after the v102 step are now removed; the dual-write test asserts the tables alone) `same_repayment_card_test` (the pair is in dismissed matches, the setting null) and `second_currency_test` (saved currency settings no longer hold `ownRates`) |
| HX-50, 51, 52, 55, 60, 61, 62 | Done | Merged from `feat/hx-year-messages`. After review, suppliers paid from the owner's account count as cash out, and a rule's sender check looks only at its own institution |
| HX-62 limits | Known | A friend's QR code carries covered days, not dates, so two stretches of equal length are compared. On the first days of a month with no record yet, the current year is not compared |
| HX-63 | Done | Repayment of Fuliza owed from before the records counts as debt repaid (D-33); earlier messages read in later are walked. `fuliza_before_records_test.dart` |
| HX-20 | Done | D-31. Identity is product and line: the account with no reference keeps `ziidi`, line N's is `ziidi:N` in its reference, under its line's wallet (`family_of`); nothing kept is rewritten. Add makes one account per line; a later move on a line with none opens that line's. One account already holding two lines asks on My accounts (Keep two, Same account), answer in settings `savings.lineAnswers`. Keep two opens the other line's account from the answer on; earlier moves stay where they are. `savings_per_line_test.dart`, `savings_lines_question_test.dart` |
| Account ownership screen | Done | Approved mockup. Titled Account ownership (27a); group "Unassigned accounts"; other spaces headed with their kind ("Duka · Business"). An owner change not confirmed shows "Not confirmed" and "Moving X of Y transactions", Y counted when the move starts (settings `ownership.moving`) and kept across a stop, with the note on when ownership is confirmed; the note shows only while one is not confirmed. Tests in `space_accounts_test.dart`, `space_accounts_screen_test.dart`; shot `account-ownership-not-confirmed` |
| Naming (27a) | Done | Every row applied, display text only: no field, route, setting key, Firefly name or id changed. "Where it stays" uses kept (real sales, stock and statement columns, supplier payable, Money lent category, Ask Fuliza reply, Firefly "Not yet sorted"). The Not a transaction sheet is titled so. Also applied where the same figure shows under the old label: the Health owed card, the open Fuliza item sheet and the balance check heading. Invoice package no longer cut off on narrow phones (buttons stack). Open wording questions are listed under Unresolved |


## 7. Unresolved

Naming questions, approved by the owner on 2 Jan 2027 (D-38) and done:

- "New client", "New engagement", "New vendor", "New budget", "New goal" and "New bill" now say "Create …", like the screens they open.
- The consulting Plus menu says "Record business expense": it opens business expenses, not money out.
- The Needs you detail under "Unrecognised messages" reads "The sender is known, but the amount or balance could not be read".
- "Invoice look" is "Invoice appearance" (row and screen), like the "Appearance" headings.
- The cash book's empty note and the Fuliza line in My accounts settings are prose and stay.
- The privacy policy still says "Messages to check". It is versioned legal text: a new version asks every person to review it again, so the wording changes with the next policy change that needs a new version, not on its own.
