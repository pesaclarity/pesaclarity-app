# 26. Phase 3 plan: Fuliza reconciliation, savings and account ownership

Branches: `claude/sweet-albattani-bs9rdz` in `pesaclarity-app` (continues after #663 merges) and in `ujumbe-parsers` (from `main` at `785e8e7`, v0.6.1, mpesa pack 0.5.0). Checked against that code on 30 Dec 2026. The rules of docs 23 and 25 stand: extend what exists, approval before schema or significant UI changes, mockups in chat first, no merge or release without approval.

## 1. The owner's sequence, worked out independently

Six real messages of 29 Dec 2026. Figures in KES. The fixtures will keep the wording, spacing, line break and the shared reference, with references, names, numbers and links replaced (D-26).

| Step | Message | Wallet | Fuliza owed |
|---|---|---:|---:|
| Before | earlier draws, fees and charges, not in the set | 0.00 | 460.05 |
| 4:15 PM | S3 sent 400.00, cost 7.00, ref A | 0.00 | |
| | S4 Fuliza 407.00, access fee 4.07, total 871.12, ref A | 0.00 | 871.12 |
| 4:16 PM | S1 received 2,900.00 from Old Mutual, ref B, balance printed **before** the repayment | 2,900.00 | 871.12 |
| | S2 871.12 used to fully pay Fuliza, ref C, balance printed **after** | 2,028.88 | 0.00 |
| 9:39 PM | S5 sent 800.00, cost 13.00 | 1,578.05 printed | 0.00 |
| 9:40 PM | S6 80.00 to Ziidi (own investment), cost 0.00 | 1,498.05 | 0.00 |

- 400.00 + 7.00 = 407.00 drawn, so the wallet was 0.00 before S3.
- 871.12 − 407.00 − 4.07 = 460.05 owed before S4. It comes from earlier Fuliza draws, their access fees and the daily charges since, whose messages are not in this set. On the phone those earlier draw messages are read first: their amounts and fees explain their share, the daily charges are what a verified price list allows between the last known total and this one, and only a rest no message or price list explains is shown as unexplained. Only when no earlier Fuliza message exists at all is the 460.05 "owed from before your records". It is never split into principal and interest without that evidence (`fuliza_debt.dart:228-262`, which already works this way).
- S2: 2,900.00 − 871.12 = 2,028.88. Unexplained difference at 4:16 PM: 0.00.
- S5: 2,028.88 − 813.00 = 1,215.88, but 1,578.05 is printed. 362.17 came in that no message shows. This is an explicit gap, and nothing is invented to close it.
- S6: 1,578.05 − 80.00 = 1,498.05. Consistent.
- Income 2,900.00 (once its payer is named), not 407.00. Spending 400.00 + 800.00. Fees 7.00 + 4.07 + 13.00 = 24.07. Transfer to Ziidi 80.00, which is neither spending nor income.

## 2. Findings

| # | Finding | Evidence |
|---|---|---|
| R-1 | **S2 is not read.** Both repayment rules need a single space before "Confirmed." (S2 has a line break) and "Ksh" before the balance (S2 has none). Fixing either alone is not enough; both together read it as a full repayment, owed 0. The `fuliza` draw rule has the same single-space start | ujumbe `packs/mpesa/pack.yaml:105-122`, `:100`; `parser.dart:258` runs on the raw text |
| R-2 | Because S2 is unread, the app keeps **871.12 owed after it was paid**. Debts, Net worth and Health carry it, and "Still owed?" asks only after 90 days without a Fuliza message | throwaway ingest test; `fuliza_still_owed.dart` |
| R-3 | With S2 read, the sequence comes out right **only if S2 sorts after S1**. S2 prints no time, so it takes the arrival time. If it sorts first, the check shows +2,900.00 and −2,028.88 gaps, because pairing needs the money in to print the after balance | `balances.dart:226-240` (`i.balanceAfterMinor != balance`) |
| R-4 | "Debt repaid" shows 407.00. The 4.07 fee and the 460.05 carried forward are not counted as repaid | throwaway test; D-23 |
| R-5 | The Fuliza limit is captured nowhere, so it cannot be mistaken for money owed. There is no `limit` field to keep it apart if it is ever read | `pack.dart:11-26` |
| R-6 | **The parser has no balance enquiries.** Every rule must capture an amount and gives a transaction; a `notice` keeps no data. An enquiry can only be dropped or made a transaction | `pack.dart:~578`; engine 0.4.0 notices |
| R-7 | Fuliza messages print no time, so their dedupe key uses the arrival minute. The same message arriving twice in different minutes, or with different spacing, could be stored twice | ujumbe `parser.dart:203-217` |
| R-8 | No partial-repayment wording with an outstanding balance exists; the one partial fixture is made up | `fixtures.yaml:171-183` |
| R-9 | The `received` rule's 5–7 digit group is the **sender's** number (Old Mutual's 600502), and it is stored as the account. It must never be read as a till or paybill the user owns | `pack.yaml:63`; `routing_providers.dart:384-393` |
| R-10 | Interest rates: one row per account. A new rate overwrites the old, so a rate cannot apply from a date, and an old period would be estimated at today's rate | `tables.dart:2607-2631` |
| R-11 | Ziidi and M-Shwari are products (`SavingsProduct`); a send to ZIIDI is an own transfer. **KCB M-Pesa is not modelled.** Only M-Shwari's balance is read, by an app regex | `savings_product.dart:104-154`, `:270`; `mshwariBalanceIn` |
| R-12 | **Ownership is per institution or per M-Pesa line, with no Unassigned state.** Anything unclaimed falls back to Personal, so unknown ownership is hidden | `every_space_catch_up.dart:~30-45`; `mpesa_lines.dart:580` |
| R-13 | **One Pochi per space** (`reference = 'pochi'`). A Personal wallet with a Business Pochi is impossible, and two lines' Pochis collide | `accounts_repository.dart:214` |
| R-14 | Shared lines post to Personal first and move afterwards, looking back only 30 days. "Kept in Personal" answers are a capped JSON list, not stored on the transaction | `routing_providers.dart:22, 25, 290-305, 405-435` |
| R-15 | The only bulk reroute moves every transaction on a line. It has no preview, skips Pochi and family accounts, and ignores earlier answers | `mpesa_lines_providers.dart:291-334` |
| R-16 | Outflows from accounts a business owns outright are still asked "Business cost / This was for me" | `routing_providers.dart:560-640` |
| R-17 | A Personal wallet sending to the user's own Business Pochi is not taken as an owner contribution. The pieces exist (Put money in, Pay yourself, Held for), but nothing infers them from ownership | `put_money_in.dart:178`; `pay_yourself.dart` |
| R-18 | The parser repository runs no tests in CI; `tool/check` runs only on the developer's machine | ujumbe `.github/workflows/release.yml:29` |

Not changed, because it works:
- Draw and its payment share a reference and stay two rows (`message_identity.dart`).
- A draw's total is explained from the Fuliza messages before it: earlier draws and fees, then daily charges up to a verified price list, then unexplained. Only on the first Fuliza message ever seen does the excess post against Opening balances as owed from before the records. No principal or interest is invented (`fuliza_debt.dart:228-262`).
- Borrowing is never income, and a repayment is never spending (`ledger_role.dart:171-174`).
- A higher balance never clears Fuliza on its own (FZ-2).
- An unexplained rise becomes interest only on "Yes, it's interest" (E1/E2).

## 3. Decisions

Approved by the owner on 30 Dec 2026: D-21 to D-28 as recommended, and the six screens in §5.

| # | Question | Recommendation |
|---|---|---|
| D-21 | Parser engine 0.7.0: a `limit` group (never owed) and an `observations:` section giving a new `BalanceObservation` result, with no transaction | Yes. Rules go into it only from messages the owner supplies (Fuliza enquiry, Ziidi enquiry, M-Pesa balance). Pack schema stays 1; packs that use it set `min_engine: 0.7.0` |
| D-22 | App schema 113, all additive, in one transactional step | `account_owners` (Personal database): identity kind (line, wallet, pochi, till, paybill, product, bank account), identity value, state (exclusive, shared, unassigned), space id, source (user, existing, inferred), confirmed at. `transactions.route_source` (rule, user, account, line) so explicit choices survive a bulk reroute; this replaces the capped list going forward, and the list is kept. `account_rate_history` (account, yearly rate, effective from, simple or compound, compounding period, source), with one row backfilled from each `account_rates` row as of its `rate_set_at`. `balance_observations.measure` (balance, owed), default balance, for a Fuliza total read from an enquiry |
| D-23 | What "Debt repaid" shows for S2 | 871.12, split by what the records show: this draw 407.00, its access fee 4.07, earlier draws and fees, daily charges, and only then any rest owed from before the records or unexplained. With just the six messages the rest is 460.05 from before the records. Fees and charges stay costs on the days they arose, so they are not counted twice |
| D-24 | Where an Unassigned account's money goes until it is answered | Into Personal, marked "Owner not confirmed", with **one question per account, not per transaction**. Accounts that exist today become Exclusive to the space they are in (source `existing`), so nothing moves and nobody is asked again |
| D-25 | Interest terms | No institution's terms are verified, so an estimate stays labelled "Estimate", worked at the rate in force on each day. A confirmed balance or earning comes only from a message or statement. Simple or compound per product once the owner supplies a source |
| D-26 | Real messages in the public parser repository | Keep the wording, spacing, line breaks, amounts and dates. Replace references (keeping the S3/S4 match and the S1/S2 difference), names, phone, till and paybill numbers, and links. Its CONTRIBUTING asks for synthetic data only, so this needs the owner's word |
| D-27 | Pochi per line | New Pochi accounts get `pochi:<lineId>`. The existing `pochi` stays as the first line's, and nothing is rewritten |
| D-28 | What a business space shows | Only the money of accounts that business owns (for example its Pochi, till or paybill), and nothing from accounts owned by Personal or another business. The only exception is money between the user's own spaces: a send from the Personal wallet to the business's Pochi shows in the business as Put money in, and money the business pays the user shows as Pay yourself. A Pochi no longer needs its whole line set to "both" to belong to a business |

## 4. Order of work

1. **K. Parser, no engine change** (ujumbe). Tolerant whitespace (`\s+`) after the reference and between words, and an optional "Ksh" before balances, in `fuliza`, `fuliza_repayment_full`, `fuliza_repayment` and the send and receive rules. The six samples become fixtures (D-26). A CI workflow runs `tool/check` on pull requests. Pack 0.5.1, then the app pin. R-1, R-18.
2. **L. Fuliza in the app, no schema.**
   - The sequence of §1 as a mandatory test from message to totals, asserting the figures of §1, not what two screens agree on. Twice: with the six messages alone (460.05 from before the records), and with synthetic earlier draws before them that account for the 460.05 (nothing from before the records, the earlier draws repaid by S2).
   - An automatic repayment pairs with the money in it came from by arithmetic (balance before + money in − repayment = printed balance), whichever arrives first and whether the references match or not (R-3).
   - Messages with no time of their own are deduped by reference, kind and amount, not the arrival minute (R-7).
   - An unread message naming Fuliza raises the line's Fuliza item at once instead of after 90 days (R-2).
   - The 5–7 digit sender number is never a channel (R-9). D-23.
   - Tests for full and partial repayments, before and after balances, matching and different references, missing, delayed, out-of-order and duplicate messages, and reprocessing.
3. **M. Engine 0.7.0** (after D-21): `limit` and observations; rules only from supplied samples. In the app, an observation updates the provider's balance as a dated check, adding no transaction. R-5, R-6, R-8 when samples arrive.
4. **N. Schema 113** (after D-22): the additive step and its migration tests.
5. **O. Savings.** Effective-dated rates (R-10), estimated and confirmed kept apart (D-25), enquiries as observations. KCB M-Pesa once samples are supplied (R-11).
6. **P. Ownership screens, after mockups.** Every account and product with its owner (R-12, R-13 with D-27). Routing by account before posting, and shared lines with no 30-day limit (R-14). History moved with a preview (R-15). No questions for exclusive accounts (R-16). Owner contributions and drawings inferred when both sides are owned (R-17). Tests with two lines and two businesses, rerouting, an owner change, edit, delete and restore.
   P is built in five parts, each pushed when its checks pass:
   - **P1. Ownership store** (no change to where money goes). Each SMS account gets an identity: an M-Pesa line (`line`, its id), a wallet not split into lines (`wallet`, the institution), a Pochi (`pochi`, its line; the old `pochi` reference is line 1, D-27), a savings product (`product`), a till or paybill (`till`, `paybill`, the number), a bank account (`bank_account`, institution and reference). A one-time pass in Personal records every account of every space as exclusive to its space (source `existing`, D-24); a shared line as shared with its business; the tills, paybills and Pochi already named on spaces as theirs. A space that cannot be opened is retried on the next start.
   - **P2. Pochi per line** (D-27): a Pochi read on line N becomes `pochi:N`; the existing `pochi` stays line 1's. Line 1's, and one on M-Pesa not split into lines, is still `pochi`, so one identity never has two references. A Pochi message waiting to be added keeps the line account it came on; Add makes each line's Pochi and reads its messages onto it.
   - **P3. Routing by owner** (R-14, R-16, D-28). After each Personal read, money on an account owned exclusively by another space moves there, with no 30-day limit; a row the person placed (`route_source = user`) is never moved by a rule. Answers on shared lines are kept on the transaction (`route_source`); the capped list is still read for older answers. No business question for an account the business owns outright. A new account found in Personal is No space yet: its money counts in Personal, marked "Owner not confirmed", and it is asked about once (Not yet sorted).
   - **P4. Screens**: Space accounts (Personal only), Space sheet, Move preview with Undo, Not yet sorted, as approved.
   - **P5. Money between own spaces** (R-17): a send from an account Personal owns to one a business owns is Put money in; the reverse is Pay yourself. Tests with two lines and two businesses, rerouting, an owner change, edit, delete and restore.
7. **Q. Gates.** Both repositories' full checks, this doc's progress table with evidence, and PRs to dev only on request.

Needs samples before it can be built (no formats are invented): partial repayment with an outstanding balance, Fuliza enquiry, Ziidi balance enquiry, KCB M-Pesa, and a receipt through the user's own till or paybill.

## 5. Screens (mockups, Phase 3 canvas)

| Screen | What it shows |
|---|---|
| Space accounts | Every account and product grouped by space: No space first, then Personal, each business, Shared. Each row names its line or bank and opens Space. Name chosen by the owner, 30 Dec 2026 |
| Space (sheet) | One account's space: Personal, a business, Shared (by your rules) or No space yet (counts in Personal); Preview opens Move preview |
| Move preview | Before history moves: transactions, money in and out, earlier choices kept, money between spaces (Put money in), the balance against the last message; Move or Cancel; Undo moves them back |
| New account (Not yet sorted) | One question per account with no space, never one per payment |
| Fuliza | Owed now; a repayment split into this draw, earlier draws, access fees, daily charges and any rest; earlier draws listed; an unexplained difference as the existing gap card |
| M-Shwari (any savings product) | Confirmed balance and earnings, estimated earnings at each day's rate, rate history by date |

## 6. Progress

| Batch | Item | State | Tests |
|---|---|---|---|
| K | Parser: whitespace and line breaks before "Confirmed", optional "Ksh" before the repayment balance; six fixtures from the owner's messages (D-26); pack 0.5.1; `Check` workflow runs `tool/check` on pull requests | Done in ujumbe `claude/sweet-albattani-bs9rdz` (`4cb6752`, `a890dd5`); app pinned to `4cb6752` until it is released | ujumbe fixtures; `tool/check` passes |
| L | R-4: Debt repaid counts what was owed from before the records; each repayment split by D-23 (`FulizaRepaymentSplit`) | Done | `fuliza_sequence_test.dart` |
| L | R-3: a repayment read before the money in it came from is counted just after it, when the money in prints the balance before it and nothing between prints a balance | Done | `fuliza_sequence_test.dart` (repayment first); random-month journal property test unchanged |
| L | R-1: S2 read | Done by K | `fuliza_sequence_test.dart` (no review items) |
| L | R-7: a repayment or draw arriving again later, or spaced differently, is stored once | Already held: the app dedupes by receipt; now tested | `fuliza_sequence_test.dart` (repeated draw, repeated repayment) |
| L | R-2: an unread message naming Fuliza since the line's last Fuliza message asks Still owed? at once, and reopens a kept answer | Done | `fuliza_still_owed_per_line_test.dart` (unread Fuliza message group) |
| L | R-9: the sender's paybill or till on money received is never the owner's channel | Already held (`receivedThrough`); now tested | `line_routing_test.dart` |
| L | Partial repayments, consecutive draws, either reference, before and after balances, a lost repayment | Done (synthetic entries; no partial-repayment wording is assumed) | `fuliza_repayment_split_test.dart`, `fuliza_sequence_test.dart` |
| L | Screen Fuliza: owed, repayments split by D-23, draws with fee and total, the line's latest difference as the balance check's card; opened from a line's Fuliza on Debts | Done. Whole amounts show without cents, as across the app | `fuliza_screen_test.dart` |

| M | R-5: engine 0.7.0 reads a `limit` group, kept apart from what is owed; no rule captures one until a real message prints it | Done in the engine (ujumbe `43feb8c`) | `observations_test.dart` (ujumbe) |
| M | R-6: engine 0.7.0 `observations:` give a `BalanceObservation` with no transaction; a figure that does not read goes to review | Done in the engine; no pack rules until the owner supplies the Fuliza, Ziidi and M-Pesa balance enquiry messages | `observations_test.dart` (ujumbe) |
| M | App: an observation's balance is kept on its line or account as an enquiry balance the balance check uses, once per message; one it cannot place, or that reads only owed and limit, waits to be checked | Done. Storing what is owed waits for schema 113 (`balance_observations.measure`) | `balance_observation_test.dart` |
| M | R-8: partial repayment wording | Waits for a real sample | |

| N | D-22: schema 113 in one transactional, idempotent step: `account_owners`, `account_rate_history`, `transactions.route_source`, `balance_observations.measure`; every row kept | Done. `account_owners` stays empty: Personal fills it with every space's accounts in view (D-24, batch P). The two columns are added at the start of the upgrade, as earlier steps read those tables with every column; the version 111 rebuild of `balance_observations` treats `measure` as new | `phase_3_schema_test.dart` (from 112, run twice, constraints); `upgrade_every_version_test.dart` |
| N | R-10, first part: one history row per kept rate, as of when it was set; each rate set afterwards is added from when it was set; removing a yield keeps its history | Done. Estimates still read today's rate until batch O | `phase_3_schema_test.dart`, `account_rates_repository_test.dart` |
| N | Kept balances read only `measure = balance` rows, so a total owed kept later is never read as a balance | Done | existing balance check and enquiry tests |

| O | R-10: estimates at the rate in force each day, from the account's history | Done. From the latest balance read (or the first payment), on what was held at the end of each day, actual/365 | `rate_history_test.dart`, `savings_estimate_test.dart` |
| O | D-25: estimated and confirmed kept apart; simple unless a source says compound | Done. Earnings shows Confirmed (interest recorded) and Estimated (since a day, at each day's rate), never summed; Interest reads "Simple, daily · not confirmed" until a source is supplied. Only Earnings reads the estimate | `savings_test.dart`, `interest_estimate_review_test.dart` |
| O | Screen M-Shwari (any savings product): Earnings and Rate history with Add rate | Done, as sections on the existing savings page; its balance card is unchanged | `savings_test.dart` |
| O | Enquiries as observations; KCB M-Pesa (R-11) | Wait for the Ziidi, M-Shwari and KCB M-Pesa messages from the owner | |

| P1 | R-12, D-24: one identity per account (line, wallet, Pochi, product, till, paybill, bank account); a one-time pass in Personal records every space's accounts as theirs (`existing`), shared lines as shared, named tills, paybills and Pochi as their space's | Done. Nothing moves and nobody is asked; a space that cannot be opened is tried at the next start; an owner already kept is never overwritten | `account_ownership_test.dart`, `record_existing_owners_test.dart` |
| P2 | R-13, D-27: one Pochi per line (`pochi:N`); line 1's stays `pochi` | Done. A waiting Pochi message keeps the line account it came on, and Add makes each line's Pochi | `pochi_per_line_test.dart` |
| P3 | R-14, R-16, D-24, D-28: money on an account another space owns outright follows it, however old; rules apply at any age; answers and rule decisions kept on `route_source`; no question on an account the business owns outright; an account found later in Personal is nobody's yet | Done. Transfers between Personal's own accounts and what the person placed never move; a payment moved back by the person is kept as their choice. "Owner not confirmed" and its one question are screens, in P4 | `routing_by_owner_test.dart` |
| P4 | R-15, D-22, D-23: Space accounts (Personal only), Space sheet, Move preview with Undo, the new-account question | Done. Space accounts lists every account by the space it counts in: No space first, then each space, then Shared. The sheet offers each space, Shared by your rules (lines and institutions only) and No space yet. Move preview counts what moves with money in and out, the choices the person made (`route_source = user`), which stay, and the last balance read; it says "Last balance read", not "Matches", until a balance check backs it. Move records the person's owner, brings back what an earlier owner received, and moves the rest with `route_source = account`; Undo puts the owner and the transactions back. An account read in a business keeps its transactions there and says so. The new-account question is a section on the existing Not yet sorted screen (Home's card counts new accounts); its first business and Personal apply at once with Undo, Other opens the sheet and preview. Not yet: Between spaces (P5); an "Owner not confirmed" mark on single transactions | `space_accounts_test.dart`, `space_accounts_screen_test.dart` |
| P5 | R-17, D-28: money between Personal and a business | Done. Worked out in Personal from own transfers a code, a number or the person proved; a guess kept from before (`legacy`) is left as it is. A send from an account Personal owns to one a business owns outright moves its money-in side to the business on Personal's account as Put money in, and the send stays in Personal as Put into my business; the reverse moves the send out to the business as Paid yourself, and the money in stays in Personal as Salary from my business, never new income. A send between two businesses, or within one space, is left as one transfer. Each such move is kept in Personal (`ownership.betweenSpaces` setting, no schema change), so an owner change puts it back as the transfer it was, with its proof, the category Personal's side had (unless the person changed it since) and its routing answer, then works it out again for the new owner. Deleted in the business and restored, it still goes back; deleted for good, nothing is made up in its place. Move preview shows Between spaces (Put money in, Pay yourself, with counts and amounts), and Move N counts them once. Not yet: a send between two accounts one business owns stays a transfer in Personal (P3 behaviour); for a change from one business to another, Move preview counts the earlier Put money in under Moving | `between_own_spaces_test.dart`, `space_accounts_screen_test.dart` |

| Q | Gates: both repositories' full checks | Done on 30 Dec 2026. App at `d1cd9cbf`: `flutter analyze` clean; full suite 6,702 passed, 0 failed (345 skipped); `tool/check --fast` passes; `tool/layers.dart` no new breaks (13 in the baseline); `tool/accessibility.sh` 3,091 passed, text contrast 1,352 of 1,352 screens. ujumbe at `43feb8c`: `tool/check full` passes. No PR opened: to dev only on request. Still open: rules that need the owner's messages (Fuliza, Ziidi and M-Pesa balance enquiries; partial repayment, R-8; M-Shwari and KCB M-Pesa, R-11; a receipt through the user's own till or paybill), and the ujumbe release and app re-pin | this table |
| P+ | Gaps left by P3–P5 | Done. (1) A proven send between two accounts one business owns moves there whole and is paired again there, as one transfer, not a sale; an owner change brings both sides back as one transfer, then works it out again (Pay yourself when only one side's account goes back to Personal). (2) Move preview counts an earlier Put money in, Pay yourself or whole transfer as what it becomes, never also under Moving. (3) A payment on an account with no space yet says "Owner not confirmed" on its transaction sheet, and Choose opens the Space sheet for the whole account (D-24). (4) A payment that follows its account's owner keeps its rule's or line's answer in Personal (`ownership.routesBefore` setting, no schema change) and gets it back when it returns, by Undo or a later owner change. (5) Space accounts, the Space sheet, Move preview, the mark and the new-account question are in the accessibility check. Bringing a paired payment back from a business now leaves its other half there on its own, as moving one out of Personal already did | `between_own_spaces_test.dart`, `space_accounts_screen_test.dart`, `test/screenshots/space_accounts_screens_test.dart` |
