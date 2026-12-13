# 02 — Personal finance money audit (Personal Space)

Scope: every money figure in the Personal Space (Home, Accounts, Activity, Income, Expenses, Budgets/Plan, Safe-to-spend, Goals/savings, Debts/loans, Net worth, Cash flow forecast, Financial health, Insights, Reports). Branch `claude/financial-audit` (from `origin/dev`). Line numbers are current at audit time. Synthetic data only.

Golden scenario: `test/money_audit/golden_scenario_test.dart` (see §4).

## 1. Metric inventory

| Metric (screen) | Formula as coded | Source of truth | Period | Currency | Exclusions | Unknown / incomplete |
|---|---|---|---|---|---|---|
| Role of a transaction (all) | `roleOf` decision tree | `lib/src/domain/ledger/ledger_role.dart:132-209` | n/a | n/a | balance records, splits → betweenSpaces | uncategorised inflow → **income** (`:196`); uncategorised P2P inflow → awaitingPayee (`:184-188`); uncategorised outflow → spending (`:207`) |
| Income | Σ income role inflows − outgoing reversals; or journal parts | `ledger_totals.dart:72-131`, `incomeOf` `ledger_role.dart:232` | `[from,to)` instants | base (KES) only (`ledger_totals.dart:51-52`) | transfers, borrowing, awaiting payee | journal path vs role path can differ when an entry is unposted (`:72` vs `:98`) |
| Money in (Home, Activity, Ask) | income + awaitingPayee | `isMoneyArrived` `ledger_role.dart:81-91` | span | KES | borrowing, refunds | P2P not yet named counted as money in |
| Spending | spending role − inbound refunds | `spendingOf` `ledger_role.dart:224-228` | span | KES | fees, tax, saving, debt repayment | uncategorised outflows count |
| Money out (Home) | spending + fees | `InOut.of` `domain/home/home_period.dart` (~l.70) | month / week / since payday | KES | debt repayments, savings, tax | — |
| Fees | entry fee + charges + Fuliza fee share + FX cost | `ledger_totals.dart:77,98,104,111` | span | KES | leftOut | — |
| Debt repayment | Fuliza principal or whole `loanRepayment` amount | `ledger_totals.dart:110-112`, `ledger_role.dart:157-158` | span | KES | — | **interest never split** (PF-02) |
| Account balance (Accounts, Books) | opening + journal postings | `JournalBalances.heldAt` `domain/books/journal_balances.dart:218-219` | instant | account's own | untracked accounts | unknown opening stored as 0 (`domain/ledger/balances.dart:25-34`) |
| On hand / cash | Σ day-to-day `heldAt` − rainy day − goals | `domain/ledger/on_hand.dart:93-112`, provider `features/balances/application/balances_providers.dart:423` | start of today | KES | savings accounts | `known=false` → null (good) |
| Safe to spend | (budget − spent before today) split over days left; capped by on-hand **only when goals exist** | `domain/budget/safe_to_spend.dart:98-101`; provider `features/home/application/safe_to_spend_provider.dart:17-98` | pay cycle or month | KES | non-day-to-day categories, fees (`:227-230`) | no budget → null |
| Budget remaining (Plan) | `budget − spentBefore − spentToday` | `safe_to_spend.dart:182-183`; Plan rows `features/plan/application/plan_providers.dart:152` | month | KES | — | — |
| Debt owed (Debts, Goals) | `(balance ?? starting) − Σ linked repayments since balanceAsOf`, floored at 0 | `data/repositories/debts_repository.dart:409-418`; `domain/goals/debt_progress.dart:46` | now | per debt, not filtered | Fuliza (on M-Pesa instead) | debts exist only if created manually (PF-04) |
| Net worth (Goals) | Σ `heldAt` (account currency = KES) + lent − debts owed | `domain/goals/net_worth.dart:26-60`; provider `features/goals/application/goals_overview_provider.dart:68-88` | now / month start | KES only (`net_worth.dart:39`) | non-KES accounts dropped | unknown openings counted as 0 (PF-06) |
| What you own and owe (Accounts) | wallet + saved + invested − owed (+SACCOs) | `domain/accounts/own_and_owe.dart:46-76` | now | per currency | other-currency SACCOs | — |
| Cash flow forecast (Home) | anchored balance − pace × days − scheduled plan lines | `domain/forecast/cash_flow_forecast.dart`, `features/home/application/cash_flow_forecast_provider.dart` | to next payday | KES | scheduled categories excluded from pace | unanchored → no runway (good) |
| Financial health (Home) | ratios of income, spending+fees, debt payments, savings | `domain/health/health_inputs.dart:93-151` | month | KES | — | income 0 → ratios degenerate |
| Insights trend / charts | `LedgerTotals` per month | `domain/insights/insights_summary.dart:47-71`, `spending_charts.dart` | calendar month | KES | — | — |

## 2. Findings

| ID | Sev | Status | Title |
|---|---|---|---|
| PF-01 | High | Fixed (claude/phase2-money) | Loan proceeds counted as income when uncategorised / bank-credited |
| PF-02 | High | Fixed (claude/phase2-money) | Loan interest is never an expense and reduces the debt as if principal |
| PF-03 | Medium | Fixed (claude/phase2-money) | No "loan received" or "interest paid" category; only "Loan repayment" is debt-typed |
| PF-04 | High | Architectural risk | Debts are a manual register disconnected from loan inflows; net worth double-counts cash from an unregistered loan |
| PF-05 | High | Fix in progress (claude/money-correctness) | Safe-to-spend not capped by cash when there are no goals |
| PF-06 | Medium | Verified defect | Unknown opening balance treated as 0 in net worth and balances |
| PF-07 | Medium | Verified defect | Net worth silently drops non-KES accounts |
| PF-08 | Medium | Fix in progress (claude/money-correctness) | Fees excluded from safe-to-spend |
| PF-09 | Medium | Fixed for P2P (claude/phase2-money) | Unnamed P2P money in counted as money in; unlinked loans as income/spending |
| PF-10 | Medium | Partly confirmed | Two computation paths (journal vs role) can disagree |
| PF-11 | Low | Verified defect | Debt balance floors at 0 and loses overpayment/interest information |
| PF-12 | Low | Architectural risk | Safe-to-spend on-hand read uses `ref.read`, not `watch` |
| PF-13 | Low | Usability observation | Debt owed not filtered by currency |
| PF-14 | Medium | Fixed (claude/phase2-money) | Net worth "change this month" counts opening balances of accounts opened this month as a gain |

### PF-01 Loan proceeds counted as income
- **Refs:** `lib/src/domain/ledger/ledger_role.dart:183-197` (inflow with `categoryType == null` and kind ≠ `received` → `income`); `:184-188` (P2P received, no payee → awaitingPayee, still "money in").
- **Existing:** a bank-credited loan disbursement (kind `bank`, no category — how KCB/Equity SMS arrive) is income; an M-Pesa B2C loan (kind `received`) is "money in".
- **Expected:** borrowing; never income or money in.
- **Root cause:** classification defaults unknown inflows to income; there is no loan-disbursement signal from the parser.
- **Impact:** Golden: income 115,000 instead of 100,000; net income +15,000; health ratios and tax base inflated.
- **Repro:** golden test `a loan credited by the bank is not income` (skip `PF-01`).
- **Fix:** default uncategorised non-salary inflows to `awaitingPayee` (neutral) rather than income; parse lender disbursement messages to `borrowing`; auto-suggest linking to a Debt.
- **Migration:** reclassification changes historic income; closed-month snapshots (`MonthSnapshot`) keep old values — show a "recomputed" note.
- **Status:** Fixed (claude/phase2-money). In Personal, any inflow with no category is `awaitingPayee` (neutral, listed for review) until filed; salary payday detection unchanged (`isUnfiledIncome`); business spaces unchanged. Lender-message parsing and Debt auto-link not done. Golden PF-01 assertion unskipped.

### PF-02 Interest not an expense; reduces debt as principal
- **Refs:** `ledger_role.dart:157-158` (`loanRepayment` → `debtRepayment`, whole amount); `ledger_totals.dart:110-112` (`fuliza.principalOf` only splits Fuliza); `data/repositories/debts_repository.dart:414-417` (every linked repayment reduces owed); `default_categories.dart:130` (`interest` is income-type only).
- **Existing (golden):** expenses 25,000 (expected 25,500); debt 9,500 (expected 10,000); net worth 85,000 (expected 84,500); net income 75,000 (expected 74,500). Net-worth change this month 75,000 vs true 74,500.
- **Root cause:** no interest component on loan repayments; debt balance is `starting − Σ payments`, not an amortisation.
- **Fix:** add `interestPartMinor` (mirroring `loanPartMinor`) on transactions; role split: principal → debtRepayment, interest → expense (category "Loan interest", expense type) and fee for Fuliza. Debt owed = starting − Σ principal parts; or reconcile to lender-reported balance (`confirmBalance`). Default split from `annualRateBasisPoints` (`domain/debts/debt.dart:72`) when the message lacks it.
- **Regression test:** golden assertions skipped with `PF-02` (expenses, net income, Home out, Plan spent, debt, net worth, NW change).
- **Migration:** new nullable column; backfill none (unknown interest stays 0 and is flagged "interest not known").
- **Implementation status:** Fixed (claude/phase2-money), data and logic: `transactions.interest_part_minor` (v65), `interestOf`, journal posts interest to Loan interest, debt owed and `repaidBetween` subtract principal only, category totals split interest out. Null = all principal. Entry UI not built (needs mockup). Golden PF-02 assertions unskipped.

### PF-03 Missing loan categories
- **Refs:** `lib/src/domain/categories/default_categories.dart:115-116,130,153`.
- The only debt-typed categories are "Loan repayment" and "Fuliza repayment"; to mark a loan *received* the user must pick "Loan repayment" (golden test does this). Interest paid has no expense category.
- **Fix:** add `loan_received` (debt) and `loan_interest` (expense) seeds; categoriser labels in pesaclarity-ml must change together.
- **Implementation status:** Fixed (claude/phase2-money): seeded beside `defaultCategories` (v65), so the on-device categoriser's labels are unchanged; pesaclarity-ml follow-up to add them as labels.

### PF-04 Debts disconnected from loan inflows
- **Refs:** `features/goals/application/goals_overview_provider.dart:55-88`; `domain/goals/net_worth.dart:72-95` (`borrowedInto` only adjusts month-start).
- **Existing:** a loan received but never registered under Debts raises account balances (assets) with no liability: net worth overstated by the full loan (golden without the debt row: 99,500 vs 84,500).
- **Fix:** when an entry's role is `borrowing` and no debt is linked, show an "Unregistered loan" liability equal to Σ unlinked borrowing − Σ unlinked repayment principal, and prompt to create the Debt.

### PF-05 Safe-to-spend cash cap only with goals — Fix in progress (claude/money-correctness)
- `lib/src/domain/budget/safe_to_spend.dart:98-101`: `left = onHand` only when `goalsKeptMinor > 0`. Budget 30,000, spent 0, on hand 2,000, no goals → offers ~1,000/day although 2,000 is all there is. `nothingOnHand` (`:161`) only stops it at ≤0.

### PF-06 Unknown opening = 0
- `domain/ledger/balances.dart:25-34` stores 0 with `BalanceSource.unknown`; `NetWorth.at` (`net_worth.dart:40-49`) and `totalHeldAt` (`journal_balances.dart:230-235`) never check `openingKnown`, whereas On hand returns null (`safe_to_spend_provider.dart:96`). A KCB account with unknown opening and 30,000 out → net worth −30,000 too low. **Fix:** NetWorth returns `known=false` / shows "incomplete" and lists the accounts.

### PF-07 Net worth drops non-KES
- `net_worth.dart:39,43-49` filters `a.currency == currency`. A USD 1,000 account contributes 0. **Fix:** convert with the journal's converter at the reporting date and label the rate; or show per-currency lines. Same on `own_and_owe.dart:57`.

### PF-08 Fees not in safe-to-spend — Fix in progress (claude/money-correctness)
- `safe_to_spend.dart:227-230` `dayToDaySpendOf` = `spendingOf` only; fees reduce cash but not the budget used.

### PF-09 P2P money in / unlinked loans — Fixed for P2P (claude/phase2-money)
- `ledger_role.dart:81-91,184-188`.
- **Implementation status:** entries carry `inPersonalSpace`, derived from the database's recorded space kind (no per-row column; v66 records Personal explicitly where unset and reposts the journal). In Personal, P2P money in with no category is `awaitingPayee` even when the payee is named; business spaces unchanged. Unlinked loans: no robust link signal, left as is.

### PF-10 Journal vs role paths
- `ledger_totals.dart:72-97` (posted parts) vs `:98-134` (role). `partsOf` returns null for unposted entries (`journal_balances.dart:145-150`), so they fall back to the role path; a posted entry that posted nothing counts as zero. The two rule sets are maintained separately (e.g. Fuliza fees: journal at charge time vs `fuliza.feeOf` at repayment), so a period total can differ depending on whether the journal was passed (Home/Activity pass it; `InsightsSummary` in the golden test and `SafeToSpend` do not). Golden data agrees on both paths. Needs the cross-path invariant test (in-flight PR adds one).

### PF-11 Debt floors at 0
- `debts_repository.dart:417` `owed = base > repaid ? base - repaid : 0`. Overpayment (or interest included, PF-02) hides that payments exceeded principal. Show "paid more than recorded – confirm balance".

### PF-12 Stale read in safe-to-spend
- `safe_to_spend_provider.dart:71,84,91` use `ref.read` for accounts, rainy-day fund and journal. The provider rebuilds on `ledgerChangesProvider` but not when the rainy-day fund or account settings (countsOnHand) change without a ledger change. **Fix:** `ref.watch`.

### PF-13 Debt currency
- `DebtProgress.remainingMinor` (`debt_progress.dart:46-47`) sums all debts regardless of `Debts.currency`, then `NetWorth` subtracts it from KES assets. A USD debt is subtracted as KES minor units.

### PF-14 Opening balances counted as this month's net-worth gain
- **Refs:** `lib/src/domain/goals/net_worth.dart:38-49,53-58`; `JournalBalances._debits` reads postings strictly *before* `at` (`journal_balances.dart:158-176`).
- **Existing:** an account whose `openingDate` is at or after the month start contributes 0 to `startOfMonthMinor`, so its opening balance shows as growth. Golden: opening M-Pesa 10,000 dated 1 Nov 00:00 EAT; change this month = 85,000 (true Δ = 74,500 after PF-02, i.e. net income).
- **Root cause:** month-start value uses balances at `monthStart` without treating an opening balance as pre-existing wealth.
- **Fix:** for accounts opened during the month, use `O(a)` as their month-start value (opening is a balance discovery, not income); same for debts registered this month (`startingBalanceMinor`).
- **Test:** golden `net worth change this month is net income` (skip `PF-02, PF-14`).
- **Implementation status:** Fixed (claude/phase2-money): accounts opened at/after month start count their opening balance at month start. Debts registered this month not changed (already handled by `borrowedInto`). Golden assertion unskipped.

### Checks with no defect found
- Own transfer pairing (golden: both sides `ownTransfer`, counted once by outflow half, `ledger_totals.dart:115-120`).
- Duplicate SMS + statement and re-ingest: covered by `test/money_audit/month_totals_test.dart` (pass on dev).
- Reversals / refunds net against spending (`ledger_role.dart:224-236`).
- Fuliza fee once (`month_totals_test.dart` Fuliza case).
- Cash-out at agent is own transfer (`ledger_role.dart:168-171`).
- Savings into own account = saving, not consumption (`ledger_role.dart:244-256`).

## 3. Not covered / unverified
- Credit cards: no card liability account found in `BookAccount`; card spend treated as account outflow. Unverified hypothesis that card statements double count with M-Pesa paybill to card — needs a fixture.
- Multi-currency transfers (`cross_currency_transfers.dart`) not re-audited here.
- Business/personal boundary: see audit 03 (betweenSpaces role, decision 0027).

## 4. Golden scenario results
`test/money_audit/golden_scenario_test.dart` — opening M-Pesa 10,000; salary 100,000; own transfer 30,000; rent 20,000; groceries 5,000; loan 15,000 (categorised Loan repayment); repayments 5,000 + 500 linked to the debt.

| Figure | Expected | App | Result |
|---|---|---|---|
| M-Pesa | 64,500 | 64,500 | pass |
| Bank | 30,000 | 30,000 | pass |
| Cash | 94,500 | 94,500 | pass |
| Income | 100,000 | 100,000 | pass |
| Expenses | 25,500 | 25,500 | pass (fixed) |
| Debt | 10,000 | 10,000 | pass (fixed) |
| Net worth | 84,500 | 84,500 | pass (fixed) |
| Net income | 74,500 | 74,500 | pass (fixed) |
| Loan as bank credit not income | 100,000 | 100,000 | pass (fixed) |
| Net worth change this month | 74,500 | 74,500 | pass (fixed) |
| Home money in / out | 100,000 / 25,500 | 100,000 / 25,500 | pass |
| Plan Σ category actual | 25,500 | 25,500 | pass (fixed) |
