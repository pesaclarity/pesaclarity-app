# 08 — Canonical financial formulas (Personal Space)

All amounts in minor units of the reporting currency (KES unless stated). Period `[from, to)` in Africa/Nairobi local dates converted to instants (`YearMonth.startInstant`). "Role" means `roleOf` (`lib/src/domain/ledger/ledger_role.dart:132`). Findings referenced are in `02-personal-finance-audit.md`.

## 1. Building blocks

| Term | Canonical definition |
|---|---|
| Opening balance `O(a)` | Balance of account `a` at `openingDate`, with a source (`bankReported`, `userSet`, `statementImported`, `unknown`). `unknown` is **not 0**: every aggregate that includes `a` is marked incomplete. |
| Balance `B(a,t)` | `O(a) + Σ postings to money(a) before t − Fuliza owed(a,t)` (`journal_balances.dart:218`). |
| Principal / interest | Every loan repayment `r` = `principal(r) + interest(r) + fees(r)`. Unknown split → `interest = 0`, flagged "split unknown". |
| Unregistered loan | Σ borrowing inflows not linked to a Debt − Σ principal repaid on them. |

## 2. Metrics — current vs proposed

| Metric | Current formula (file) | Proposed canonical formula | Change |
|---|---|---|---|
| **Closing cash** | `OnHand.accountsMinor` = Σ `heldAt` over non-savings accounts (`domain/ledger/on_hand.dart:93`); null if any opening unknown | `Σ_{a ∈ liquid} B(a, end)`; liquid = M-Pesa, bank current, cash, wallet; Fuliza owed taken off; incomplete if any `O(a)` unknown | none for cash; same "incomplete" rule must apply to net worth (PF-06) |
| **Income** | Σ income role + journal parts (`ledger_totals.dart:72-131`); uncategorised inflow = income (`ledger_role.dart:196`) | Σ inflows whose role is `income` (salary, business, gifts, interest earned) − outgoing reversals of income. Uncategorised non-P2P inflow → `awaitingPayee` (neutral), never income. Loan proceeds → `borrowing`. | PF-01, PF-09 |
| **Expenses** | spending + fees (`InOut.of`, `domain/home/home_period.dart`) | `spending (net of refunds) + fees + interest paid + tax` (tax shown separately but included in total outflow-to-others). Excludes principal, savings, own transfers, lending. | add interest (PF-02) |
| **Net income** | not a single metric; Home shows `moneyIn − (spending+fees)` (`InOut.differenceMinor`) | `income − expenses`. Golden: 100,000 − 25,500 = 74,500. Must equal Δ net worth for the period when there are no valuation changes, no unknown openings and no gifts of assets. | new invariant |
| **Outstanding debt** | `(balance ?? starting) − Σ linked repayments`, floored at 0 (`debts_repository.dart:409-418`) | `Σ_debts (starting or confirmed balance at asOf) − Σ principal(r) since asOf + Σ accrued interest not yet paid (if known)` + Fuliza owed + unregistered loans; per currency. Overpayment surfaced, not floored. | PF-02, PF-04, PF-11, PF-13 |
| **Net worth** | Σ `heldAt` (KES accounts only) + lent outstanding − debts owed (`domain/goals/net_worth.dart:26-60`) | `Σ_{all accounts} FX(B(a,t)) + lent outstanding − outstanding debt`; `FX` at the reporting date with the rate shown; `incomplete=true` when any opening is unknown or a rate is missing. Golden: 94,500 − 10,000 = 84,500. | PF-06, PF-07, PF-04 |
| **Budget remaining** | `budget − spentBeforeToday − spentToday` over day-to-day categories (`domain/budget/safe_to_spend.dart:182`) | `Σ planned(c) − Σ spendingOf(c)` per category for the plan period; day-to-day budget remaining additionally includes fees paid from day-to-day accounts. | PF-08 (in progress) |
| **Available liquidity** | not defined; closest is `OnHand.totalMinor` = accounts − rainy day − goals aside (`on_hand.dart:112`) | `closing cash − rainy-day fund − goals kept aside − held for other spaces − committed bills due before next income (unpaid)`. Never adds Fuliza limit or overdraft headroom (shown separately as "borrowing available"). | new |
| **Safe to spend** | `(budget − spentBefore) / days` weighted; capped by on-hand only with goals (`safe_to_spend.dart:98-101`) | see §3 | PF-05 (in progress) |
| **Cash flow forecast** | anchored balance − pace − scheduled lines (`domain/forecast/cash_flow_forecast.dart`) | `B(liquid, today) + expected income − scheduled bills − pace × days`, every projected item flagged `projected`; never summed into actuals. | label only |
| **Savings rate (Health)** | `saved / income` (`domain/health/health_inputs.dart:142-149`) | `(saving + principal repaid) / income`; principal is balance-sheet improvement, not consumption. | proposal |

## 3. Liquidity-aware safe-to-spend

Two numbers, never merged:

1. **Available today** (hard cap — money that exists):
   ```
   available = max(0, closing cash at start of today
                      − rainy-day fund − goals kept aside − held for other spaces
                      − bills due before next income not yet paid
                      − today's spending and fees so far)
   ```
2. **Projected capacity** (budget pacing — what the plan allows):
   ```
   budgetLeft  = dayToDayBudget(period) − (day-to-day spending + fees before today)
   perDay      = budgetLeft weighted over days left (weekend weight)
   ```
3. **Safe to spend today** = `min(perDay(today) − spentToday, available)`; and for the rest of the period `min(budgetLeft, available + expected income before period end − scheduled bills)` labelled "projected".

Rules: unknown opening on any liquid account → available = unknown (show "set balance"), never 0 or budget-only. Fuliza limit is not liquidity. Expected income never enters "available today". Current code applies the cap only when `goalsKeptMinor > 0` (`safe_to_spend.dart:99`) and excludes fees (`:227`); fix in progress on `claude/money-correctness`.

## 4. Invariants (test with `test/money_audit/golden_scenario_test.dart`)

1. `Σ B(a, end) − Σ B(a, start) = income − expenses + borrowing − principal repaid − saving-to-external − lending out + lending repaid` (own transfers cancel).
2. `Δ net worth = net income` when no unknown openings / FX revaluation.
3. Home money in = Activity money in = Insights month income + awaiting payee, same period and currency.
4. Plan Σ category actual = Insights spending for the same month.
5. Debt owed + principal repaid = starting balance (per debt, before confirmations).
