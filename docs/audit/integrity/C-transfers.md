# Audit area C: internal transfers, money in transit, foreign currency, cross-space money

Repository (branch ledger-phase-1, HEAD 448cbfe). Code paths below are relative to `lib/src/`. Reproducing tests are in `test_audit/`. Each test asserts the correct behaviour, so a failing test proves the defect.

Run: `flutter test --no-pub test_audit/` gives **20 tests: 19 fail (defects reproduced), 1 passes** (the positive property harness for code-proven transfers).

The underlying problem: the app turns resemblance into accounting. Amount, time, rate or "same institution" decide that two movements are one own transfer. That guess is written to `transactions.transfer_pair_id`, and from then on `roleOf` (domain/ledger/ledger_role.dart:143) treats both sides as `ownTransfer` everywhere: journal, Insights, budgets, money in, Safe to spend. The question "Was this a move between your accounts?" is asked only after the totals have already changed. The journal then books whatever difference is left between the two amounts as Fees or Exchange cost, so the books close.

---

## Confirmed defects

### C1. Amount and time guesses become own transfers before the person confirms them. Severity: High
- **Where:** `domain/ledger/own_transfers.dart:443-497`. A pair with no code, no number and no naming is still added as a candidate (`candidates.add((sure ? 0 : 1, ...))` at :474) and returned. `data/repositories/transactions_repository.dart:787-883` (`pairOwnTransfers`) saves every pair through `saveTransferPairs`. It runs after every new transaction (doc :104-111, call at :281). The question is built only afterwards, from pairs already stored (`data/repositories/own_moves.dart:98-138`).
- **Tests:** `test/domain/ledger/c1_guess_pair_test.dart`: 3 of 3 fail. `test/domain/ledger/c9_property_transfers_test.dart` "C1 property": 500 of 500 random unrelated pairs became transfers.
- **Example:** M-Pesa `sent` KES 5,000 to JANE (her phone printed) at 10:00. KCB credit of KES 4,950 from "ACME TRADERS LTD" at 10:15.
  - Expected: KES 5,000 spending (or awaiting a payee), KES 4,950 money in, fees 0.
  - Actual: paired with `MoveCertainty.guess`. Both roles are `ownTransfer`. Journal: spending 0, income 0, **fees KES 50**, transit 0.
  - Equal amounts (KES 2,000 and KES 2,000) pair the same way.
- **Root cause:** decision 0030 rule 5 holds a guess as a move until the person answers. The guess is stored in the same field as a proven pair, so nothing downstream can tell a guess from a confirmed transfer.
- **Affected:** journal P&L, fees, Insights and categories, budgets (`spendingOf`), money in (`isMoneyArrived`), Home week by week, Safe to spend (spending pace), Ask, business sales income.
- **Fix:** keep guesses as *suggestions* (a separate `transfer_suggestions` table, or a `pair_status` column with values proven/person/suggested). Post a suggested pair as two ordinary transactions until the person says Yes. Only code, number or person ties (rule 2 to 4) may write `transfer_pair_id` automatically.
- **Migration:** existing pairs whose `moveCertainty` is `guess` and whose sender has no answer are exactly what `ownMoveQuestions` already lists. Convert them to suggestions, keep any Yes answers, then repost and report the before/after change in income and spending for each pair.

### C2. The difference between two paired amounts is booked as a fee. Severity: High
- **Where:** `domain/books/journal.dart:356-369` (`lost > 0 ? BookAccount.fees : BookAccount.notYetSorted`) and `:458-472` `_lostOnTheWay`. `domain/ledger/own_transfers.dart:139-148` `transferShortfall`. The tolerance that lets such pairs form is `:76-82` `transferFeeAllowanceMinor` (KES 100 or 2%) and `:114-128` `transferFit`.
- **Test:** `test_audit/c2_shortfall_fee_test.dart`: 2 of 2 fail.
  - **C2a:** person-named KCB to M-Pesa transfer. KES 10,000 left, KES 9,850 arrived, no fee printed. Expected: KES 150 unexplained (Not yet sorted or a question). Actual: **Fees KES 150**.
  - **C2b:** out KES 5,030 with a printed fee of KES 30, in KES 5,000. `transferFit` says `withFee`, meaning the printed fee "explains" the amount difference. But `feeMinor` is charged *on top of* the amount (`domain/ledger/ledger_entry.dart:98`), so the journal books fees of **KES 60** (30 printed + 30 shortfall). The pairing rule and the posting rule read the same fee two different ways.
- **Root cause:** the shortfall is classified by its sign alone. A positive shortfall becomes a fee because that closes transit.
- **Affected:** fees totals ("Where it went", business P&L, tax deductible costs), cost-of-money insights.
- **Fix:** post the shortfall to a "Transfer difference: unexplained" account (or Not yet sorted) with a question. Book it as a fee only when a message or statement line prints the charge, or the person confirms it. In `transferFit`, compare the amount difference with zero, and treat the printed fee as separate (on top).
- **Migration:** repost. Fees fall by the inferred amounts. List each affected pair with its old fee and new unexplained amount.

### C3. "Waiting for the bank" money counts even after M-Pesa reversed the payment, and never expires. Severity: High
- **Where:** `domain/ledger/bank_balances.dart:155-175` (`waitingForBank` never looks at `reversedPair`, reversals or age). It is added to the bank's held, wallet and base balance at `features/balances/application/balances_providers.dart:355-375`, and to On hand at `domain/ledger/on_hand.dart:55-61`.
- **Test:** `test_audit/c3_waiting_for_bank_test.dart`: C3a and C3b fail.
- **Example:** M-Pesa paybill KES 10,000 to the person's own KCB account (`transferAccountId` set automatically by `markTransferToOwnAccount`, data/repositories/message_links.dart:122-165). M-Pesa reverses it an hour later. KCB never prints a balance.
  - Expected: M-Pesa 20,000, KCB 1,000, On hand 21,000.
  - Actual: KCB shown as 11,000 and **On hand 31,000** (KES 10,000 counted twice). This lasts until the person sets a KCB balance by hand. A KCB-type bank never sends a balance that would clear it.
- **Root cause:** pending is derived from "named and unpaired", with no state, evidence or expiry.
- **Fix:** model a pending settlement explicitly (see Enhancements). It needs the outflow's evidence, an expected account and a status (pending, settled, reversed, expired, needs question). Exclude reversed outflows. After N days ask "Did KES 10,000 reach KCB?".
- **Migration:** none stored (computed). A display change only.

### C4. Money in transit counts as available funds, yet is missing from net worth. Severity: High
- **Where:** `domain/ledger/on_hand.dart:57-61` adds waiting money to the destination bank. `domain/goals/net_worth.dart:41-45` sums only `heldAt` of money accounts, so the journal's Money in transit asset (`BookAccount.moneyInTransit`, an asset) is never counted.
- **Tests:** `test_audit/c4_transit_net_worth_test.dart` fails. `c3_waiting_for_bank_test.dart` C3c fails.
- **Example:** M-Pesa 20,000 and KCB 1,000. On 19 Dec, KES 10,000 is sent from M-Pesa to own KCB; the bank side has not arrived yet.
  - Expected: net worth 21,000 (the money is still the person's); available/On hand 11,000 (the bank has not confirmed it); net worth change this month 0.
  - Actual: net worth **11,000** (shows a KES 10,000 "loss"); On hand **21,000** (unconfirmed money treated as spendable at KCB).
- **Root cause:** there is no separate concept of available funds versus net position. Pending money is pushed into a destination balance instead of being held as its own line.
- **Affected:** Goals net worth and its monthly change, On hand, Safe to spend, Balances totals, the "overdrawn" flag (balances_providers.dart:374 adds waiting).
- **Fix:** On hand and available = confirmed balances only, with "KES X on its way to KCB" shown beside. Net worth = money accounts + Money in transit (+ Currency exchange where applicable), with the transit line labelled.
- **Migration:** computed only. Net worth history changes; explain it as "money in transit now counted".

### C5. The "It went to <account>" fix offers filed income or spending as an exact explanation. Severity: Medium-High
- **Where:** `domain/ledger/balance_check.dart:381-400`. `transferish` is true for *any* `kind == bank` row on another account; there is no check on category, `hiddenFromTotals` or evidence. `domain/ledger/gap_leads.dart:79-85` sets `OwnMoveLead.exact => true`, and `:177-182` adds it. The one tap at `features/balances/presentation/balance_check_screen.dart:757-781` calls `addOwnMoveSide` (`features/balances/application/balance_actions.dart:154-177`), which adds a manual side and calls `match`.
- **Test:** `test_audit/c5_own_move_lead_test.dart`: 2 of 2 fail.
- **Example:** M-Pesa shows a KES 2,000 gap. A KCB credit of KES 2,000 that the person filed as **Salary (income)** is offered as "It went to M-Pesa", exact. One tap: the salary becomes an own transfer (income −2,000) and a KES 2,000 M-Pesa outflow is invented.
- **Root cause:** the lead uses equal size as proof.
- **Fix:** exclude rows with a non-transfer category, hidden rows and paired or declined rows. Mark the lead `exact: false` unless a code, number or `transferAccountId` ties it. Word it as a question.
- **Migration:** find own transfers whose inflow or outflow is manual, carries `counterpartyName` equal to an account name, and was made after 1e560d2. Offer to review them.

### C6. Matching by hand remembers "Yes" for a third-party sender, and Undo keeps it. Severity: Medium
- **Where:** `data/repositories/transactions_repository.dart:898-907` (`match` → `rememberOwnMoveAnswer(... yes: true)` for `moveSenderKey`, which takes the *inflow's* counterparty, domain/ledger/own_accounts.dart:113-128). The one-tap fix calls `match` (balance_actions.dart:175). Undo (`undoAdding`, :223-229) only deletes the added row. A remembered Yes turns later guesses into `MoveCertainty.person` (own_transfers.dart:313), so they are not asked about and not unpaired by `unpairRuledOutMoves` (own_moves.dart:169).
- **Test:** `test/data/c6_match_remembers_yes_test.dart` fails. After undo the answers are `{name:ACME TRADERS LTD: true}`. A month later an unrelated KES 3,000 send and a KES 3,000 ACME credit 10 minutes apart: `paired=1 questions=0`. The customer's payment silently became an own transfer.
- **Fix:** do not remember sender answers from `match`/`addOwnMoveSide`, or only when the key names an own account. Undo must restore the previous answers.
- **Migration:** audit the `ledger.ownMoveAnswers` keys that are not own account names or numbers, and ask about them again.

### C7. The rate the person got is stored as integer micros in the low direction, so conversions drift. Severity: Medium
- **Where:** `data/repositories/message_twins_store.dart:416,430` (`rate = cardMinor / accountMinor`, which is USD per KES ≈ 0.00769, stored as `(rate*1e6).round()` = 7692, four significant digits). The same storage is used at `data/repositories/transactions_repository.dart:767-775` (`setRateGot`) and `:1317-1332` (`rateGotFrom`). It is read back through `core/money/exchange_rates.dart:218-245,263-276` and `domain/ledger/cross_currency_transfers.dart:676-688` (`_gotRate`), which feeds `arrivedInOutCurrency` → journal Exchange cost (`domain/books/journal.dart:166-174`).
- **Test:** `test_audit/c7_rate_micros_drift_test.dart`: 2 of 2 fail.
  - **C7a:** a USD 1,000.00 card payment that took KES 130,000.00. Read back, it moves the account by **KES 130,005.20**, so a KES 5.20 phantom balance gap opens per USD 1,000 (it lands in Not yet sorted at the next reported balance).
  - **C7b:** USD 100,000.00 changed into exactly KES 13,000,000.00 at a kept rate. `arrivedInOutCurrency` = USD 99,996.00, so **Exchange cost USD 4.00 (~KES 520) invented**.
- **Fix:** store the rate as an exact ratio (two integers: the minor units on each side) or as a high-precision decimal, always in the "base per foreign" orientation. Better still, keep both observed amounts and derive the rate from them.
- **Migration:** where both amounts are known (twin messages, statement lines), recompute exactly. Otherwise keep the old value and flag it.

### C8. Cross-currency pairs form on their own from rate, time and "same bank", are never asked about, and post Exchange cost. Severity: High
- **Where:** `domain/ledger/cross_currency_transfers.dart:237-294`. A `sameInstitution` tie within `window` (30 min) and 5% of the day's rate (`:67`, `:263-271`) is enough to pair. `own_moves.dart:116` and `:168` skip cross-currency pairs in both the question list and the ruled-out repair, so the person is never asked. The journal exchange entry (`domain/books/journal.dart:150-189`) books `out − arrived` as Exchange cost.
- **Test:** `test/domain/ledger/c8_cross_currency_guess_test.dart`: 2 of 2 fail.
- **Example:** KCB KES account pays a supplier KES 13,000 at 10:00. The KCB USD account receives USD 97.00 from a client at 10:20; the day's rate is 130.
  - Actual: paired (`atRate, sameInstitution`). Spending 0 (should be 13,000), USD income 0 (should be 97), **Exchange cost KES 390**.
- **Fix:** same as C1. Treat a same-institution pair as a suggestion only; it needs a code, an account number or the person. Ask about cross-currency guesses.
- **Migration:** as for C1. Cross-currency pairs whose only tie is `sameInstitution` become suggestions; repost.

### C9. Unresolved balance gaps older than 90 days disappear, and the account reads "matches". Severity: Medium (confirmed by code path; may overlap another reviewer)
- **Where:** `features/balances/application/balances_providers.dart:274` (`checkFrom = now − 90 days`) and `:323-342`. Gaps are filtered to the window, and `status: gaps.isNotEmpty ? off : check.status == off ? BalanceStatus.matches : ...` turns an `off` account into **`matches`** when its only open gap is older than 90 days.
- **Example:** a KES 3,000 unresolved gap on 1 Sep 2026. On 20 Dec 2026 the Balances overview shows the account as matching, and the Home and "Needs you" warnings disappear. The journal still holds KES 3,000 in Not yet sorted.
- **Fix:** keep every unresolved gap. The window may decide what is highlighted, but must never flip the status. Show "N older differences still open".
- **Migration:** none (computed).

### C10. A reversed same-currency payment can pair with a later unrelated credit and leave transit unbalanced. Severity: Medium-High
- **Where:** `domain/ledger/own_transfers.dart:152-162` (`_canPair` ignores reversals) and `:443-477`. The named window is 3 days. `transactions_repository.dart:812-820` reads rows for pairing without `reversedPair`. `_unmatchReversed` (`:885-905`) handles only cross-currency pairs. In the ledger read, `roleOf` checks `reversedPair` before `transferPairId` (ledger_role.dart:141-146), so the paid side posts as a correction while its partner posts through transit.
- **Test:** `test_audit/c10_reversed_side_pairs_test.dart`: 2 of 2 fail.
- **Example:** paybill of KES 10,000 to own KCB, reversed by M-Pesa an hour later. Two days later a customer pays KES 10,000 into KCB. Actual: paired; **Money in transit −10,000 forever**; the customer income is hidden.
- **Fix:** exclude `reversedEntries` (`cross_currency_transfers.dart:338-366`) in `findOwnTransfers` too, and unmatch any pair with a reversed side whatever its currency. Add an invariant check: transit for each currency nets to zero across settled pairs.
- **Migration:** find pairs where either side is in `_reversedPairs()`, unmatch them and repost.

---

## Hypotheses (not confirmed)

- **H1. One side of a transfer switched to another space.** `data/repositories/space_move_repository.dart:384-479` and `:520-527`. Switching one side of a paired own transfer to another space clears its partner's pairing. It then writes a new transaction on the owner's account in the target space with no transfer link. The target may count it as spending, and the side left behind as money in. Nothing warns the person or offers to move both sides. A two-database test is needed.
- **H2. Double count when the bank side arrives but does not pair.** This happens when the bank side arrives after the 3-day window, as a date-only statement row outside it, or with a difference above the allowance. Both the waiting amount and the bank credit then count (bank_balances.dart:155-175) for banks that print no balance.
- **H3. Under-count before the credit lands.** A balance-bearing bank message dated after the M-Pesa send but before the credit lands drops the waiting amount (`since` logic, bank_balances.dart:159-172). The bank is under-counted until its credit message arrives.
- **H4. Rate day can shift with the device time zone.** Rate days use `CalendarDate.local`, which takes the device's *current* offset (domain/time/calendar.dart:74-78), not East Africa Time. A person who changes time zone revalues past days at a neighbouring day's rate.
- **H5. Three formulas for exchange cost.** `exchangeCostOf` (both sides in base, each at its own day), the journal (into-day rate in the out currency, journal.dart:166-174) and `conversionBreakdown` (cross_currency_transfers.dart:648-674) can disagree when the two sides fall on different days. Insights and the books may then disagree.
- **H6. Own rate applies to every day.** `CurrencyConverter.rateOn` returns the person's own rate for every date (core/money/exchange_rates.dart:188-189). Editing it revalues all past conversions and exchange costs on the next journal sync, without a dated history.
- **H7. Leak repair hard-deletes.** `data/repositories/space_leak_repair.dart:263-269` hard-deletes rows: no Recently deleted, no reason. It then reruns `pairOwnTransfers` and rebuilds both journals (:312-317), which can create new guessed pairs (C1) during a repair.
- **H8. Transit with no resolution.** An outflow filed as "Transfer" to an account the app does not track stays in Money in transit forever. No screen shows transit (only Firefly export and business report filters read it), so the money silently leaves net worth.
- **H9. A Yes for a generic sender name.** `moveSenderKey` is keyed on a counterparty *name* (e.g. `name:MPESA`, `name:KCB`). A Yes for a generic institution name confirms every future guess with that sender, at any amount.
- **H10. Transit remainder in the lost amount.** In `_lostOnTheWay`, if only one side goes through transit (e.g. the partner was re-categorised, or the partner is in another space/database through `partners`), `lost` is 0 and transit keeps the remainder with no gap reported.

---

## Prior audit findings: status

| ID (doc) | Finding | Status now | Evidence |
|---|---|---|---|
| LG-09 (03) | FX revaluation uses floating division | **Still present** | `data/repositories/journal_repository.dart:1242` `(lotInBase * left.abs() / lot.abs()).round()`, `:1252` `(baseMinor * left / minor).round()` |
| LG-10 / PF-07 (03/02) | Net worth drops non-KES accounts | **Still present** | `domain/goals/net_worth.dart:39-45` `inCurrency` filter; no conversion |
| LG-11 (03) | P2P money in posted as income | Fixed for P2P (ledger_role.dart:183-198), but **bypassed by C1**: any guessed pair turns awaiting-payee money into an own transfer, so it is never reviewed |
| 03 table "Transfers not income/expense" | Via Money in transit | **Partly**: true for proven pairs (c9 property passes); false for guesses (C1, C8) and reversed sides (C10) |
| 03 table "Transfer fees separate: OK in journal" | Fees lines | **Partly / regressed**: fees also come from inferred shortfalls (C2) |
| 03 table "Personal/business boundary OK, not deeply tested" | decision 0027 | Untested still; see H1, H7 |
| 08 invariant 1 "own transfers cancel" | Balance identity | **Violated** in C10 (transit −10,000 left) and by C4 (transit missing from net worth) |
| 08 "Available liquidity never adds pending" | On hand formula | **Violated**: C3/C4 (waiting money added) |
| 13 Run 39 | Transfer FX from the kept rate | Works as coded but **lossy**: C7 (micros precision) |
| 02 "Multi-currency transfers not re-audited" | — | Now audited: C7, C8, H4-H6 |

---

## Proposed enhancements

1. **Separate a transfer's evidence from its accounting.** Add `pair_evidence` with the values `code | number | person | suggested`, plus the evidence ids (receipts, message hashes, the person's action id). Only the first three post as transfers. A `suggested` pair renders as two normal transactions with a "Was this a move?" chip. `roleOf` reads the evidence, not just whether `transferPairId` is set.
2. **Model pending settlements.** Add a table: `pending_settlement(id, out_tx_id, expected_account_id, amount, currency, opened_at, status: pending|settled|reversed|expired|disputed, settled_by_tx_id, evidence)`.
   - The journal keeps the amount in Money in transit.
   - Balances show "on its way" next to the destination's confirmed balance.
   - Net worth includes transit; On hand and Safe to spend exclude it.
   - It expires into a question after N days.
   - A reversal closes it as `reversed`.
3. **Define the balance views precisely.** Use these four definitions (in code and on screens):
   - **ledger balance** = journal money account
   - **reported balance** = last checkpoint
   - **available** = ledger − holds − pending in, + nothing borrowed
   - **net financial position** = assets (incl. transit, Currency exchange at reporting rate) − liabilities (Fuliza, loans, Not yet sorted kept visible, not netted)
4. **No balancing plugs from classification.** Any difference between paired amounts, or between a rate and the day's rate, posts to an explicit "unexplained transfer difference" or "unexplained exchange difference" account with a question. It becomes Fees or Exchange cost only when evidence prints it or the person confirms it.
5. **Store exact FX.** Keep both observed amounts. The rate is derived (a rational number), never stored rounded. Use the integer half-up conversion `(a*b + c/2) ~/ c` everywhere (also fixes LG-09).
6. **Cross-space transfer guard.** Refuse or warn when switching one side of a pair, or offer "move both". Each space shows "money held for / paid by" lines, never income or spending.
7. **Audit trail for automatic pairing.** Each auto-pair and unpair writes a row (rule, evidence, time). `unpairRuledOutMoves` and leak repair log what they changed, so a repost can be explained.

---

## Test ideas

**Regression (one per defect, already written as failing tests):** c1 to c8, c10 in `test_audit/`. C9 needs a provider test: one gap at 100 days, then assert the status is not `matches`.

**Property-based (harness started in `c9_property_transfers_test.dart`):**
- Random sequences of proven transfers (shared code) mixed with spending and income. Assert fees = Σ printed fees, income = Σ independent income, spending = Σ independent spending, transit = 0, Not yet sorted = 0. *Passes today.*
- Random unrelated movement pairs within the window. Assert the number auto-paired = 0. *Fails 500/500 (C1).* Extend to cross-currency, same institution (C8).
- For any set of pairs: Σ over currencies of Money in transit = Σ pending settlements; on every screen, net worth − available = transit + savings + ... (an identity between screens).
- Reversal property: for every payment with a reversal, the payment is in no pair and in no waiting list (C3, C10).
- FX round-trip: for random (foreign amount, local amount) observed pairs, store the rate, then reconvert. The result must equal the observed local amount exactly (C7). Revaluation lots: random partial withdrawals sum exactly to the lot's base value (LG-09).
- Order independence: shuffle the input entries, and pairs, journal totals and On hand must be identical.
- Idempotence: running `pairOwnTransfers`, `unpairRuledOutMoves` and journal sync twice changes nothing.

**End-to-end (database + SMS packs, like `test/features/sms/own_transfer_matching_test.dart`):**
- M-Pesa paybill to own KCB, reversed: bank shows no waiting amount, On hand correct.
- KCB credit 4 days after the paybill (outside the window): no double count, a question raised.
- One-tap own-move fix then Undo: answers restored, no later silent pairing.
- Switch one side of a transfer to Business: both spaces' income and spending unchanged, or the action refused.
- Card payment abroad via twin messages: the account walk equals the bank's balance to the cent.

**Migration acceptance:**
- Snapshot per space before and after the change: income, spending, fees, Exchange cost, transit, Not yet sorted, net worth, On hand.
- Every difference must be listed with the pair or transaction ids that caused it.
- Rerunning the migration must give identical results.
- Rollback restores `transfer_pair_id` and the answers.
