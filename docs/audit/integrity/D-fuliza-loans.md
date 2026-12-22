# Audit D — Fuliza, overdrafts, loans, debts and lending

Repository (branch `ledger-phase-1`, HEAD `448cbfe`). Paths are relative to `lib/src/` unless they start with `test/` or `test_audit/`.
Reproducing tests are in `test_audit/`. Every test asserts the **correct** behaviour, so a failing test proves the defect.

| File | Tests | Result |
|---|---|---|
| `test_audit/d_fuliza_core_test.dart` | 24 | 5 pass (controls), 19 fail |
| `test_audit/d_fuliza_property_test.dart` | 5 | P1, P2 pass; P3, P4, P5 fail (most seeds out of 300) |
| `test_audit/d_debts_test.dart` | 4 | 4 fail |
| `test_audit/d_loans_test.dart` | 5 | 5 fail |
| `test_audit/audit_helpers.dart` | helpers | — |

Run with: `flutter test --no-pub test_audit/`

Amounts are KES. Minor units appear only where a test prints them (×100).

**Headline.** When every Fuliza message arrives in order, the Fuliza walk is right: the P1 and P2 property tests pass on 300 random sequences each. The faults are elsewhere:

- When history is incomplete, or messages arrive late, missing or out of order, the app **classifies differences as Fuliza charges because that closes a gap**.
- It matches a draw to the payment it funded **by time windows, not by evidence**.
- It keeps **two or three separate copies of the same liability** (journal Fuliza owed, the FulizaTracker/FulizaLedger message-only view, and the Debts register), and they disagree.
- It **hides real Fuliza debt** from net worth and On hand in some states.

---

## Confirmed defects

### D1 — Fuliza owed from before the records, or beyond what the app knows, is posted as Fuliza charges (an expense). Severity: High

- **Where:**
  - `domain/books/journal.dart:378-394`: in `_postOne`, whatever does not balance on a Fuliza entry (`fulizaWork`) goes to `BookAccount.fulizaCharges`.
  - `journal.dart:292`: `owedDelta = owedNow - owed` takes the whole jump in a draw's printed total.
  - `domain/ledger/fuliza_debt.dart:132-138`: `repay()` clears the debt when the amount is at least what is owed, and keeps no record of the excess.
  - `domain/ledger/fuliza.dart:104-114`: `FulizaLedger` sets `fee = repayment − outstanding − access fees`. The doc comment at lines 70-73 admits that "a repayment for a draw older than the ledger looks like a fee".
- **Tests:** `d_fuliza_core_test.dart` groups D1, D1b and D1c. All fail.

| Case | Input | Expected | Actual |
|---|---|---|---|
| D1 | First messages: 2,000 in (balance 1,000) and a Fuliza repayment of 1,000 (balance 1,000). The draw is older than the records. | Fuliza charges 0 (the payment reduces an opening liability that was not known) | Journal Fuliza charges **1,000**. `FulizaLedger.feeOf` = 1,000. `LedgerTotals.feesMinor` = 1,000, with or without the journal. |
| D1b | A draw of 1,000 (+10) is seen; owed 1,010. The repayment message says 2,000 (a second draw's message never came). | charges 10; 990 unexplained | charges **1,000** (10 + 990) |
| D1c | First messages: a 1,000 payment (balance 0) and a draw of 1,000 (+10) whose printed total is **1,510** (500 owed before the records) | charges 10; Fuliza owed 1,510, of which 500 is an opening liability | `FulizaDebt.charges` is empty: it follows its own rule that the first total is not charges, and that control test passes. The **journal posts 510 as Fuliza charges.** The two engines contradict each other. |

- **Root cause:** the posting engine has no account for "Fuliza owed before the records / not yet explained". Any surplus on a Fuliza entry is plugged into the expense account.
- **Affected:**
  - Insights "Financial costs" (`insights/leakage.dart:98` reads journal `fulizaCharges`; the role path reads `FulizaLedger`).
  - Home and Activity fees, `LedgerTotals.feesMinor`, year in review (`wrapped/year_figures.dart:58,257-272`), month look-back, recurring-Fuliza leakage rule R5.
  - Every month a new user starts with Fuliza outstanding, which is common because of the 90-day first scan.
- **Proposed fix:**
  1. Add a liability-side holding account, "Fuliza owed before records (unconfirmed)". It opens against Opening balances when the first Fuliza evidence (a repayment or a first total) exceeds what the records explain.
  2. Post a repayment beyond what the book knows to that account, or to Not yet sorted, **never** to charges.
  3. Recognise a charge only from explicit evidence: the access fee printed on a draw, or the difference between two consecutive printed totals that is bounded by the tariff and has no unexplained draw (see D2).
  4. Make `FulizaLedger.feeOf` apply the same rule, or delete it and read the journal (see D5).
- **Migration:** all of this is derived. Reposting changes historic Fuliza charges and Not yet sorted for affected users. The replay must diff Fuliza charges by month before and after, and explain each change ("1,000 was a repayment of Fuliza owed before your records, not a charge"). Closed months take the delta forward under the existing closed-period mechanism.

### D2 — Unexplained shortfalls and jumps in the printed total become daily charges (gap-closing classification). Severity: High

- **Where:**
  - `domain/ledger/balances.dart:256-265`: money in while Fuliza is owed sets `paid = min(short, owed + allowance)` and `charges = paid − owed`.
  - `fuliza_debt.dart:220-224` and `fuliza_terms.dart:37-41`: `chargeAllowance` = days × max(1% of owed, 1.00).
  - `fuliza_debt.dart:115-127`: a draw's printed total beyond the previous total plus the draws since is treated as daily charges with **no upper bound** (only `extra > 0`).
- **Tests:** D2 and D2b fail.
  - **D2:** a draw of 1,000 (+10) on 1 Oct, then 5,000 in on 31 Oct with M-Pesa reporting 2,000, which is 3,000 short. There is no repayment message.
    - Expected: charges 10; the rest is unexplained.
    - Actual: charges **313**. 303 of "daily charges" come from the 30-day 1% allowance, and a 1,687 gap is still left. The leftover gap proves something else is missing, yet the full allowance is still classed as a fee.
  - **D2b:** draws on 1 Oct (1,010 owed) and 3 Oct (100 +1), with the 3 Oct total at 1,616. A 500 draw on 2 Oct was missed.
    - Expected: charges no more than 11 plus a bounded daily charge (≤ 31.20 even under the code's own 1%/day).
    - Actual: charges **516**. The missed draw's principal is booked as a fee.
- **Root cause:** the tariff model is used as a tolerance that soaks up gaps, and the result is posted as fact. A missed draw (with its unread payment) has the same shape as a daily charge, and the code always picks "charge".
- **Affected:** Fuliza charges (Insights, leakage, Debts "this month's charges"), spending (understated by the missed draw's principal), Not yet sorted (understated), and the balance check, which silently passes.
- **Proposed fix:**
  - Recognise a daily charge only when (a) a printed total or a repayment message states it, or (b) a repayment message names the amount and the balance arithmetic is exact.
  - Otherwise post the difference to Not yet sorted with a typed lead: "Possibly Fuliza daily charges of up to X: confirm".
  - Bound the jump in a printed total by the tariff for the days elapsed. Any excess is "missing Fuliza draw(s)", not a charge.
  - `chargeAllowance` may *rank* leads. It must never post.
- **Migration:** derived. Reposting moves amounts from Fuliza charges to Not yet sorted and raises review items. Users must be told why their Fuliza charges fell and their unsorted rose.

### D3 — A draw is matched to the payment it funded by a 10-minute window that ignores amount, direction and order. Result: Fuliza double-counted, negative openings, spurious gaps and negative Fuliza charges. Severity: Critical

- **Where:**
  - `balances.dart:150-165`: a draw within `fundedWithin` (10 min, `fuliza_terms.dart:53`) of **any** last reported balance is "funded" by that entry, whether it was money in or a payment of a different amount.
  - `balances.dart:266-276` and `389-394`: the inferred draw `drawnFor` is skipped only when a draw **follows** the payment (`_drawFollows`, within 10 min). A notice stamped earlier is not seen.
  - `journal.dart:249-256`: the opening balance is solved backwards from the first checkpoint, including that `fundedBy`.
- **Tests:**
  - **D3:** 100 in (balance 100) at 10:00. A 500 payment at 10:05 reports 0. The draw notice (400 +4, total 404) is stamped 20 s *before* the payment, which happens when the phone clock is behind network time (notices use the receive time, payments the printed time; see `docs/audit/experience/02-mpesa-reconciliation-rca.md:110`).
    - Expected: owed 404, charges 4, opening 0.
    - Actual: **owed 808** (walk and journal), **charges 8**, **opening −400**. The balance check reports **no gap**: the "no balance gap" control passes, so the error is silent.
  - **D3b:** the statement form of the same thing. The draw line and the payment line share one timestamp, with the draw line first.
    - Expected: opening 0, no gap.
    - Actual: opening **−400** and a +400 Not-yet-sorted gap.
  - **P3** (`d_fuliza_property_test.dart`): 300 random sequences, every message present, notices stamped 1-30 s before their payments. Most seeds fail.
    - Seed 28: Fuliza charges **−242.40** (an expense posted as a credit) against a true 2.40, plus a negative opening.
    - Seed 19: owed 5,293 against a true 2,786.
- **Root cause:** the draw-to-payment match is a time heuristic. The deterministic evidence exists but is not used: the notice and the payment carry **one transaction code**, as `data/repositories/fuliza_split_repair.dart:9-11` says ("The two print one code, amount and minute"). The draw amount also equals the payment amount plus fee minus the wallet before it. `LedgerEntry` does not carry the receipt code, so the walk cannot use it.
- **Affected:** M-Pesa wallet opening, Fuliza owed, On hand, Safe to spend, net worth, Fuliza charges (which can go negative), Not yet sorted and the balance check.
- **Proposed fix:**
  - Carry `receiptNo` on `LedgerEntry`.
  - Pair a draw with its payment by code, falling back to the exact amount equation within the same minute.
  - Never let a draw be "funded" by money in.
  - When neither rule matches, post the draw on its own and raise an ambiguity item. Do not guess.
  - Make `drawnFor` check for a matching draw on either side of the payment.
- **Migration:** derived postings, but openings and Fuliza owed for affected users will move by whole draw amounts. The replay must show the before and after of the opening balance, Fuliza owed and Fuliza charges for each M-Pesa account, and keep the old figures for the rollback snapshot.

### D4 — A genuine new draw within 30 minutes of a repayment is ignored. Severity: Medium-High

- **Where:** `balances.dart:217-229` (`alreadyRepaid`). A draw that is not funded, comes within `repaidWithin` (30 min) of the last repayment, and whose printed total is at most that repayment's amount is skipped.
- **Test:** D4. Owed 1,010 is repaid by 1,010 money in, leaving 0 (a repayment message with the same balance). 25 minutes later a draw of 500 (+5) arrives with total 505; its payment's message is missing.
  - Expected: owed 505.
  - Actual: **0** in both the walk and the journal.
- **Root cause:** a heuristic meant to drop stale notices compares amounts within a time window and does not use the new total as evidence.
- **Affected:** Fuliza owed, net worth, On hand and Safe to spend, until a later balance contradicts it. That later contradiction then appears as an unexplained gap.
- **Fix:** a printed total is M-Pesa's own statement of the liability. Treat a total as stale only when it carries the same receipt code as a draw already counted, or when it is identical to the pre-repayment total and the code is the same.
- **Migration:** derived.

### D5 — Views that read only Fuliza messages ignore repayments and draws M-Pesa made automatically. Severity: Medium

- **Where:**
  - `domain/debts/fuliza_tracker.dart:38-71`: outstanding and days overdrawn are computed from draw and repayment messages only.
  - `fuliza.dart:83-117` (`FulizaLedger`).
  - `domain/ledger/ledger_totals.dart:161,192`: `debtRepaymentMinor` comes from `fuliza.principalOf(repayment message)` only.
  - Used by `features/debts/application/debts_overview_provider.dart:164`, `insights/*`, `wrapped/year_figures.dart`.
- **Test:** D5. A draw of 1,000 (+10). Salary of 5,000 arrives and M-Pesa reports 3,990 (it kept 1,010). There is no repayment message.
  - The journal control passes: owed 0.
  - `FulizaTracker.outstandingMinor` = **1,010** (expected 0).
  - `LedgerTotals.debtRepaymentMinor` = **0** (expected 1,000), with or without the journal.
- **Root cause:** there are three Fuliza engines (`WalletWalk`/`FulizaBook`, `FulizaLedger`, `FulizaTracker`), and only the first understands M-Pesa's automatic repayment from money in.
- **Affected:** Debts screen (Fuliza days overdrawn and the "climbing" nudge), debt repayment totals, cash-flow views and Insights on the role path.
- **Fix:** one Fuliza engine. Derive the tracker and the totals from journal postings to `fulizaOwed(account)` (debits are repayments, credits are draws).
- **Migration:** none for stored data. Displayed history changes.

### D6 — One month, several Fuliza charge figures. Severity: Medium

- **Where:**
  - The journal posts all daily charges found between two totals **on the later draw's date** (`journal.dart:292`, `378-394`).
  - `FulizaDebt.chargesIn` (Debts screen, `features/debts/presentation/debts_screen.dart:363`) spreads them day by day (`fuliza_debt.dart:284-293`).
  - `FulizaLedger` (role-path Insights) recognises them at the **repayment**.
  - `whereItWent` (`domain/ledger/gap_leads.dart:254-289`) uses access fees, inferred-draw fees and `chargesIn`, and leaves out repayment excesses that the journal does book (D1, D7).
- **Test:** D6. A draw on 30 Oct (owed 1,010), then 2 Nov 100 (+1) with total 1,141, which is 30 of daily charges.
  - `chargesIn(Oct)` = 10, a passing control.
  - Journal October Fuliza charges = **10** (access fee only). Expected 20 (access fee plus the 31 Oct charge).
- **Root cause:** there is no single dated charge record.
- **Fix:** post daily charges as their own journal entries on the dates they accrued. That is the spread `FulizaDebt` already computes, posted once. Every view then reads those entries.
- **Migration:** derived. Charges move between months, so closed months need a forward delta.

### D7 — A hand-added Fuliza repayment beyond what is owed: the journal books the excess as charges while FulizaLedger books none. Severity: Medium

- **Where:**
  - `journal.dart:378-394` (no check of `TransactionSource.manual`) against `fuliza.dart:113` (manual repayment, fee 0).
  - The Balance check lead "It went to Fuliza" (`gap_leads.dart:56-65`, `185-198`; `features/balances/presentation/balance_check_screen.dart:742-755`) adds such a manual repayment and marks itself `exact: true`. It is offered when the gap is at most owed plus a 1-day tariff allowance.
- **Test:** D7. Owed 1,010; a hand repayment of 1,100.
  - `FulizaLedger.feeOf` = 0 (control passes).
  - Journal charges = **100** (10 access fee + 90). Expected 10.
- **Fix:** a repayment beyond what is owed goes to Not yet sorted or the opening-Fuliza account (D1). The lead must not be `exact` when it relies on a tolerance.
- **Migration:** derived.

### D8 — A Fuliza draw inferred from balances is posted as fact, with an access fee from a hard-coded 1% rate that is never reversed. Severity: Low (amount), High (principle)

- **Where:**
  - `balances.dart:266-276` and `fuliza_debt.dart:182-194`: `drawnFor` uses `fulizaTerms.accessFee`.
  - `fuliza_debt.dart:196-203`: `walletHasMoney` clears the debt but keeps the invented fee.
  - `fuliza_split_repair.dart:85` re-creates access fees the same way.
- **Tests:**
  - **D8:** 140 in (balance 140), then a 280 payment reporting 0, with no Fuliza message.
    - Expected: no recognised fee, and the 140 held as an inference awaiting confirmation.
    - Actual: 1.40 Fuliza charges, Fuliza owed 141.40, no gap, no inferred status.
  - **D8b:** the same, and the next day 200 in reporting 200. Nothing was owed: a 140 money-in message had been lost. The inferred fee of **1.40 remains**.
- **Note:** M-Pesa does not let a payment exceed the wallet without Fuliza, so this inference is well supported. The defect is that it is (a) not labelled as inferred, (b) priced from a hard-coded tariff, and (c) not unwound when later evidence contradicts it.
- **Fix:** give the posting an `inferred` evidence status, take the fee from the notice when it arrives, and reverse both when a later balance contradicts the draw.
- **Migration:** derived.

### D9 — A loan repayment recorded by hand and the same repayment read from a message both reduce the debt. Severity: Medium

- **Where:**
  - `data/repositories/debts_repository.dart:511-549`: `_repaymentsByDebt` merges linked message outflows and `loan_payments` rows with no duplicate check.
  - `debts_repository.dart:272-289`: `recordPayment` has no guard.
  - The only protection is the hint "Payments in your messages count on their own." (`features/debts/presentation/debt_payment_sheet.dart:141-143`). The lending screen offers the same hand payment for borrowed loans (`features/lending/presentation/lending_screen.dart:271-279`).
- **Test:** D10 in `d_debts_test.dart`. A loan of 100,000. A lender repayment message of 20,000 is linked on reading (`linkLoanRepayment`), and the person also records 20,000 by hand that day.
  - Expected: owed 80,000, or the duplicate flagged.
  - Actual: **60,000**.
- **Fix:** when a hand payment is recorded within ±2 days and ±1 KES of a linked message repayment on the same debt, refuse it or require confirmation. The reverse applies when a message is linked after a hand payment. Keep both records and mark one as `duplicateOf`.
- **Migration:** scan existing `loan_payments` against linked transactions. List the candidates for the user and do **not** delete automatically.

### D10 — (PF-11) Overpaying a debt is hidden: owed is floored at 0. Severity: Low

- **Where:** `debts_repository.dart:591` (`owed = base > repaid ? base - repaid : 0`).
- **Test:** D12. A loan of 10,000 and a linked repayment of 12,000.
  - Expected: −2,000, surfaced.
  - Actual: 0.
- **Fix:** keep the signed value and show "paid 2,000 more than recorded: confirm the balance". Net worth must not drop the 2,000.
- **Migration:** none.

### D11 — Fuliza registered under Debts is subtracted from net worth twice. Severity: High (net worth understated by everything owed to Fuliza)

- **Where:**
  - `features/debts/presentation/debt_sheet.dart:190-191` offers `DebtType.fuliza`.
  - `domain/debts/repayment_matcher.dart:86-103` suggests linking Fuliza repayments to it.
  - `features/goals/application/goals_overview_provider.dart:56-72` passes all debts (`DebtProgress.remainingMinor`) to `NetWorth.at`.
  - `NetWorth.at` (`domain/goals/net_worth.dart:42-60`) already takes Fuliza owed off through `heldAt`.
- **Test:** D13. M-Pesa with Fuliza owed 1,010 in the journal, plus a Debts entry "Fuliza" of 1,010.
  - Expected: net worth −1,010.
  - Actual: **−2,020**.
- **Fix:** remove `DebtType.fuliza` from the debt sheet, or keep it as a read-only mirror of journal Fuliza owed that is left out of `debtsOwedMinor`. The same review applies to `DebtType.overdraft` against an overdrawn bank account (hypothesis H6).
- **Migration:** existing Fuliza-typed debts must be listed for the user ("Fuliza is tracked on M-Pesa; remove this duplicate?"). Do not delete silently.

### D12 — Fuliza owed that the journal holds is hidden from what M-Pesa is worth, On hand, Safe to spend and net worth. Severity: High

- **Where:**
  - `data/repositories/journal_repository.dart:1452`: `readJournal` returns `withFuliza(shown: tracked && fulizaSeenIn(db))`.
  - `data/repositories/fuliza_tracking.dart:26-33`: `fulizaSeenIn` needs a transaction of kind `fulizaDraw` or `fulizaRepayment`.
  - `domain/books/journal_balances.dart:207-219`: hidden Fuliza reads as 0, so `heldAt` equals the wallet.
- **Tests:** two D14 tests in `d_loans_test.dart`.
  1. **No Fuliza message at all.** Fuliza notices were never received or read; balances only, the D8 pattern. The journal holds owed 141.40 (control passes), but the view the app reads gives `heldAt` = **0**. Expected −141.40.
  2. **"Track Fuliza" switched off.** Owed 1,010 in the journal, `heldAt` = **0**. Expected −1,010.
- **Root cause:** a display switch is applied to the balance *values* that feed net position, not just to what the screens show.
- **Fix:** the switch may hide Fuliza *labels*, but net worth, On hand and Safe to spend must always subtract the liability the journal holds. `seen` must also count postings to `fulizaOwed`, not only Fuliza-kind rows.
- **Migration:** none. Displayed net worth and On hand fall for affected users, so explain why.

### D13 — (PF-01 residual) A loan credited by the bank in a business space is income. Severity: Medium (inflates turnover and profit, and any tax figure computed from income)

- **Where:** `domain/ledger/ledger_role.dart:183-205`. Only Personal sends money in that nobody filed to Awaiting payee (line 196). In business spaces, an unfiled `bank` or `deposit` inflow becomes `income`.
- **Test:** D15. A `bank` inflow of 200,000, no category, business space.
  - Expected: not income.
  - Actual: `LedgerRole.income`.
- **Fix:** in every space, treat money in that nobody filed and that does not come from a known customer as a neutral pending classification. Parse lender disbursement messages to `borrowing`.
- **Migration:** reclassifies historic business income. Filed tax periods keep their snapshot, and each change is explained.

### D14 — Journal "Borrowed" has no opening for loans taken before the records, so it goes debit, and it is disconnected from the Debts register. Severity: Medium

- **Where:**
  - `domain/books/adjustment_postings.dart:99-121`: "owed before" exists only for Owed to you and Owed to suppliers, not Borrowed.
  - `domain/books/books.dart:513-525`: a repayment debits Borrowed.
  - The register's `startingBalanceMinor` is never posted.
- **Test:** D16. A `loanRepayment` message of 10,000 on a loan that existed before the records.
  - Expected: Borrowed credit ≥ 0 (the register says 90,000 owed).
  - Actual: Borrowed credit **−10,000**, a liability that reads as an asset.
- **Root cause:** there are two stores for the same liability.
- **Fix:** post each debt's starting balance, or its confirmed balance at `balance_as_of`, as an `owedBefore`-style opening entry to `Borrowed(debtId)`, with a sub-ledger per debt. The register then reads its owed amount from the journal.
- **Migration:** a new opening entry per debt, dated at the books' start or `balance_as_of`, then compare the register and the journal per debt.

### D15 — Interest that the lender's own balances prove is never recognised; an unknown split is not flagged. Severity: Medium

- **Where:**
  - `data/repositories/message_links.dart:174-222`: `linkLoanRepayment` confirms the lender's balance on the debt but never works out interest.
  - `ledger_role.dart:257-263`: `interestOf` is 0 when `interestPartMinor` is null.
  - No "split unknown" flag exists. Grep finds nothing, although doc 08 §1 requires one.
- **Test:** D17. Message 1: paid 10,000, 100,000 left. Message 2: paid 10,000, 91,500 left.
  - The register owed is 91,500 (control passes).
  - `interestOf(message 2)` = **0**. Expected 1,500.
  - Expenses miss 1,500, and journal Borrowed (debited 10,000) differs from the register by 1,500.
- **Fix:** when two consecutive lender messages print the owed amount, interest and fees = paid − (owed_before − owed_after), when positive, with evidence = both messages. A negative result means a missing repayment or disbursement, never negative interest. Otherwise show "interest split unknown".
- **Migration:** derive interest for pairs of stored lender messages and propose it for confirmation, in line with N02's rule that past repayments are never edited silently.

---

## Hypotheses (not confirmed)

- **H1 — Fuliza fee model.** `fuliza_terms.dart:47-55` assumes 1% a day with a minimum of 1.00, on any amount. The real Safaricom tariff is believed to use tiered daily maintenance bands, with no daily charge on small balances. **No official tariff is written in the repo**, so this cannot be confirmed here. It matters because the model is used to classify gaps (D2), to create fees (D8) and to repair data (`fuliza_split_repair.dart:85`), so any mismatch turns directly into invented charges. Recommendation: version the tariff with an effective date and a source, and use it only to rank leads.
- **H2 — `fuliza_split_repair.dart:178-202`** writes a payment from a statement's Fuliza line when no payment with that code is stored. It assumes an earlier version dropped that line. It is a one-off repair, but it creates a transaction from inference. Its fee at line 85 is the 1% figure, not one read from the notice. Needs real legacy data to judge.
- **H3 — `FulizaLead` is `exact: true`** while being gated by a tolerance (`gap_leads.dart:193-197`). Combined with D7, one tap can turn part of a gap into Fuliza charges. Not reproduced end to end.
- **H4 — Hand loan payments (`loan_payments`) move no money account.** If the person paid from a Cash account the app tracks, Cash is overstated. Hand interest posts Dr Loan interest / Cr *Opening balances* (`adjustment_postings.dart:84-97`), which is equity mid-period.
- **H5 — Top-ups on an existing debt never raise the register's owed.** `_repaymentsByDebt` reads outflows only (`debts_repository.dart:517-519`).
- **H6 — A bank overdraft registered as a Debt (`DebtType.overdraft`) while the bank account shows a negative balance** would be subtracted twice, the same mechanism as D11. Untested.
- **H7 — Latent: `DebtsRepository.linkRepayment` sets only `debt_id`.** A linked plain paybill stays `spending` (test D11 in `d_debts_test.dart` fails: role `spending`). No production caller exists today; the UI uses `payBack` (which sets the loan category) or `linkLoanRepayment`. It becomes a defect when wired up.
- **H8 — Pairing a repayment message with money in by equal balance within 30 min** (`balances.dart:167-195`) could mis-pair two inflows that both report 0 when one repayment message is missing. P1 and P2 did not hit it.

## Prior audit findings — status

| ID (doc) | Claim | Status now | Evidence |
|---|---|---|---|
| PF-01 (02) | Loan proceeds counted as income | **Partly fixed** | Personal: fixed (`ledger_role.dart:196`). Business: still income (D13 test). |
| PF-02 (02) | Interest never an expense | **Partly fixed** | `interest_part_minor`, `interestOf` and journal Loan interest exist. Interest proven by lender balances is not derived and an unknown split is not flagged (D15). For Fuliza, the "fee" can include principal from before the records (D1). |
| PF-03 (02) | No loan received or interest category | **Fixed** | `domain/categories/default_categories.dart:180-190` (`loanSeeds`). |
| PF-04 (02) | Unregistered loan has no liability | **Still present** | No unregistered-loan liability anywhere (grep). Net worth counts the cash and no debt. |
| PF-10 (02) | Journal and role paths disagree | **Still present for Fuliza** | D1, D5, D6, D7. |
| PF-11 (02) | Debt floored at 0 | **Still present** | `debts_repository.dart:591`; D12 test. |
| PF-13 (02) | Debt currency ignored | **Still present (code)** | `domain/goals/debt_progress.dart` `remainingMinor` sums every debt; `goals_overview_provider.dart:72` passes it to KES net worth. |
| N02 (14) | Loan principal and interest against lender | **Implemented** (not re-run here) | `debts_repository.dart:344-424`, table `debt_interest_adjustments`. The gap remains that interest is not derived from consecutive lender messages (D15). |
| LG-11 (03) | P2P and unlinked loans posted as income | **Partly fixed** | Same as PF-01/PF-09: business spaces unchanged. |
| 02 "Checks with no defect": Fuliza fee once | Fee counted once | **True only for clean data** | P1 and P2 pass. Fails with history before the records (D1), notices out of order (D3, which also double-counts the access fee) and hand repayments (D7). |
| 00 summary: "Fuliza fee … right and tested" | | **Partly** | As above. |
| experience/02 RCA: "Fuliza notice received late sorts after the payment" | Risk | Late in normal order works (P1). **Early notice is a confirmed defect** (D3, P3). | |
| experience/08 M5-M7 | Fuliza draw, repayment, out-of-order notice | M5 and M6 hold (P1). M7 holds only with no other reported balance within 10 min before the notice (D3). | |

## Proposed enhancements

### E1 — Fuliza as compound, evidence-carrying events

Replace `FulizaBook`'s running integer with dated events. Each event is posted once, keeps its evidence and has a status.

```
FulizaEvent {
  kind: draw | accessFee | dailyCharge | repayment | autoRepayment | openingOwed | writeOff
  amountMinor, date, accountId
  evidence: [transactionIds / receipt codes / printed totals]
  status: verified        // the message states it
        | derived         // exact balance arithmetic, e.g. money in − balance increase
        | inferred        // tariff or time based; never posted to expense, held in a suspense account
        | unexplained     // Not yet sorted
        | authorised      // the person confirmed it, with a reason
}
```

- **Payment plus draw** form one compound event, keyed by receipt code:
  - Dr expense (the payment) = wallet part + Fuliza part.
  - Cr Wallet (wallet part).
  - Cr Fuliza owed (draw + access fee).
  - Dr Fuliza charges (the printed access fee).
- **Money in with an automatic repayment** is one compound event:
  - Dr Wallet (credited part).
  - Dr Fuliza owed (principal repaid).
  - Dr Fuliza charges (charges, only when stated or derived exactly).
  - Cr Income or Awaiting payee (the full inflow).

  Any repayment message is evidence attached to it, not a second transaction.
- **Daily charges** are posted per day from consecutive printed totals. They are bounded by a versioned tariff, and any excess is a `missing draw` lead.
- **Opening Fuliza owed** is its own event, created from the first evidence that exceeds what the records explain.
- **One engine.** `FulizaTracker`, `FulizaLedger`, `FulizaDebt.charges`, `whereItWent` and `LedgerTotals` all read these events or their journal postings.

### E2 — Four distinct figures per M-Pesa account (and per bank with an overdraft)

| Figure | Definition | Used by |
|---|---|---|
| Wallet balance | What M-Pesa reports (asset, ≥ 0) | Balances row |
| Liability | Fuliza owed, or overdraft owed (journal `fulizaOwed`, always counted) | Debts, net worth |
| Available funds | wallet − rainy day − goals aside − held for other spaces. **Never** the unused Fuliza limit. | On hand, Safe to spend |
| Net position | Σ assets − Σ liabilities, with one liability store (journal); the Debts register is a sub-ledger | Net worth |

A "Track Fuliza" switch hides labels only.

### E3 — One liability store for loans

Add `Borrowed(debtId)` sub-accounts:

- The opening is the starting or confirmed balance.
- A disbursement posts Cr Borrowed.
- A repayment posts Dr Borrowed (principal) and Dr Loan interest (evidence-based).
- A lender balance becomes a checkpoint: a difference is either derived interest (if higher) or a missing repayment lead (if lower).

The register reads from the journal. Hand payments carry `fromAccountId` (or "outside the books") and a duplicate check against message repayments.

### E4 — Deterministic matching

- Carry `receiptNo` on `LedgerEntry`.
- Match notice to payment and repayment to money in by code first, then by an exact amount equation, and only then raise an ambiguity item.
- Remove the `fundedWithin`, `repaidWithin` and `alreadyRepaid` heuristics from posting.

### Migration and replay (applies to D1-D8 and D12-D14)

1. Snapshot the current journal per space: per account and per month, record opening, wallet, Fuliza owed, Fuliza charges, Not yet sorted and Borrowed.
2. Repost with the new engine into a shadow generation; do not overwrite.
3. Diff the snapshots, and attribute each change to a rule ID (D1-D8).
4. Show material changes, for example any account or month that differs by more than KES 1, with a plain explanation.
5. Closed periods receive a forward adjustment entry with its reason. Nothing is backdated.
6. Keep the old generation for rollback. Replay must be idempotent: same inputs, same journal fingerprint (`journal_fingerprint.dart`).
7. Duplicate hand/SMS repayments (D9) and Fuliza-typed debts (D11) become user review items. Nothing is auto-deleted.

## Test ideas

- **Full and partial repayments**
  - Draw → partial repayment message with `owed` printed → full repayment. Charges equal the printed totals' differences only.
  - Repayment exactly equal to owed, with and without a repayment message (balance only).
  - A repayment that includes accrued daily charges, where both totals are printed. Charges equal the stated difference, posted on the days they accrued.
- **Missing and delayed messages** (extend `d_fuliza_property_test.dart`)
  - Drop notices (P4 and P5 currently fail).
    - Status (2026-12-22): P4 and P5 as written are not adopted: they need
      the lost draw held exactly, which the owner's rules rule out (Fuliza
      from balances alone never counts; charges only from evidence). Under
      those rules they found a real defect: a lost draw's money was taken
      as daily charges on the next total (19 and 13 seeds of 300). Fixed:
      a payment that leaves the wallet at 0 with no draw message is paid
      out of the next printed total first; only the rest can be daily
      charges. `test/domain/ledger/fuliza_lost_notice_property_test.dart`
      checks that charges and owed never exceed what happened.
  - Drop repayment messages (P2 passes).
  - Drop a money-in message.
  - Duplicate messages and a statement overlapping SMS.
  - Notice before or after its payment by up to ±90 s (P3 fails).
  - Two Fuliza-funded payments within 10 min where the first notice is lost (P4 seed 64: charges +1,748, gap −1,731).
- **History before the records:** the first message is a repayment, or a draw whose total exceeds amount plus fee. Charges = 0 beyond printed fees, and an "opening Fuliza owed" event is created.
- **Equal-amount unrelated transactions:** money in and an unrelated 500 payment within 10 minutes of a draw of 500.
- **Invariants for every random sequence:**
  - wallet ≥ 0
  - Fuliza owed ≥ 0
  - opening matches the generator's opening
  - Σ Fuliza charges = Σ access fees + Σ daily charges generated
  - charges ≥ 0 every month
  - net worth = generator assets − generator liabilities
  - no Not yet sorted when every message is present
  - all three Fuliza views agree
- **Daily-charge generator:** a configurable, versioned tariff in the test generator. Assert the app never posts more charges than the totals state, and books an excess jump as a missing draw.
- **Debts**
  - A hand payment plus an SMS of the same amount, date ±1 day → flagged.
  - A lender balance sequence derives interest.
  - Overpayment surfaced.
  - A Fuliza-typed debt is not subtracted twice.
  - A loan taken before the records: Borrowed opening equals the register.
- **Cross-space:** a Fuliza draw that funded a payment split to another space keeps the Fuliza liability in the M-Pesa space.
- **Business space:** an unfiled bank credit is not income and not turnover.
