# L1 — Personal-side financial data lineage

> Area file for [doc 20](../20-database-architecture-and-lineage.md). The merged finding ID (DB-n) is shown next to each finding. Line numbers are at `be142a4`: commits `482cb84` and `be142a4` landed after this review and moved lines in `transactions_repository.dart` and `message_twins_store.dart`. Tests re-run at `be142a4` give the same results as recorded here.

Reviewer L1. Branch `ledger-phase-1`, 2026-12-20. Nothing under `lib/`, `test/`, `docs/` or `tool/` was changed. Synthetic data only. Defects already in `docs/audit/19-financial-integrity-audit.md` are cited by their ID (A1–E13) and not reported again.

Scope: Home (On hand, Safe to spend, Until next money, week by week, money in/out, health, forecast, bills), Activity, Balances, Insights (summary, charts, findings, breakdown, look back, priorities/financial costs, leakage, patterns/on repeat, tags), Plan (actuals, left, bills, plan payments, alerts), Goals and net worth, Debts, Lending, Savings and the M-Pesa family, Your year / Wrapped, Financial health, Ask, budget-alert and daily-amount notifications.

## 0. Results summary

| | Count |
|---|---|
| Test files added | 8 (`test_audit/lin_personal_*_test.dart`) |
| Tests | 22: **18 fail by design** (each asserts the correct behaviour), 4 controls pass |
| Confirmed inconsistencies (test-backed) | 9 (L1-1 … L1-9) |
| Confirmed by code path, no test | 7 (L1-10 … L1-16) |
| Hypotheses | 9 (L1-H1 … L1-H9) |
| `flutter analyze --no-pub --fatal-infos --fatal-warnings test_audit/lin_personal_*` | No issues found |

Run with `flutter test --no-pub test_audit/lin_personal_*` → `+4 -18`.

### Basis legend (used in the matrix)

- **J** (journal path): `LedgerTotals`/`InOut`/`MonthReview`/`spendingPartsOf` given `JournalBalances` from `readJournal(ref)` (`journal_repository.dart:1441`). Figures come from `JournalBalances.partsOf` postings (`journal_balances.dart:145`). Entries the journal has not posted, and split parts, fall back to the role path inside the same call (`journal_balances.dart:147`).
- **JB** (journal balances): `heldAt`/`walletAt`/`fulizaOwedAt`/`totalHeldAt` (`journal_balances.dart:199-234`). Affected by Track Fuliza (`withFuliza`).
- **R** (role path): `roleOf`/`spendingOf`/`incomeOf`/`feeOf` + `FulizaLedger` (`ledger_role.dart`, `fuliza.dart`), no journal.
- **LL** (ledger level): `ledgerInOf`/`ledgerOutOf` (`ledger_role.dart:108-125`): every inflow or outflow, whatever its label.
- **Reg** (register): a domain table's own arithmetic: debts register (`debts_repository.dart:310-335`), lending register, savings readings settlement (`savings_account.dart:176-260`), plan payments, settings JSON (rainy day fund, kept aside).
- **Msg** (message only): Fuliza figures from messages (`FulizaTracker`, `WalletWalk`, `FulizaDebt`).

Reconciliation status: **no personal-side metric takes reconciliation status into account.** None of them excludes or flags inferred postings, open gaps (Not yet sorted) or unknown openings. The exceptions are `OnHand.known` and `Safe to spend`, which return null on an unanchored account. Not yet sorted is shown as its own Home card only.

---

## 1. Page → metric → source lineage matrix

Paths are relative to `lib/src/`. "Txn" means the `transactions` table. Most providers also read `payees`, `categories`, `accounts`, `transaction_parts` (split parts via `categoryEntries`), `debts` (family-loan flag) and `quick_records`/`lent_loans`/`loan_payments` (customer-paid column) through `TransactionsRepository.ledgerEntries` (`data/repositories/transactions_repository.dart:461-582`). The journal adds `journal_entries`, `postings` and `journal_dirty` (`readJournal` → `JournalRepository.read`, which syncs first).

### Home

| Screen / widget | Metric | Provider(s) | Domain calc | Repository | Tables (beyond the usual) | Basis | Scope (space · period · currency · account) | Recon status |
|---|---|---|---|---|---|---|---|---|
| Home money block (`features/home/presentation/…`) | Money in | `homePeriodViewProvider(period)` / `homeSincePaydayViewProvider` (`home/application/home_period_providers.dart:19,25`) | `InOut.of` → `LedgerTotals.moneyInMinor` (`domain/home/home_period.dart:65`, `ledger/ledger_totals.dart:147`) | `ledgerEntries` + `handPaymentInterest` (`transactions_repository.dart:1106`) | loan_payments (hand interest) | R (`moneyInOf`: income + awaiting payee) | open space · week/month/since payday (`payday`) · base currency only · all accounts | none |
| Home money block | Money out (spending + fees) | same | `InOut.outMinor` = `spending + fees` | same | same | J (hand-payment interest as synthetic entries, R) | same | none |
| Home day rows | Day in/out | same | `InOut.of(onDays, day)` (`home_period.dart:161`) | same | same | J | the day; Fuliza rows hidden when not tracked but still counted | none |
| On hand tile | On hand | `onHandProvider` (`balances/application/balances_providers.dart:434`) | `OnHand.at` (`domain/ledger/on_hand.dart:27`) | `readLedgerHistory`, `readJournal` | app_settings (rainy day fund, kept aside), goals | JB + transit walk (`waitingForBank`) + today's corrections | open space · start of today · **no currency filter (E3)** · non-savings, tracked accounts | `known` only |
| Safe to spend | Daily limit, left | `safeToSpendTodayProvider` (`home/application/safe_to_spend_provider.dart:17`), `homeSafeProvider` (`home_safe_provider.dart:33`) | `SafeToSpend.calculate` (`domain/budget/safe_to_spend.dart:51`), `dayToDaySpendOf` (`:232`) | `planRepository.dayToDayBudgetMinor`, `categoryEntries` | recurring, budget_items, budget_parts | R for spending (E9); budget from Reg | calendar month or pay cycle · base · day-to-day categories | none |
| Safe to spend | On hand cap input | `_onHand` (`safe_to_spend_provider.dart:65-98`) | `OnHand.at` − `notOwnMinorAt` | `readLedgerHistory`, `readJournal`, **`ref.read(rainyDayFundProvider)`** | app_settings | JB | **includes untracked accounts** (E13) · start of today | `known` → null |
| Until next money | Daily amount, bills, protected | `untilNextMoneyProvider` (`income/application/income_providers.dart:336`), `planHistoryProvider` (`:295`) | `UntilNextMoney.calculate`, `OnHand.at` with `categoryEntries` | plan, plan_payments (`markedPaidMinor`), app_settings (my plan, pin, fund) | recurring, budget_items, plan_payments | JB (On hand) + R (pace) + Reg (bills) | today → next money · base · day-to-day accounts, **no `notOwn`** (E13) | `known` |
| Week by week | Weekly in/out, usual | `weekByWeekProvider` (`income_providers.dart:140`) | `WeekByWeek.of` → `LedgerTotals.of` (`domain/income/week_by_week.dart:137`) | `categoryEntries(dayToDayOnly)` | — | J | 8 weeks · base · **day-to-day accounts only** (savings interest excluded) | none |
| Cash flow forecast / "money tight" | Projected balance | `cashFlowForecastProvider` (`home/application/cash_flow_forecast_provider.dart:20`), `homeMoneyTightProvider` | `CashFlowForecast` | `readLedgerHistory`, `readJournal`, plan, plan_payments | recurring, plan_payments | JB + Reg | day-to-day accounts | none |
| Coming up (bills) | Bills due, amounts | `upcomingBillsProvider` (`home/application/upcoming_bills_provider.dart:11`) | `upcomingBills` (`domain/plan/upcoming_bills.dart`) | plan, `markedPaidMinor` | recurring, budget_items, plan_payments | Reg + R | this + next month | none |
| Financial health | Score, ratios | `healthIndexProvider` (`home/application/health_index_provider.dart:29`) | `HealthInputs.forMonth` (`domain/health/health_inputs.dart:57`) → `LedgerTotals`, `MonthReview`, `LeakageBreakdown` | `readLedgerHistory` (whole payments), `readJournal`, `markedPaidBills`, leakage | plan_payments, leakage_assessments | J + JB (savings balance via `totalWalletAt`) + Reg | **previous** month · base · tracked accounts | none |
| Over/near budget cards | Budget alerts | `budgetAlertsProvider` (`plan/application/budget_alert_providers.dart:24`) → `over/nearBudgetAlertsProvider` (`home/application/things_to_sort_provider.dart:63,73`) | `budgetAlertsIn(planView.review)` | via `planViewProvider` | plan_payments | J + Reg | this month | none |
| Goal dips | Goal shortfall | `goalDipsProvider` (`home/application/goal_dips_provider.dart:15`) | `GoalDip` | `goalsAsideProvider`, `onHandProvider` | goals, app_settings | JB | today | none |
| Not yet sorted | Unexplained count/amount | `notYetSortedProvider` (`home/application/not_yet_sorted_provider.dart:20`) | `NotYetSorted` | review items | review_items | Reg | — | is the status |
| Daily amount line (home) | Daily amount stored | `monthlyDailyAmountProvider` (`home_safe_provider.dart:63`) | — | **writes** `daily_amounts` during build (`:68`) | daily_amounts | persisted calc | today | none |

### Activity

| Widget | Metric | Provider | Domain calc | Basis | Scope | Note |
|---|---|---|---|---|---|---|
| Week card (`features/activity/presentation/activity_screen.dart:262-268`) | Week in/out | `activityEntriesProvider`, `activityJournalProvider` (`activity/application/activity_providers.dart:26,42`) | `weekInOut` → `LedgerTotals.of` (`domain/ledger/activity_feed.dart:290`) | J | week to date · base · one account if picked; **journal kept with an account filter** | Fuliza rows hidden but counted |
| Day headers | Day net | same | `dayNets` → `LedgerTotals.byDay` (`activity_feed.dart:313`) | J | filtered rows, history for Fuliza | |
| Rows | Amount, fee | `activityEntriesProvider` | `ActivityLine` | stored Txn | — | |

### Balances

| Widget | Metric | Provider | Domain calc | Basis | Scope | Note |
|---|---|---|---|---|---|---|
| Overview / account rows | Held, wallet, Fuliza owed, waiting | `balancesOverviewProvider` (`balances_providers.dart:253`) | `heldAt`/`walletAt` + `waitingMinor` (`:362`) | JB (+ walk for transit, C3) | per account, own currency | `shownMinor` = wallet for M-Pesa (`:113`) |
| Fuliza auto rows | Inferred Fuliza | `fulizaAutoProvider` (`:418`) | `WalletWalk` | Msg | | empty while hidden |
| Open differences / exceptions | Gaps | `gapExceptionProvider` (`ledger_controls_actions.dart:16`), `openGaps` | `openGaps()` (B1, B4) | J | 90-day window (B4) | |
| Balance check | matches / gap | `balance_check.dart` | walk vs report (B3) | Msg | | tolerance differs from the journal (B3) |
| Loans to check | Lender vs app | `loansToCheckProvider` (`ledger_controls_actions.dart:27`) | `loanCheck` | Reg (debts) | | |

### Insights

| Widget | Metric | Provider | Domain calc | Basis | Scope | Note |
|---|---|---|---|---|---|---|
| Month summary card | Income, spending (+fees), leakage, change vs last month, 6-month trend | `insightsSummaryProvider` (`insights/application/insights_providers.dart:88`) | `InsightsSummary.of` → `LedgerTotals` (`domain/insights/insights_summary.dart:47`) | **J, or R once any account is picked** (`_filtered`, `:71-82`) | month of filter end · base · picked accounts | L1-1 |
| Spending / money-in chart | Total, slices, daily | `spendingChartProvider` (`:155`) | `SpendingChart.forWindow` (`domain/insights/spending_charts.dart:126`); out: `spendingPartsOf` (J); **in: `incomePartsOf` = `incomeOf` (R)** (`:274`) | J/R | filter window | L1-1, L1-7 |
| Findings | Deltas vs previous | `findingsProvider` (`:186`) | `findingsFor` (`domain/insights/findings.dart`) | J/R | | L1-1 |
| Category breakdown | Subcategory spend | `categoryBreakdownProvider` (`:222`) | `CategoryBreakdown.of` | J (always, ignores account filter) | own time arg | inconsistent with the filtered card |
| Month look back | Spent, income, big payments | `monthLookBackProvider` (`:267`) | `MonthLookBack.of` (`domain/insights/month_look_back.dart`); income `incomeOf` (R, `:58`); big payments `spendingOf` (R, `:67`) | J/R mix | | L1-11 |
| Priorities / Financial costs | Basic…Luxury, Unclassified, Financial costs | `priorityBreakdownProvider` (`:289`) | `PriorityBreakdown.of` (`domain/priorities/spending_priorities.dart:94`): buckets `spendingOf` (R, `:120`), costs `LeakageBreakdown.costsMinor` (J) | mixed | | L1-1, L1-11 |
| Leakage card / review | Confirmed leakage | in `insightsSummaryProvider`; `leakageReviewProvider` (`leakage_review_providers.dart:13`) | `LeakageBreakdown` (`domain/insights/leakage.dart`, `spendingOf` R at `:122-127`) | R + J fees | | `raiseLeakage` writes during build (`insights_providers.dart:104`) |
| First insight | Income, spending, Fuliza fees since first scan | `firstInsightProvider` (`:131`) | `FirstInsight.of` → `LedgerTotals` | J | scan range | |
| Your week / On repeat / dearest weekday | Pattern sums | `patternEntriesProvider`, `yourWeekProvider`, `onRepeatProvider`, `dearestWeekdayProvider` (`patterns_providers.dart:15-79`) | `spending_patterns.dart:71,138,215` (`spendingOf`) | **R only** (no journal) | | L1-11 |
| Tag totals | Per-tag totals | `tagTotalsThisMonthProvider` (`tag_totals_provider.dart:13`) | `TagTotals` (`domain/tags/tag_totals.dart:46,101`) | J for totals, R (`_spendingOf`) for one path | this month | |
| Report (share) | All above | `reportRendererProvider` (`insights_report.dart:53`) | same | same | | |

### Plan

| Widget | Metric | Provider | Domain calc | Basis | Scope | Note |
|---|---|---|---|---|---|---|
| Budget rows | Planned, actual, left | `planViewProvider(month)` (`plan/application/plan_providers.dart:189`) | `MonthReview.of` (`domain/plan/month_plan.dart:339`), `_actualOf` (`:411`) | J + **Reg (plan_payments as actuals, `:345`)** | month · base · all accounts | L1-3; `matchWaiting` writes during build (`:206`) |
| Payees per budget | Who took the budget | `planPayeesProvider` (`:275`) | `payeeSpending` | J | | no marked-paid |
| Carry | Left last month | `planCarryProvider` (`:239`) | from planView | J + Reg | | |
| Bills calendar | Paid / due | `billsMonthProvider` (`budget_alert_providers.dart:38`) | `BillsMonth.of(review)` | J + Reg | | |
| Month close / arrears | Snapshot, arrears | `monthCloseProvider`, `carriedArrearsProvider` (`:45,63`) | `closeFinishedMonths`, `settleCarriedArrears` | J + Reg | | writes budget_snapshots/budget_items |
| Payday checklist | Proposal | `paydayProvider` (`:329`) | `PaydayChecklist.propose(MonthReview)` | J + Reg | | |
| Budget alert **notifications** | % used | `RemindersController._budgetAlerts` (`reminders/application/reminders_controller.dart:165-200`) | `MonthReview.of(plan, entries)` **without journal and without marked-paid** | R | this month to today | L1-10 |

### Goals, net worth, Debts, Lending

| Widget | Metric | Provider | Domain calc | Basis | Note |
|---|---|---|---|---|---|
| Net worth card | Value, change this month | `goalsOverviewProvider` (`goals/application/goals_overview_provider.dart:45`) | `NetWorth.at` (`domain/goals/net_worth.dart:28`) | JB (accounts incl. savings) + Reg (debts register, lending) | E4, E8, C4, D11, D12 |
| Debt progress | Remaining, repaid | same → `DebtProgress.of` (`domain/goals/debt_progress.dart`) | Reg | E12 |
| Debts list / payoff | Balance per debt, plan | `debtsOverviewProvider` (`debts/application/debts_overview_provider.dart:136`), `debtPlanProvider` | `Debt.balanceMinor` (Reg incl. interest adjustments), `PayoffPlan` | Reg | D9, D10 |
| Fuliza on Debts | Owed, this month usage, charges | `debtsOverviewProvider` (`:157-193`) | owed `journal.fulizaOwedAt` (JB), usage `FulizaTracker` (Msg, D5), due/charges `WalletWalk`/`FulizaDebt` (Msg) | JB + Msg | D5, D6, D12 |
| Lent and borrowed | Owed to you | `lendingOverviewProvider` (`lending/application/lending_providers.dart:52`) | lending register | Reg (lent_loans, loan_payments) | |

### Savings, M-Pesa family

| Widget | Metric | Provider | Domain calc | Basis | Note |
|---|---|---|---|---|---|
| Savings account screen | Balance, put in, taken out, interest, other changes | `savingsAccountsProvider`, `savingsAccountProvider` (`savings/application/savings_providers.dart:29,37`) | `SavingsAccountSummary.of` / `settleAccount` (`domain/savings/savings_account.dart:176`) | **Reg (savings_readings + savings_entries)** | L1-6, E1, E2 |
| M-Pesa family card | Wallet, saved, invested, owed, after debts, returns this month | `mpesaFamiliesProvider` (`accounts/application/mpesa_family_providers.dart:78`), `earnedIn` (`:68`) | wallet/owed JB via `balancesOverviewProvider`; saved/invested/returns Reg | JB + Reg | L1-4, L1-6 |
| Interest income on Home/Insights/tax | Interest | Txn rows written by `_settle` (`data/repositories/savings_links.dart:1221-1300`) | journal parts | J | E1 |

### Your year / Wrapped

| Widget | Metric | Provider | Domain calc | Basis | Note |
|---|---|---|---|---|---|
| Year cards | In, out, kept %, saved, monthly out, weekday out, places, people, charges, exchange, Fuliza fees, draws, no-spend days, days lasted | `yearReviewProvider(year)` (`wrapped/application/wrapped_providers.dart:91`) | `YearReview.of` → `YearFigures.of` (`domain/wrapped/year_figures.dart:49-140`) | **LL**; Fuliza fees `FulizaLedger` (R); **no currency filter** | L1-2, E10, A9, A11 |
| Business year | Profit | same, `BusinessYear.of` (`domain/wrapped/year_review.dart:111`) | R | |
| Business in | Business income | `_inBetween` (`wrapped_providers.dart:173-178`) | R `incomeOf` | |

### Ask

| Answer | Provider / source | Calc | Basis | Note |
|---|---|---|---|---|
| "How much did I spend / money out / money in" | `AppAskDataSource.entries` (`ask/application/app_ask_data_source.dart:55`) → `AskEngine._counts` (`domain/ask/engine.dart:1883-1893`) | spent: outflows with role spending, gross (no refunds, no fees); money out: every non-transfer outflow; money in: `isMoneyArrived` | R | L1-12 |
| "Fees" | `fees()` (`app_ask_data_source.dart:155-171`) | `LeakageBreakdown` with a journal read once (`ref.read`) | J | |
| Balances | `balances()` (`:123`) | JB | | |
| Safe to spend | `safeToSpend()` (`:60`) | `ref.read(safeToSpendTodayProvider)` | inherits L1-5 | |
| SLM facts (on-device model) | `features/ask/model/slm_facts.dart:125-150,246`, `slm_answer.dart:136-199` | `incomeOf`/`spendingOf` | R | L1-12 |

---

## 2. Same information, calculated differently

Each group is one concept. Every alternative path is listed with its file:line.

### 2.1 Income / money in
| Path | Where | Basis | Includes |
|---|---|---|---|
| `LedgerTotals.incomeMinor` | `ledger_totals.dart:150` (journal) / `:177` (role) | J/R | income role, journal income accounts |
| `LedgerTotals.moneyInMinor` | `ledger_totals.dart:147` via `moneyInOf` (`ledger_role.dart:90`) | R | income + awaiting payee (Home, Activity, week by week) |
| `incomeOf` | `ledger_role.dart:256`; Insights money-in chart `spending_charts.dart:277`, month look back `month_look_back.dart:58`, Ask SLM `slm_facts.dart:125`, `IncomeReclassification` `income_reclassification.dart:51`, business year `wrapped_providers.dart:176` | R | income only |
| `ledgerInOf` | `ledger_role.dart:108`; Your year `year_figures.dart:74` | LL | every inflow incl. loans, Fuliza draws, savings withdrawals, lending repaid |
| Savings interest | `savings_account.dart:253`, `mpesa_family_providers.dart:68` | Reg | typed readings |

### 2.2 Spending
| Path | Where | Basis |
|---|---|---|
| `LedgerTotals.spendingMinor` (journal) | `ledger_totals.dart:151` | J |
| `spendingOf` | `ledger_role.dart:234`; patterns `spending_patterns.dart:71,138,215`, leakage `leakage.dart:122`, priority buckets `spending_priorities.dart:120`, Safe to spend `safe_to_spend.dart:234`, tags `tag_totals.dart:56`, big payments `month_look_back.dart:67` | R |
| `ledgerOutOf` | `ledger_role.dart:119`; Your year `year_figures.dart:77` | LL (savings, principal, lending, fees) |
| Ask "spent" | `engine.dart:1887` | R gross |
| Plan actual | `month_plan.dart:411` | J + marked-paid Reg |

### 2.3 Fees and financial costs
| Path | Where | Basis |
|---|---|---|
| `posted.allFeesMinor + exchange` | `ledger_totals.dart:154` | J |
| `feeOf + FulizaLedger.feeOf` | `ledger_totals.dart:175,191`, `spending_charts.dart:252-263` | R |
| `LeakageBreakdown.costsMinor / feesMinor / fulizaMinor` | `leakage.dart:156-172`; Health `health_inputs.dart:96-108`; Ask `app_ask_data_source.dart:155` | J |
| Your year charges / Fuliza fees | `year_figures.dart:84-86` (`_feesOf` with `FulizaLedger`) | R |
| Debts Fuliza charges | `FulizaDebt.chargesIn` (`fuliza_debt.dart:284-293`), `FulizaTracker` (`fuliza_tracker.dart:38-71`) | Msg (D5, D6) |
| Safe to spend day-to-day | `dayToDaySpendOf` (`safe_to_spend.dart:232`): own fee only, no Fuliza charges | R (E9) |

### 2.4 On hand / available cash
| Path | Where | Differences |
|---|---|---|
| `onHandProvider` | `balances_providers.dart:434` | excludes untracked; `watch` fund |
| Safe to spend `_onHand` | `safe_to_spend_provider.dart:65` | includes untracked, minus `notOwn`, **`ref.read` fund** (L1-5) |
| Until next money | `income_providers.dart:388` | `categoryEntries` (split parts), no `notOwn` |
| M-Pesa family wallet | `mpesa_family_providers.dart:36` | wallet + waiting (Balances), not held |
| Balances `shownMinor` | `balances_providers.dart:113` | wallet for M-Pesa, held for others |
| Ask balances | `app_ask_data_source.dart:123` | JB |
All take Fuliza off only while shown (L1-4); none convert currencies (E3).

### 2.5 Net worth / net position
| Path | Where |
|---|---|
| Goals net worth | `net_worth.dart:28-67`: JB accounts + lending register − debts register |
| M-Pesa family "after debts" | `mpesa_family_providers.dart:49`: wallet + savings readings − Fuliza (JB) |
| Journal balance sheet | `JournalRepository.balances()` (`journal_repository.dart:877`): used only for period close |
They never agree once a debt exists in both the register and the journal (D11, D14) or interest is adjusted (L1-9).

### 2.6 Debt outstanding
| Path | Where |
|---|---|
| `Debt.balanceMinor` (register, incl. interest adjustments) | `debts_repository.dart:310-335` |
| `DebtProgress.remainingMinor` (cross-currency sum, E12) | `debt_progress.dart:47` |
| Journal `Borrowed` (no opening, D14) | `adjustment_postings.dart:99-121` |
| Fuliza owed (journal, hidden by switch) | `journal_balances.dart:207` |
| Fuliza owed (messages) | `WalletWalk` / `FulizaDebt` / `FulizaTracker` |

### 2.7 Budget actual
| Path | Where | Inputs |
|---|---|---|
| Plan | `planViewProvider` → `MonthReview.of` | categoryEntries, J, marked-paid after `matchWaiting` |
| Payday checklist | `plan_providers.dart:350-356` | marked-paid via `findMatch` without writing |
| Health | `health_inputs.dart:78` | **ledgerEntries** (whole payments, not split parts), J, marked-paid |
| Month close snapshot | `monthCloseProvider` (`plan_providers.dart:45`) | J + marked-paid |
| Budget notifications | `reminders_controller.dart:172` | **R, no marked-paid** |
| Safe to spend | `safe_to_spend.dart:84` | R, day-to-day flag, own fee |

### 2.8 Savings / interest
| Path | Where |
|---|---|
| Savings screen interest, balance | readings settlement, `savings_account.dart:176-260` |
| M-Pesa family returns this month | `earnedIn`, `mpesa_family_providers.dart:68` |
| Home/Insights/tax interest | Txn rows from `_settle`, journal income |
| Week by week | excluded (day-to-day accounts only), by definition |
| Your year | `ledgerInOf` (all savings-account inflows count) |
| Health savings balance | `journal.totalWalletAt(isSavings)` (`health_index_provider.dart:68`) |

---

## 3. Confirmed inconsistencies (test-backed)

Every test asserts the **correct** behaviour; a failure is the defect.

### L1-1 (DB-9) — Insights switches from the journal to the role path when any account is picked (High)
- **Code:** `features/insights/application/insights_providers.dart:71-82`. `_filtered` returns `(entries, await readJournal(ref))` only when `filter.accountIds == null`; otherwise `(filter.onPicked(entries), null)`. It feeds `insightsSummaryProvider` (`:96`), `spendingChartProvider` (`:161`), `findingsProvider` (`:192`), `monthLookBackProvider` (`:273`) and `priorityBreakdownProvider` (`:295`).
- **Why it is wrong:** `partsOf` is per transaction, so restricting the entries changes which postings count, not the rules. The comment "a journal posts both sides of a move" does not hold for `partsOf`: an own transfer has no income or spending parts on either side. Activity already keeps the journal under an account filter (`activity_screen.dart:260-268`), so Activity and Insights disagree for the same account.
- **Example (synthetic):** one M-Pesa wallet. On 30 Oct, a draw of 1,000 (+10); owed 1,010. On 2 Nov, a draw of 100 (+1) whose message prints 1,141 owed (30 of daily charges). On 3 Dec, 1,141 is repaid. The filter picks **the only account**, so the records are identical:

| Figure | No account picked (journal) | Every account picked (role path) |
|---|---|---|
| November fees | 31.00 | **1.00** |
| December fees | 0.00 | **30.00** |
| November Financial costs | 31.00 | **1.00** |

- **Test:** `test/features/insights/insights_account_pick_rules_test.dart`, 3 tests, **all fail** (expected 3100, actual 100; expected 0, actual 3000; expected 3100, actual 100).
- **Fix direction:** always pass the journal. Apply the account scope as a record filter (`onPicked`), and for the shared layer as `accountScope` on the query (§5).

### L1-2 (DB-24) — Your year counts at transaction level, not by the journal/Home rules (Medium)
- **Code:** `domain/wrapped/year_figures.dart:72-90` (`ledgerInOf`/`ledgerOutOf`, `ledger_role.dart:108-125`), fed by `yearReviewProvider` (`wrapped_providers.dart:91-169`). There is no journal, no currency filter (`:56`), and `FulizaLedger` fees.
- **Example:** a Personal year with a 50,000 salary, 3,000 groceries, a 20,000 bank loan (debt category), 5,000 paid into savings, and a 1,000 payment funded by a Fuliza draw (+10) repaid at 1,010.

| | Σ Home months (journal `InOut`) | Your year |
|---|---|---|
| Money in | 50,000 | **71,000** (loan and draw count as in) |
| Money out | 4,010 | **10,020** (savings, Fuliza principal, draw fee) |
| Kept % | 91 | **85** |

- **Test:** `test/features/wrapped/year_ledger_level_test.dart`: 3 fail, 1 control passes. This confirms E-H7 and extends E10.
- **Fix direction:** compute Your year as Σ of the same `periodTotals` query as Home, month by month (§5). Keep "cash moved" (ledger level) only as a separately named card if it is wanted at all.

### L1-3 (DB-18, DB-19) — Plan payments are budget actuals outside the journal; matching is by amount only (Medium)
- **Code:** `domain/plan/month_plan.dart:345` (`actuals = {...markedPaidMinor}`), `plan_providers.dart:204-212`, `plan_payments_repository.dart:189-235` (`findMatch`: same amount within ±3 days, any account, any payee, any category).
- **Example A:** rent of 32,000 marked paid from an account not in the app, with no transaction. Plan's December actual is 32,000. Insights' December spending is 0, and so are Home money out and the journal. Invariant 08 §4.4 ("Plan Σ category actual = Insights spending") is broken.
- **Example B:** the same marked-paid rent, then an unrelated 32,000 phone purchase at EXAMPLE PHONES, filed under electronics, on 2 Dec. `matchWaiting` (run inside `planViewProvider`) matches the phone to the rent. The rent actual drops from 32,000 to **0** (the bill shows unpaid again), and the person's mark is consumed by an unrelated payment.
- **Test:** `test/features/plan/plan_payments_lineage_test.dart`, 2 tests, **both fail** (expected 0 / actual 3,200,000; expected 3,200,000 / actual 0).
- **Fix direction:** treat a payment from outside the app as an **external financial event**: a journal entry against an "Outside the app" money account or a manual expense with evidence `userAsserted`. Plan, Insights and Home then all count it once. Otherwise, keep plan_payments as a *bill status* (operational) that never adds to actuals. Match only by receipt reference, or by a person-confirmed pick of amount + payee/category.

### L1-4 (widens doc 19 D12) — "Track Fuliza" changes liabilities and net position on six pages (High; D12 extended)
- **Code:** `readJournal` → `withFuliza(shown: tracked && seen)` (`journal_repository.dart:1452`) → `fulizaOwedAt` returns 0 (`journal_balances.dart:207-214`). Every JB consumer inherits this.
- **Example:** M-Pesa takes 2,000 in, pays 3,000, and Fuliza lends 1,000 (+10), so 1,010 is owed. The person switches Track Fuliza off:

| Page / provider | Tracked | Not tracked |
|---|---|---|
| Home On hand (`onHandProvider`) | −1,010 | **0** |
| Goals net worth (`goalsOverviewProvider`) | −1,010 | **0** |
| Debts Fuliza owed (`debtsOverviewProvider.fulizaDebt`) | 1,010 | **null** |
| Balances M-Pesa held (`balancesOverviewProvider`) | −1,010 | **0** |
| M-Pesa family after debts (`mpesaFamiliesProvider`) | −1,010 | **0** |
| Home money out (journal parts) | includes the 10 access fee | **still includes it** (control passes) |

  The charge stays in money out while the debt it belongs to disappears. Safe to spend (`_onHand`), Until next money (`fulizaOwedMinor`), the cash flow forecast, the Spaces balance and Ask balances read the same JB and are affected the same way (not separately tested). Health's savings figure (`totalWalletAt`) is not affected.
- **Test:** `test/features/balances/fuliza_visibility_lineage_test.dart`: 5 fail, 2 controls pass.
- **Fix direction:** `fulizaShown` becomes a presentation flag passed to widgets. `JournalBalances.withFuliza` is removed from every accounting read (§5 `includeLiabilities` is not a parameter).

### L1-5 (DB-15) — Safe to spend keeps a stale On hand after a rainy-day move (Medium)
- **Code:** `safe_to_spend_provider.dart:84` `ref.read(rainyDayFundProvider.future)`. The fund lives in `app_settings`, which is not in `ledgerTableUpdates` (`transactions_repository.dart:1531-1575`). `week_by_week_screen.dart:105,115` moves the fund and invalidates nothing. `onHandProvider` (`balances_providers.dart:451`) and `untilNextMoneyProvider` (`income_providers.dart:382`) `watch` it. `accountsRepositoryProvider` is also `ref.read` (`:71`), which is harmless because it is a repository.
- **Example:** On hand is 20,000 and a food budget of 25,000. The person puts 5,000 into the rainy day fund. Home On hand becomes 15,000; Safe to spend's `onHandMinor` stays **20,000**, so the cap allows money that is set aside. The Ask safe-to-spend answer (`app_ask_data_source.dart:61`) inherits the stale value.
- **Test:** `test/features/home/stale_reads_test.dart` test 1, **fails** (expected 1,500,000, actual 2,000,000).
- **Value change flag:** fixing it changes the Safe to spend *value* (input only, formula untouched).

### L1-6 (DB-25) — Savings interest held twice; the Savings screen and Home diverge after a reclassification (Medium)
- **Code:** the Savings screen and the M-Pesa family read the readings settlement (`savings_account.dart:253`, `mpesa_family_providers.dart:68-74`). Home, Insights and tax read the Txn row `_settle` wrote (`savings_links.dart:1263-1300`). `_settle` keeps amount and direction in step but never reads back the row's category or hidden flag, and the settlement never reads the row.
- **Example:** 30,000 is paid into Chumz. Typed balances of 30,000 (1 Nov) and 30,150 (20 Nov) give 150 of interest; both paths agree (control passes). The person files the interest row as their own move. Home and Insights November income becomes 0. The Savings screen and M-Pesa family "returns this month" still say **150**.
- **Test:** `test/data/savings_interest_lineage_audit_test.dart`: 1 fails, 1 control passes.
- **Fix direction:** one owner per fact. Readings are *observations* (immutable evidence); interest is a journal posting with evidence status (doc 19 §6.1). Savings and family figures read the posting (`flow(interestIncome, account=savingsAccount)`), never re-derive it.

### L1-7 (DB-26) — "Money in" on Insights is not Home's money in (Low/Medium)
- **Code:** `spending_charts.dart:148-149,274-283` (`incomePartsOf` = `incomeOf`, role path, no journal) and `month_look_back.dart:58`, against `LedgerTotals.moneyInMinor`, whose doc says it is what "every money in figure shows (Home, Activity, Insights…)" (`ledger_totals.dart:120-124`).
- **Example:** a 50,000 salary plus 2,000 from an unnamed sender in November. Home money in is 52,000; the Insights Money in chart shows **50,000**.
- **Test:** `test/domain/insights/money_in_matches_home_test.dart`, **fails**.
- **Fix direction:** either label the Insights flow "Income" (a defined metric), or have it read `moneyIn` from the shared query. Both are acceptable; today it is labelled as money in and uses the role path.

### L1-8 (DB-11) — Goals net worth and Debts keep the old debt after an interest adjustment (Medium)
- **Code:** `debt_interest_adjustments` is not in `ledgerTableUpdates`. `saveInterestAdjustment` (`ledger_controls_actions.dart:68-83`) invalidates only `loansToCheckProvider`.
- **Example:** a loan of 100,000; the lender says 110,000; the person adds the 10,000 adjustment. The repository balance is 110,000, while Goals net worth still subtracts **100,000** and the Debts list shows 100,000.
- **Test:** `test/features/home/stale_reads_test.dart` test 2, **fails**.

### L1-9 (DB-16) — Interest recognised on Debts and in the journal never reaches Home, Insights or Plan (Medium)
- **Code:** the interest adjustment posts `Dr loan interest / Cr Borrowed` (`adjustment_postings.dart:160-173`), but `JournalRepository.read` drops every `adjustmentSources` entry (`journal_repository.dart:858-862`; set at `adjustment_postings.dart:16-25`). Hand-payment interest (also an adjustment source) is re-added to Home and Insights as synthetic entries (`home_period_providers.dart:50`, `transactions_repository.dart:593-597`). The same kind of cost therefore takes two different routes. Fuliza daily charges are counted the day the journal posts them.
- **Example:** the 10,000 interest adjustment dated 1 Dec. The debt rises by 10,000 and the journal holds 10,000 of loan-interest spending (control passes). Home December money out is **0**.
- **Test:** `test_audit/lin_personal_loan_interest_test.dart`, **fails** (expected 1,000,000, actual 0).

---

## 4. Confirmed by code path (no test yet) and hypotheses

### Confirmed by code path
- **L1-10 (DB-22) Budget-alert notifications use different rules from the in-app alerts.** `reminders_controller.dart:172-180` builds `MonthReview.of(plan, entries)` with **no journal and no `markedPaidMinor`**, while `budgetAlertsProvider` uses `planViewProvider` (journal and marked-paid). With L1-3 example A, the in-app card treats rent as paid and the notification treats it as 0% used. With Fuliza (L1-1 data), the percentages differ by the charge timing.
- **L1-11 (DB-27) Insights mixes rules inside one screen.** Priority buckets use `spendingOf` while Financial costs use the journal (`spending_priorities.dart:105-127`), yet the class doc claims the buckets "reconcile to Insights". Patterns, On repeat and dearest weekday use the role path only (`patterns_providers.dart:15-79`, `spending_patterns.dart:71,138,215`). Month look back's income and big payments use `incomeOf`/`spendingOf` (`month_look_back.dart:58,67`). `categoryBreakdownProvider` ignores the account filter and always uses the journal (`insights_providers.dart:222-250`), unlike the card it sits under.
- **L1-12 (DB-27) Ask states money figures by its own definitions.** "Spent" is gross outflows with role spending, with no refunds and no fees (`engine.dart:1887`). Home's "money out" is spending net of refunds plus fees. Ask "money out" is every non-transfer outflow (`:1888-1891`), including savings, principal and lending. The on-device SLM facts (`slm_facts.dart:125-150,246`) use the role path. Same words, three definitions.
- **L1-13 (DB-22) Health uses whole payments; Plan uses split parts.** `health_index_provider.dart:52-56` reads `readLedgerHistory` (`ledgerEntries`) for `MonthReview`. `planViewProvider` reads `categoryEntries` (split parts). For a split payment, Health's plan-adherence attributes the whole amount to the main category.
- **L1-14 (DB-17) Providers write during build.** `planViewProvider` runs `matchWaiting()` (writes plan_payments, a watched table, `plan_providers.dart:206`). `insightsSummaryProvider` runs `raiseLeakage` (`insights_providers.dart:104`). `monthlyDailyAmountProvider` writes daily_amounts (`home_safe_provider.dart:68`). `carriedArrearsProvider` writes budget items. Reading a page changes financial state: Plan's own read consumes a marked payment (L1-3 B) and bumps the journal generation for every other page.
- **L1-15 (DB-12) `refreshPlan` misses consumers.** It invalidates `planView`, `payday`, `safeToSpendToday` and `cashFlowForecast` (`plan_providers.dart:374-389`), but not `untilNextMoneyProvider`/`planHistoryProvider`, `healthIndexProvider` or `upcomingBillsProvider`. It matters for `budget_moves`, `budget_parts`, `budget_rollovers` and `budget_archives`, which are not in `ledgerTableUpdates`.
- **L1-16 (widens D12) Inside the journal, `fulizaShown` defaults to true outside `readJournal`.** Ask fees (`app_ask_data_source.dart:166`), period close (`ledger_controls_actions.dart:88`) and `JournalBalances.ofRecords` read without the switch, so the same space reports Fuliza owed on some paths and not on others.

### Ledger invalidation coverage (personal-relevant)
`ledgerTableUpdates` (`transactions_repository.dart:1531-1575`) drives `ledgerChangesProvider` and the journal generation. Personal-relevant tables **not** in it:

| Table / store | Consumers left stale | Mitigation today |
|---|---|---|
| `app_settings` (rainy day fund, kept aside, Track Fuliza, payday rule, my plan, make-it-last pin) | `safeToSpendTodayProvider` (fund via `ref.read`, L1-5) | Notifier state is watched elsewhere |
| `debt_interest_adjustments` | goals net worth, debts overview, debt plan (L1-8) | none |
| `goals` | `goalsOverviewProvider.goals`, `goalsAsideProvider` | `refreshGoals` by hand |
| `budget_moves`, `budget_parts`, `budget_rollovers`, `budget_archives`, `budget_revisions`, `budget_snapshots` | until next money, health, upcoming bills (L1-15) | `refreshPlan` partially |
| `account_rates` | interest estimates | stream provider |
| `leakage_assessments` | insights summary leakage, health | `ledgerChanges` re-run on the next txn only |
| `spending_priorities` | priority breakdown | own stream (`priorityRulesChangesProvider`) |
| `reconciliation_exceptions`, `period_closes` | balance exceptions, closed periods | manual invalidate |
| `rate_snapshots`, `fx_snapshots`, `preferred_fx_rates` | converted figures | `currencyConverterProvider` key |
| `split_rules`, `daily_amounts`, `subscriptions` | subscriptions overview, bills calendar | partial |

Providers that read money inputs with `ref.read`: `safeToSpendTodayProvider` (`rainyDayFundProvider`); Ask data source (by design one-shot, but it returns cached `safeToSpendTodayProvider`); `RemindersController` (one-shot; it invalidates `safeToSpendTodayProvider` first, `reminders_controller.dart:284`).

### Hypotheses (not confirmed)
- **L1-H1** The marked-paid month is the *due* month (`inMonth` by `dueOn`, `plan_payments_repository.dart:174-183`). A December bill paid on 28 Nov counts in December's Plan; its transaction, if matched, counts in November. To confirm: due 1 Dec, paid 28 Nov, with an SMS on 28 Nov; compare Plan November and December.
- **L1-H2** `OnHand.at` uses held at the start of today but Fuliza owed at the end of today (`on_hand.dart:56-64`), so a draw made today is in `fulizaOwedMinor` but not in `totalMinor`. To confirm: a draw at 10:00 today, compare `onHand.totalMinor + owed` against the wallet.
- **L1-H3** Home includes hand-payment interest only when no tag, account or day-to-day filter is set (`transactions_repository.dart:595`). Week by week (day-to-day only) therefore never shows it, while Home's month does.
- **L1-H4** The split-payment part held for another space (`awayHeldForAccountId`) counts differently between Home (`ledgerEntries`, whole payment via the journal) and Insights (`categoryEntries`, parts via the role path).
- **L1-H5** `goalsOverviewProvider` excludes untracked accounts, as does `onHandProvider`, while Safe to spend includes them (E13). Net worth and Safe to spend can then disagree on the same wallet's money.
- **L1-H6** Your year sums all currencies' minor units without conversion when an entry has no rate (`year_figures.dart:56`), so a USD 100 entry becomes "KES 100".
- **L1-H7** M-Pesa family "after debts" counts savings readings, while net worth counts journal savings balances. A reading not yet settled (or settled with a correction) makes them differ.
- **L1-H8** `matchWaiting` writes inside `planViewProvider` and so triggers `ledgerChanges`, which rebuilds `planViewProvider`, which can loop once per match and re-read the journal for every listener.
- **L1-H9** `debtsOverviewProvider` reports `fuliza` usage from `FulizaTracker` (messages) and owed from the journal. When an automatic repayment has no message (D5), the screen shows owed 0 with usage "still owed".

---

## 5. Proposed shared financial query layer (personal scope)

**Principle:** one query object, `FinancialScope`, and one service, `LedgerQueries`, built on `JournalBalances` (no parallel engine). Every metric names its parameters. Filters narrow the *records*; the basis and rules are parameters with defaults that pages never override silently.

```dart
class FinancialScope {
  final String spaceId;              // the open space; never cross-space
  final DateRange period;            // [from, to) instants, Nairobi days
  final String currency;             // reporting currency; others converted at a dated rate or listed as unconverted
  final AccountScope accounts;       // all | tracked | dayToDay | savings | ids{...}; filters records, never rules
  final Basis basis;                 // journal (default) | cashMoved (explicitly named, e.g. "cash in/out")
  final ReconFilter recon;           // all (default) | excludeInferred | onlyVerified; always returns openGaps alongside
  final DateTime asOf;               // snapshot instant
  final int generation;              // journal generation the figures were read at
}
```

Each result carries `incomplete` reasons (unknown opening, unconverted currency, open gaps in scope, inferred postings counted) and the `generation`, so two pages can prove they used the same snapshot.

| Metric | Authoritative query | Parameters | Closest existing function | Call sites that switch |
|---|---|---|---|---|
| **Income** | `periodTotals(scope).incomeMinor` = Σ income-account flows of postings in period | space, period, currency, accounts (record filter), basis=journal, recon | `LedgerTotals.of(journal:)` (`ledger_totals.dart:45`) | Insights summary/chart/look back (drop `_filtered`'s null journal, L1-1), money-in chart (L1-7), Your year (L1-2), Ask SLM, `IncomeReclassification`, Health |
| **Money in** (income + awaiting payee) | `periodTotals(scope).moneyInMinor` | same | `LedgerTotals.moneyInMinor` | Home, Activity, week by week (unchanged), Insights money-in (if kept as "money in"), Ask |
| **Spending** | `periodTotals(scope).spendingMinor` (journal spending accounts) | same | `LedgerTotals` / `spendingPartsOf(journal:)` | patterns, leakage, priority buckets (L1-11), tags, big payments, Ask "spent", Your year |
| **Charges / fees** | `periodTotals(scope).feesMinor` + `.fulizaChargesMinor` (journal `fees`, `fulizaCharges` accounts) | same | `PostedParts.allFeesMinor`, `LeakageBreakdown.costsMinor` | Your year charges/Fuliza fees, Debts Fuliza charges (`FulizaDebt.chargesIn`, `FulizaTracker`), Safe to spend fee input (owner decision, E9) |
| **Interest cost** | flow of `loanInterest` + adjustment entries **included** | same | none; `read()` drops adjustments (L1-9) | Home, Insights, Plan, Health |
| **Cash / wallet** | `balanceAt(scope.asOf, account)` = `walletAt` | asOf, account, currency | `JournalBalances.walletAt` | Balances, M-Pesa family wallet, Ask |
| **Transit** | `pendingSettlement(scope)` (list) | asOf, accounts | `waitingForBank` (walk, C3) | On hand breakdown, net worth (C4) |
| **Available** (On hand) | `available(scope)` = Σ wallet(dayToDay) − Fuliza owed − rainy day − goals kept − held for other spaces − pending in; per currency, converted or incomplete | asOf=start of today, accounts=dayToDay∩tracked, currency | `OnHand.at` | `onHandProvider`, Safe to spend `_onHand`, Until next money, goal dips. **One provider, all `watch`.** |
| **Savings / investments** | `balanceAt(savings accounts)` + `flow(interestIncome, account)` | asOf, period, accounts=savings | `totalWalletAt(isSavings)` | Savings screen balance & interest (L1-6), family saved/returns, Health savings |
| **Outstanding debt** | `liabilities(scope)` = Fuliza owed (always) + Σ `Borrowed(debtId)` with register as sub-ledger; per currency | asOf, currency | `fulizaOwedAt` (minus `withFuliza`), debts register | Goals debt progress, net worth, Debts, family "after debts" |
| **Net worth** | `netPosition(scope)` = Σ assets (money, savings, owed to you, transit) − Σ liabilities, converted or incomplete | asOf, currency | `JournalRepository.balances()` | `goalsOverviewProvider` (`NetWorth.at`), family "after debts" (rename to "M-Pesa net") |
| **Budget actual** | `budgetActuals(scope, plan)` = journal spending/tax/saving/debt-payment flows by category, split parts, + external payments recorded as journal events (no plan_payments as money) | month, currency, accounts | `MonthReview._actualOf(journal)` | Plan, budget notifications (L1-10), Health (L1-13), month close, payday checklist, budget alerts |
| **Safe to spend input** | `available(scope)` + `budgetActuals(dayToDay)` | as above | — | `safeToSpendTodayProvider` (formula unchanged) |
| **Financial health** | composite of `periodTotals`, `budgetActuals`, `netPosition` for the scored month | previous month | `HealthInputs.forMonth` | `healthIndexProvider` |

**Snapshot and invalidation rule:** `LedgerQueries` is a single provider keyed by `(spaceDb, generation, converter, settingsVersion)`. `generation` counts **every** financially significant table, including those listed in §4 (`debt_interest_adjustments`, budget structure tables, goals, `app_settings` money keys, `leakage_assessments`). Every page derives from it with `ref.watch`. The Track Fuliza switch is not a key: it is a widget flag.

**Safe to spend: value changes (owner said "do not change Safe to spend").** Only its *inputs* move to the shared query; the formula in `safe_to_spend.dart` is untouched. The value **will change** when:
- (a) an account is untracked (E13);
- (b) other-currency accounts exist (E3);
- (c) the rainy day fund moved during the session (L1-5);
- (d) Fuliza is hidden (L1-4);
- (e) money is in transit (C3/C4);
- (f) if the owner accepts, fees and Fuliza charges join day-to-day actuals (E9).

Each change needs the owner's approval before it ships.

**Intentionally different metrics (keep, define, label):** income vs money in; spending vs money out (spending + fees); available vs net worth; week by week (day-to-day accounts only); "cash moved" (ledger level), only if Your year keeps such a card, labelled as cash flow and never "in/out".

---

## 6. Test files

| File | Tests | Result |
|---|---|---|
| `test/features/insights/insights_account_pick_rules_test.dart` | 3 | 3 fail (L1-1) |
| `test/features/wrapped/year_ledger_level_test.dart` | 4 | 3 fail, 1 control passes (L1-2) |
| `test/features/plan/plan_payments_lineage_test.dart` | 2 | 2 fail (L1-3) |
| `test/features/balances/fuliza_visibility_lineage_test.dart` | 7 | 5 fail, 2 controls pass (L1-4) |
| `test/features/home/stale_reads_test.dart` | 2 | 2 fail (L1-5, L1-8) |
| `test/data/savings_interest_lineage_audit_test.dart` | 2 | 1 fails, 1 control passes (L1-6) |
| `test/domain/insights/money_in_matches_home_test.dart` | 1 | 1 fails (L1-7) |
| `test_audit/lin_personal_loan_interest_test.dart` | 1 | 1 fails (L1-9) |
| **Total** | **22** | **18 fail by design, 4 pass** |

Provider tests call `container.listen` before reading: in this Riverpod version, a family provider that is only read can be disposed while loading (seen with `homePeriodViewProvider`).
