# 14 — Second-round findings (N01–N04)

Branch `feat/financial-and-consulting-rehabilitation`, December 2026.
Synthetic data only. Each finding: root cause, reproduction test (written
first and seen failing), correction, affected files, results, migration
implications. Test numbers for the whole suite are in doc 13.

## N01 — An inferred inflow could start a payday cycle

**Severity:** High (planning). **Status:** Fixed (domain + provider); UI
prompt pending mockup.

**Root cause.** `detectPayday` (`lib/src/domain/plan/payday.dart`)
treated three different things as salary and summed them: income filed as
Salary or under a planned income category (confirmed), income in any other
category of at least half the expected income (amount match), and unfiled
money in that `isUnfiledIncome()` keeps for payday (a bank credit nobody
filed). A bank loan of 60,000 against a 100,000 plan therefore started a
payday with `fromMessage: true`, and the checklist split the loan as if it
were pay. When salary had also landed, an unrelated inflow inflated the
payday amount.

**Reproduction.** `test/domain/plan/payday_candidates_test.dart`, written
first; it failed to compile against the old API (no basis / candidates)
and, by construction, the "confirmed salary is not inflated" case summed
98,000 + 70,000 under the old rules.

**Correction.**
- New `PaydayBasis { confirmed, planned, candidate }` on `Payday`, plus
  `candidates` (the inferred inflows in the window) and
  `needsConfirmation`.
- Confirmed salary alone sets the amount; candidates are listed beside it
  but never added. Without confirmed salary, a candidate makes a
  `PaydayBasis.candidate` payday that `needsConfirmation` (this keeps the
  existing expectation in `payday_test.dart`, which finds 60,000 on the
  planned day, unchanged). Without either, the planned income date is a
  `PaydayBasis.planned` payday as before.
- `PaydayProposal.shouldOffer` is false while `needsConfirmation`: the
  checklist is never offered from inferred money. The provider exposes
  `needsConfirmation` and `candidates` for a confirmation prompt
  (owner decision D1 in doc 15: inferred candidates never count).
- Existing expectations are unchanged: "counts a large uncategorised
  income as salary" still finds a payday of 60,000 — now as a candidate.

**Affected files.** `lib/src/domain/plan/payday.dart`,
`lib/src/features/plan/application/plan_providers.dart`,
`test/domain/plan/payday_candidates_test.dart`, `test/domain/fixtures.dart`
(adds an optional `inPersonalSpace` so tests can model Personal entries).

**UI still needed (pending mockup).** A "Is this your pay?" prompt on the
payday banner listing `candidates`, with Confirm (files it under Salary,
which makes it confirmed) and Not pay. Until then no checklist appears for
a candidate-only payday.

**Migration.** None; no schema change.

## N02 — Historical loan principal/interest vs lender statements

**Severity:** High (debt and net worth). **Status:** Domain done; the
persisted adjustment needs a new table — **stopped at the approval gate**.

**Root cause.** A loan's balance is `startingBalance` (or a confirmed
`debts.balance_minor` at `balance_as_of`) less the principal part of each
repayment. Repayments recorded before interest parts existed read as all
principal (null `interest_part_minor`). When the lender's statement shows
more owed, the only tool is to confirm a new balance, which absorbs the
difference without ever recognising it as interest expense: history is
corrected silently.

**Design (owner-approved decision D2).** The person enters the lender's
balance at a date. The app shows its own balance at that date, the
interest already recorded and the gap. If the lender says more is owed,
the person may record **one dated interest adjustment** for the gap with a
**required reason**; past repayments are never changed. If the lender says
less is owed, it is never interest: the app asks the person to look for a
missing repayment or an over-stated interest part.

**Reproduction / tests.** `test/domain/debts/loan_reconciliation_test.dart`:
gap computed from principal parts only; repayments after the statement
ignored; adjustment dated the statement day with a trimmed reason;
refused without a reason; refused for a lower or equal lender balance;
interest part above the amount clamps; statement before opening refused;
repayments unchanged after building the adjustment.

**Correction (this branch).** `lib/src/domain/debts/loan_reconciliation.dart`
(`LoanReconciliation`, `ReconciledRepayment`, `LoanGapKind`,
`InterestAdjustment`). Pure domain; nothing is stored.

**Why it stops here.** Storing the adjustment needs somewhere that holds a
date, an amount, a reason and the debt, and posts Dr Loan interest / Cr
Loan. No existing table fits without abusing it (a `loan_payments` row
would read as cash paid). Proposal: `debt_interest_adjustments` (doc 15
§A.2.4). Repository and UI wait for approval.

**Migration.** Proposed table only; no backfill, nothing guessed.

## N03 — Version 66 migration: identification, idempotency, explanation

**Severity:** Medium (trust in historical figures). **Status:** Verified;
explanation and review queue implemented (domain + provider); UI pending
mockup.

**Legacy space identification.** Migration 66 writes `space.kind =
personal` only where the setting is missing (`INSERT OR IGNORE`), and
reposts the journal only for Personal. Every space database made since
the spaces feature (#183) records its kind in `becomeSpace` (create and
change kind), and the backup/restore path carries `space.kind`
explicitly (`lib/src/features/backup/data/local_database_backup.dart`).
So a business database cannot be mistaken for Personal unless its
`app_settings` row was removed by hand. Residual risk documented; a
registry cross-check (spaces list vs database kind) is listed as a
follow-up, not implemented.

**Integrity tests.** Existing
`test/data/loan_interest_space_kind_migration_test.dart` covers v60/v64 →
current: columns, categories, Personal recorded, a business kind kept,
balances and debt unchanged, rerun no-op. Added to it: after upgrade from
v60 and v64 the journal has no unbalanced entry, and rerunning the upgrade
leaves the journal entry count and balances unchanged.

**Explanation of changed figures.** Before v66, money in nobody filed
(other than from unnamed people) counted as Personal income; now it waits
(`isUnfiledIncome`). New
`lib/src/domain/ledger/income_reclassification.dart`
(`IncomeReclassification.of`) computes on the phone, per month, income
before (now + unfiled inflows) and after, how many inflows moved, and
the **review queue** of those inflows, newest first. Nothing is rewritten;
filing an item is the person's explicit choice.
`incomeReclassificationProvider`
(`lib/src/features/review/application/income_review_providers.dart`)
reads the last 12 months.
Tests: `test/domain/ledger/income_reclassification_test.dart`.

**UI still needed (pending mockup).** "Why your income changed" sheet
(per-month before/after) and a review list.

**Migration.** None new.

## N04 — Savings estimates

**Severity:** Medium (copy and assumptions). **Status:** Fixed; KRA
validation pending.

**Findings.**
1. 15% WHT was a bare constant. Now `SavingsWithholding` names
   `residentInterest` (15%), `saccoDividend` (5%) and
   `exemptInfrastructureBond` (0%), each with its source and "verify with
   KRA"; `withholdingBasisPoints` stays as the resident default.
   `withholdingOn`, `MonthlyEstimate` and `FixedDepositTerms` take a rate.
2. Simple vs compound: the monthly estimate is simple interest for a
   twelfth of a year (kept; the UI and its tests use it). Added
   `MonthlyEstimate.compoundedDaily` (actual/365, daily credit rounded
   to the cent, integer arithmetic) for money market funds.
3. Rounding: one rule everywhere, half up to the minor unit (`_share`).
4. Fixed deposits: `DayCount.actual365` added (most Kenyan banks);
   default stays `monthsOver12` so existing figures (and tests) do not
   change. Switching the UI default is an owner decision.
5. Copy now says "Estimated ..." on every figure, the withholding label
   is built from the rate, and a note says it is an estimate, not
   guaranteed, and only interest that arrives counts as income.
6. Estimates are never income: a test asserts that only
   `domain/savings/account_rate.dart` and the savings rate fields import
   the estimate code (no ledger, totals, books or tax code reads it).

**Tests.** `test/domain/savings/interest_estimate_review_test.dart`;
existing `interest_estimate_test.dart` and `savings_rates_test.dart`
unchanged and passing.

**Assumptions still to validate against KRA sources** (kra.go.ke was not
reachable from this network): 15% final WHT on resident interest
(banks, MMFs, fixed deposits); 5% on SACCO dividends/interest; which
infrastructure bonds are exempt; whether MMF distributions are interest
for WHT; banks' day count per product.

**Migration.** None.
