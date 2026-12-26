# Area E — Savings, investments and reported figures

Reviewer E. Repository (branch `ledger-phase-1`). Nothing under `lib/`, `test/`, `docs/` or `tool/` was changed. Reproducing tests are in `test_audit/`. Each test asserts the **correct** behaviour, so a failing test proves the defect. Synthetic data only.

Run: `flutter test --no-pub test_audit/`
Result on 2026-12-20: **19 tests, 19 failing as expected, 0 passing**. The setup assertions inside them (for example the SACCO holding 65,000 before the edit) pass, so each failure is the defect itself and not a broken fixture.

---

## Confirmed defects

### E1 — An unexplained rise in a savings balance becomes interest income, sometimes with no one asking (Critical)

- **Code**
  - `lib/src/domain/savings/savings_pockets.dart:18`: `gapIsInterest = true` is the default.
  - `savings_pockets.dart:174-193`: on every reading after the first, any positive gap is `interestMinor`.
  - `savings_pockets.dart:112-137`: on the first reading, a gap of up to 2% of net paid-in per started 30-day month is interest.
  - `lib/src/data/database/tables.dart:534`: the column defaults to true.
  - `lib/src/data/repositories/savings_links.dart:1220-1300` (`_settle`): inserts a `TransactionSource.manual` inflow on the savings account, `kind: null`, `categoryOverrideId` = Interest (income). `roleOf` therefore makes it `LedgerRole.income`.
  - `savings_links.dart:1024-1070` (`_readingsFromMessages`): every M-Shwari balance printed in an M-Pesa message is inserted as a reading by itself (`fromMessage: true`), with `gapIsInterest` left at true.
- **Tests and results**
  - `test/domain/savings/pocket_gap_typed_audit_test.dart` (4 tests, all fail):
    - Missed deposit: 10,000 typed on 15 Oct. A 5,000 deposit had no SMS. 15,050 typed on 15 Nov. **Expected** interest ≤ 50. **Actual 5,050 interest.**
    - Withdrawal stamped 3 minutes after the typed balance (2,000 out at 09:05, balance typed at 09:02 already showing 8,000, then 8,040 a month later). **Expected** interest 40. **Actual 2,040 interest, plus a −2,000 "correction".**
    - Two pockets with opposing gaps (+500 in one, −500 in the other) in one update. The account total is unchanged. **Expected** interest 0. **Actual: 500 interest income and a −500 correction.** Opposing differences net to zero in the balance and still create income.
    - First balance: 100,000 paid in on 1 Nov, 104,000 typed on 25 Dec. The 4,000 was there before the records start. **Actual: 4,000 income**, because it is within the 2%×2-month allowance.
  - `test/data/pocket_gap_income_audit_test.dart`: end to end through `DriftSavingsRepository`. A Chumz account is typed at exactly 30,000, then at 50,150 after a 20,000 bank deposit the app never saw. **November income: expected ≤ 150, actual 20,150** in `LedgerTotals.incomeMinor`.
  - `test_audit/e1c_mshwari_missed_sms_test.dart`: fully automatic, through `SmsIngestor`. Two M-Shwari deposit messages are ingested and the 2,000 deposit message between them is missing. **Income: expected 0, actual 2,000**, in a row named "M-Shwari interest". The person typed nothing.
- **Root cause.** The rule that sorts a gap is "positive means interest" (or a 2%/month heuristic for the first reading). It is chosen because it closes the gap, not because there is evidence of interest. Negative gaps are neutral corrections, so the treatment is asymmetric. Each pocket is settled separately, so opposing gaps are never netted or questioned.
- **Retroactive rewrites.** The same code rewrites recognised income later. `settlePocket` re-derives every outcome each time, and `_settle` updates the stored interest row in place (`savings_links.dart:1245-1258`: `db.update(t)…amountMinor`). So "when an older payment turns up later, the interest of the balance that already held it shrinks" (doc comment at `savings_pockets.dart:146-149`). Income already shown for a past month changes silently.
- **Affected figures.** Income (Home money in, Insights, Health ratios, Your year "in"), net income, tax bases that read income, savings "interest earned" (Savings screen, M-Pesa family `mpesa_family_providers.dart:74`), and the payday or income pattern where income is used.
- **Proposed fix**
  - Default `gapIsInterest` to **unknown**, not true.
  - A positive gap becomes an *Unexplained difference* (posted to Not yet sorted or a savings-suspense account) until one of these happens:
    - (a) the person says it is interest or returns;
    - (b) a message or statement line states the interest;
    - (c) the gap is no larger than an estimate from the product's rate × balance × days, and the person has approved automatic recognition for that product.
  - Never apply the 2%/month first-reading rule to income. A first-reading gap is always "was there before" (opening equity).
  - For message readings (`fromMessage`), never infer interest.
  - Net the gaps across pockets of one update before deciding anything. Opposing gaps are first a pocket-allocation question.
  - Freeze recognised interest once posted: a later explanation reverses it with a dated, explained entry instead of rewriting the amount.
- **Migration.** Existing interest rows (`savings_entries.kind = interest`) must not be deleted silently.
  - Replay settlement with the new rules and list every interest row whose amount would change or become "unexplained".
  - Keep the rows the person confirmed (`gapIsInterest` explicitly set, or the reading typed with the toggle seen). For readings with `fromMessage = true`, re-classify as unexplained only with a before/after report.
  - Income for past months will fall. Show per-month deltas, the same way as the "Why your income changed" design in N03.

### E2 — A rise in an investment's value is income, a fall is a neutral correction (High)

- **Code.** `savings_pockets.dart:176-193`: only `gap > 0` can be `interestMinor`, and a negative gap is always `correctionMinor`. `savings_links.dart:1275` stores corrections as `TransactionKind.correction`, and `ledger_role.dart:139` makes them `LedgerRole.correction`, never spending or loss.
- **Test.** `test/domain/savings/gain_loss_asymmetry_audit_test.dart` (fails). 100,000 paid in; typed 103,000 on 30 Sep, then 100,000 on 31 Oct. Net return is 0. **Expected** income 0. **Actual 3,000 income, plus a −3,000 correction.**
- **Root cause.** Same rule as E1. "Invested" products (`kept.product?.invested`, which labels the rows "returns") are still settled one-sidedly.
- **Affected figures.** Income and net income are overstated over time for unit trusts, MMFs and anything mark-to-market. Health and tax ratios use the overstated income.
- **Fix.**
  - For invested products, post the period's net revaluation (positive or negative) to one "Investment gains/losses" account. Present it apart from earned income, and exclude it from "money in" and from income-based ratios unless realised.
  - For deposit products, a fall is unexplained (a missing withdrawal or charge), never silently neutral.
- **Migration.** Recompute per product and pair historical falls with earlier rises. Report the change in recognised income per month.

### E3 — On hand, Safe to spend and Until next money add balances in different currencies as one number (High)

- **Code.** `lib/src/domain/ledger/on_hand.dart:40-61`: `byAccount[account.id] = balances.heldAt(...)` in each account's own minor units, with no currency check or conversion. `accountsMinor` (`:93`) then sums them. It is used by:
  - `onHandProvider` (`features/balances/application/balances_providers.dart:434-460`);
  - Safe to spend's `_onHand` (`features/home/application/safe_to_spend_provider.dart:65-98`);
  - `untilNextMoneyProvider` (`features/income/application/income_providers.dart:388-396`).

  By contrast, `BalancesOverview.totalMinor` (`balances_providers.dart:198-208`) converts with `inBaseMinor`. Its doc comment says it counts "as On hand counts it", but On hand does not.
- **Test.** `test_audit/e3_on_hand_currency_test.dart` (fails). M-Pesa KES 5,000 plus a USD bank account holding USD 1,000.00. **Actual On hand KES 6,000.00**: 100,000 US cents were read as 100,000 KES cents. **Expected:** either a converted figure (about KES 129,000 at a dated rate) or USD left out and flagged.
- **Affected figures.** Home On hand, the Safe to spend cap (`safe_to_spend.dart:102`), the Until next money daily amount, and goal-dip detection (`goal_dips_provider.dart:18`). A JPY-style currency (0 decimals) or a USD account can raise or lower Safe to spend by large amounts.
- **Fix.** `OnHand.at` takes the converter and a reporting currency. Each account is converted at the start-of-day rate. An account with no rate goes into `unknownAccountIds` (so `known = false`) and is never summed raw.
- **Migration.** None stored. The figures change on upgrade and should be explained in release notes.

### E4 — Net worth counts an unknown opening as 0 and drops other currencies without saying it is incomplete (Medium; prior PF-06 and PF-07 still present)

- **Code.** `lib/src/domain/goals/net_worth.dart:41-57`: `inCurrency` filters out non-base accounts. No `openingKnown` or `isUnanchored` check exists, and `NetWorth` has no "incomplete" flag.
- **Test.** `test_audit/e4_net_worth_test.dart` (2 fail).
  - M-Pesa 10,000 plus a bank with an unknown opening and 30,000 out. **Actual net worth −20,000.** **Expected:** marked unknown or incomplete, not −20,000.
  - M-Pesa 10,000 plus a USD 5,000 money-market fund. **Actual 10,000:** the USD is silently dropped.
- **Fix.** As PF-06 and PF-07 proposed: add `NetWorth.incompleteAccountIds`, and convert at the reporting date with the rate shown.

### E5 — Editing a SACCO's shares changes the account's opening balance, double-counting a contribution and rewriting every past balance (Medium)

- **Code.** `lib/src/data/repositories/sacco_repository.dart:76-90` (`update`): `openingBalanceMinor = opening + sharesMinor − oldShares`.
- **Test.** `test_audit/e5_sacco_shares_edit_test.dart` (fails).
  1. The SACCO is added with deposits 50,000 and shares 10,000 (opening 60,000).
  2. 5,000 is paid by paybill. It is linked as a move, so the SACCO holds 65,000 (the setup assertion passes).
  3. The statement now shows deposits 50,000 and shares 15,000, and the person updates shares to 15,000.

  **Expected** 65,000. **Actual 70,000.**
- **Root cause.** The code keeps "deposits" as balance − shares. The contribution that bought the shares is already in the balance, so moving the opening by the share delta counts it twice. Because the opening is moved, the SACCO's balance changes at every past date, and net worth at the start of the month changes as well.
- **Fix.**
  - Track shares as a dated split of the SACCO balance (deposits vs shares) that does not move the total.
  - If the statement total differs from the records, post a dated, explained difference at the statement date instead of editing the opening.
- **Migration.** For SACCOs whose `sharesMinor` was edited after creation (detectable only as `opening ≠ deposits + shares at creation`; there is no audit trail), list them and ask the person to confirm the current statement totals. Do not rewrite automatically.

### E6 — Money taken back out of an outside savings product never comes off the Savings asset in the books (Medium)

- **Code.**
  - `ledger_role.dart:201`: an inflow under a savings category is `ownTransfer`.
  - `lib/src/domain/books/books.dart:504-505`: a `saving` outflow posts Dr **Savings**.
  - `books.dart:534-540`: an `ownTransfer` inflow posts Cr **Money in transit** (`ownTransfers`).
- **Test.** `test_audit/e6_e7_savings_tax_roles_test.dart`, test E6 (fails). 10,000 is paid to an outside savings product and later 10,000 is received back, both filed under Savings. **Expected** Savings 0 and transit 0. **Actual Savings asset 10,000 and Money in transit −10,000.**
- **Affected figures.** The Books balance sheet and trial balance show savings that are not there and an "unmatched transfer" that will never clear. Any future "saved elsewhere" figure would read the Savings asset.
- **Fix.** An inflow under a savings category whose transfer is not paired should post Cr Savings (a withdrawal from savings held elsewhere). Pair it with a `savingWithdrawal` role, or keep `ownTransfer` but choose the Savings account as the other side.
- **Migration.** Repost the journal. Balances of money accounts are unchanged, and only Savings and transit move. Show a before/after for both accounts.

### E7 — A tax refund filed under Tax counts as income instead of reducing tax paid (Medium)

- **Code.** `ledger_role.dart:203-206`: an inflow with `CategoryType.tax` is `LedgerRole.income`. `books.dart:492-495` then posts it to an **income** account for the Tax category. `month_plan.dart:416` gives an inflow 0 towards the Tax line.
- **Test.** E7 in `test_audit/e6_e7_savings_tax_roles_test.dart` (fails). 10,000 is paid to KRA, then a 3,000 refund is received, both filed under Tax. **Expected** tax 7,000 and income 0. **Actual tax 10,000 and income 3,000**, on both the role path and the journal path.
- **Affected figures.** Income, net income, the tax figures on Home and Insights, the Plan Tax line, Health essentials, and any tax-pack income base.
- **Fix.** An inflow with `CategoryType.tax` should be a reversal of tax: debit the money account, credit Tax. Count it as negative `taxMinor`, as an expense refund is negative spending.
- **Migration.** Repost. Past months' income falls and tax falls by the same amount. List the affected rows.

### E8 — Net worth is not the journal's balance sheet: savings held elsewhere vanish and unregistered loans count as wealth (High; includes prior PF-04, still present)

- **Code.** `lib/src/domain/goals/net_worth.dart:28-67` adds money accounts (`totalHeldAt`), lending and the Debts register. It never reads the journal's Savings asset (`BookAccount.savings`) or the Borrowed liability (`BookAccount.borrowed`). `goals_overview_provider.dart:68-89` passes `progress.remainingMinor` from the Debts register only.
- **Test.** `test_audit/e8_net_worth_saving_test.dart` (2 fail).
  - 10,000 is paid to an outside savings product (role `saving`). The journal holds Savings 10,000 (asserted, passes). **Expected** net worth 50,000 and change 0. **Actual 40,000 and −10,000**: saving reads as lost wealth.
  - A 15,000 bank loan arrives filed under a debt category and no Debt is registered. The journal holds Borrowed 15,000. **Expected** 50,000. **Actual 65,000.**
- **Root cause.** Net worth is assembled from three registers, not read from assets − liabilities in the journal. This breaks doc 08 invariant 2 (Δ net worth = net income): a saving is not an expense but lowers net worth, and a loan is not income but raises it.
- **Fix.** Net worth = Σ asset accounts − Σ liability accounts of the journal (money, Savings, Owed to you, Stock less Borrowed, Fuliza owed, Awaiting payee). Reconcile the Debts register to `Borrowed` and show the difference as "loans not yet registered" or "debts with no money record".
- **Migration.** No stored data changes. Net worth figures change, so show the reconciliation lines.

### E9 — Plan and Home disagree on what the same day-to-day budget has left (Low)

- **Code.** `lib/src/domain/budget/safe_to_spend.dart:232-237` (`dayToDaySpendOf`) adds the transaction cost. `lib/src/domain/plan/month_plan.dart:411-447` (`_actualOf`) counts `spendingMinor` without the fee.
- **Test.** `test/domain/budget/plan_vs_safe_to_spend_fee_test.dart` (fails). Food budget 5,000; one paybill of 1,000 with a 23 fee. **Plan left 4,000.00, Home left 3,977.00.**
- **Fix.** One shared "budget actual" function used by Plan rows, Safe to spend, budget alerts and Health. This report does not propose any change to what Safe to spend is meant to calculate. The fix is only to make its input agree with Plan: Plan should include the fee for day-to-day categories, or both should exclude it.
- **Migration.** None. Frozen `MonthSnapshot`s keep their values; mark them as computed with the old rule.

### E10 — Rows hidden from totals still count in Your year (Low/Medium)

- **Code.** `ledger_role.dart:97-103`: `cancelsOut` ignores `hiddenFromTotals`, so `ledgerInOf` and `ledgerOutOf` (`:108-125`) count hidden rows and their fees. `lib/src/domain/wrapped/year_figures.dart:74-79` sums them.
- **Test.** `test_audit/e10_hidden_rows_year_test.dart` (fails). A hidden 3,200 dinner with a 13 fee, and the 3,200 paid back, also hidden. **Expected** in 0 and out 0. **Actual: in 3,200.00, out 3,213.00.** This contradicts decision 0036 ("counts in no total, its fee neither").
- **Fix.** Add `entry.hiddenFromTotals` to `cancelsOut`, or have `ledgerInOf` and `ledgerOutOf` return 0 for `LedgerRole.leftOut`.

### E12 — Debts in other currencies are added to KES net worth as shillings (Medium; prior PF-13 still present)

- **Code.** `lib/src/domain/goals/debt_progress.dart:47-48` (`remainingMinor` sums every debt) → `goals_overview_provider.dart:72` → `NetWorth.debtsOwedMinor`.
- **Test.** `test_audit/e12_debt_currency_test.dart` (fails). KES 10,000 plus USD 2,000.00 is **summed as KES 12,000.00.**
- **Fix.** Group by currency and convert with a dated rate, or exclude the debt and flag net worth as incomplete.

### E13 — Three different "On hand" figures for the same moment (Medium; confirmed by code path)

A test needs untracked M-Pesa lines and between-space holdings set up through providers. The divergence is exact in code:

| Computation | Accounts | Untracked lines | Held for other spaces (`notOwn`) | Reads |
|---|---|---|---|---|
| `onHandProvider` (On hand sheet, goal dips) — `balances_providers.dart:434-460` | non-savings | **excluded** | **not** subtracted | `watch` |
| Safe to spend `_onHand` — `safe_to_spend_provider.dart:65-98` | non-savings | **included** | subtracted (`:87`, `:97`) | **`ref.read`** for accounts (`:71`) and rainy-day fund (`:84`) (PF-12) |
| `untilNextMoneyProvider` — `income_providers.dart:336-396` via `dayToDayOpenings` (`accounts_repository.dart:386-398`) | non-savings | **included** | **not** subtracted | `watch` |

**Worked example.** M-Pesa line 1 holds 1,000. Line 2 (untracked, "Don't track this line") holds 20,000. 3,000 of line 1 is held for a business space.
- On hand sheet: 1,000.
- Safe to spend cap: 21,000 − 3,000 = 18,000.
- Until next money (Home headline): 21,000.

The same "On hand" concept gives three values, and Safe to spend offers money the person said not to count.

**Fix.** One `onHandAtProvider(day)` used by all three, with `ref.watch` throughout. It should exclude untracked accounts, subtract `notOwn` consistently, and convert currencies (E3).

---

## Hypotheses (not confirmed)

| ID | Suspicion | Evidence so far | What would confirm |
|---|---|---|---|
| H1 | A contribution paid to a SACCO paybill **before** the SACCO was added stays a plain payment. In Personal with no category, it counts as spending. | `test/data/sacco_before_added_audit_test.dart` **fails in the repository path**: October spending 3,000, saving 0, `roleOf` = spending. However, `rule_categoriser.dart:146` files payees containing "sacco"/"mmf" under Savings, which would mask it in the live ingest path. MMFs named without those words (for example "NABO CAPITAL LTD C2B") would not be masked. | An ingest-level test with the categoriser on and an MMF payee name lacking the keywords. `paysSacco` already knows the payee; use it to set role `saving` for pre-registration payments. |
| H2 | In a **business** space, an unpaired withdrawal from savings or an MMF (uncategorised inflow) is income. | `ledger_role.dart:196-206`: the Personal-only guard sends `categoryType == null` to `LedgerRole.income` outside Personal. | A business-space fixture with an MMF withdrawal that has no paired savings account. |
| H3 | Interest and correction rows rewritten by `_settle` (`savings_links.dart:1245-1258`, a direct `db.update`) change months the person has **closed**. | Doc 13 lists `_JournalWrites` as the single funnel for closed periods. `_settle` writes `transactions` directly. Whether the journal sync reposts the delta forward was not traced. | Close October, then import an older deposit that shrinks October's interest, and assert October's figures are unchanged with a forwarded correction. |
| H4 | `IncomeReclassification.of` (`income_reclassification.dart:51`) computes "income now" with `incomeOf` (role path), while Home uses journal parts. The "Why your income changed" figures may not equal Home's income for the same month. | Same family as PF-10. | Fixture where the journal and role paths differ (Fuliza, customer payments), comparing `afterMinor` with `HomePeriod` income. |
| H5 | `SpaceSummary.of` (`space_summary.dart:65`) has no journal, so cross-space Home tiles count Fuliza fees on the role path, unlike the space's own Home. | Code. PF-10 is otherwise addressed. | A Fuliza fixture compared across the Spaces overview and the space's own Home. |
| H6 | Savings interest is recorded net of the 15% final WHT. Income and Health ratios use the net figure, and nothing links `SavingsWithholding` to recorded interest. | Design. Final WHT means no tax impact, but "gross interest earned" cannot be produced. | Owner decision on whether reports need gross plus WHT. |
| H7 | Your year (`year_figures.dart`) counts every savings contribution to an untracked product as "out", and savings interest rows as "in". Its totals cannot be reconciled with Home or Insights for the same year. | It is documented as "ledger level", but it is a cross-figure inconsistency. | Fixture comparing the Your year in/out with Σ Home months. |

---

## Prior audit findings — status

| ID | Title | Status | Evidence |
|---|---|---|---|
| PF-01 | Loan proceeds as income | **Fixed** | `ledger_role.dart:196-198` (Personal unfiled inflow → awaitingPayee) |
| PF-02 | Loan interest not an expense | **Fixed** | `ledger_role.dart:246-252` `interestOf`; `books.dart` debtRepayment branch; `debts_repository.dart:590` subtracts principal only |
| PF-03 | Missing loan categories | **Fixed** (per doc; seeds present) | not re-run |
| PF-04 | Debts disconnected from loan inflows | **Still present** | E8 test 2: net worth 65,000 with 15,000 Borrowed in the journal |
| PF-05 | Safe to spend cap only with goals | **Fixed** | `safe_to_spend.dart:102` caps whenever `onHandMinor` is known |
| PF-06 | Unknown opening = 0 in net worth | **Still present** (On hand fixed, net worth not) | E4 test 1; `net_worth.dart:41-57` |
| PF-07 | Net worth drops non-KES | **Still present** | E4 test 2 |
| PF-08 | Fees excluded from Safe to spend | **Fixed** | `safe_to_spend.dart:232-237`. This created the Plan/Home disagreement in E9 |
| PF-09 | Unnamed P2P as money in | **Fixed** (Personal) | `ledger_role.dart:184-191` |
| PF-10 | Journal vs role paths | **Partly fixed** | Home, Insights, Health, tags and week-by-week pass the journal. `space_summary.dart:65` and `income_reclassification.dart:51` do not (H4, H5) |
| PF-11 | Debt floors at 0 | **Still present** | `debts_repository.dart:591` `owed = base > repaid ? base - repaid : 0` |
| PF-12 | Safe to spend uses `ref.read` | **Still present** | `safe_to_spend_provider.dart:71,84` |
| PF-13 | Debt currency | **Still present** | E12 test |
| PF-14 | Opening counted as month gain | **Fixed** | `net_worth.dart:47-57` |
| N04 | Savings estimates never income | **Code consistent** (estimates not imported by ledger code). But *typed or printed balances* become income: E1 | — |
| TX-12 | WHT booked as Dr Tax expense / Cr Owed to you | **Still present** (posting moved to the journal, accounting unchanged) | `lib/src/domain/books/adjustment_postings.dart:148-158` |
| TX-01–11, 13–16 | Fiscal model | **Not re-verified** (business tax is outside this area's main scope; see area D) | — |
| Doc 08 invariant 2 | Δ net worth = net income | **Broken** | E8 (saving lowers net worth without being an expense; an unregistered loan raises it), E1 (invented income raises both) |

---

## Proposed enhancements

1. **Evidence classes for savings gaps.** Store each reading outcome as one of: *verified interest* (a message or statement states it), *estimated interest within rate* (auto, approved per product), *person-confirmed interest*, *unexplained*, *pre-existing (opening)*, *revaluation (invested)*. Only the first three are income, and each row carries its originating reading id.
2. **Cross-pocket netting first.** Before classifying, show opposing gaps in one update as a possible allocation error ("500 more in Goal A and 500 less in Goal B: was a payment filed in the wrong pocket?").
3. **Journal-derived net worth and On hand.** Both should be read from journal accounts by class, with currency conversion and an "incomplete because…" list (E3, E4, E8, E12, E13).
4. **One budget-actual function** shared by Plan, Safe to spend inputs, budget alerts, Health and MonthSnapshot (E9).
5. **A tax refund role** (`taxRefund`, negative tax) and a savings-withdrawal posting (Cr Savings) (E6, E7).
6. **SACCO deposits/shares as a dated split**, never an opening edit (E5).
7. **Immutable recognised income.** Interest rows are never updated in place. A later explanation posts a dated reversal with a reason, which honours closed periods (E1, H3).

---

## Test ideas

### Cross-figure consistency invariants (same space, month and currency)

1. `HomePeriod(month).moneyIn == InsightsSummary(month).moneyIn == ActivityFeed(month).moneyIn`, and the same for income, spending, fees and tax.
2. `Σ MonthReview(month).actual over spending categories == Insights spending + interest`. For each day-to-day category, the Plan `leftMinor` equals Safe to spend's `leftThisMonthMinor` contribution (E9).
3. `IncomeReclassification.months[m].afterMinor == HomePeriod(m).income` (H4).
4. `SpaceSummary(space).inMinor == that space's Home money in` for the month (H5).
5. Σ over 12 months of Home in/out reconciles with Your year in/out, after listed exclusions: savings contributions, hidden rows (E10), interest rows (H7).
6. `onHandProvider.totalMinor − notOwn == SafeToSpend.onHandMinor == UntilNextMoney.onHandAtStartMinor` (E13).
7. Net worth = Σ journal assets − Σ journal liabilities (E8). Δ net worth over a month = income − expenses + revaluations − unexplained differences, with no FX and known openings.
8. Hidden rows: for every aggregate in `{LedgerTotals, YearFigures, SpaceSummary, tag totals, exports' totals, Plan}`, adding a hidden row changes nothing except its account balance.

### Property-based tests (independent oracle, not the app's own functions)

- **Savings pocket oracle.** Generate random true flows (deposits, withdrawals, true interest credits). Drop or delay a random subset of the SMS flows, and generate readings from the *true* balance.
  - Property: Σ recognised interest ≤ Σ true interest credited, for any dropped subset. The app must not invent income.
  - Property: Σ interest + Σ unexplained = Σ (reading − records), and no reading-outcome class is assigned without evidence.
  - Property: permuting the timestamps of flows within ±5 minutes of a reading never changes total income.
- **Multi-pocket property.** Moving any amount between two pockets' flows (misallocation) leaves account-level income unchanged.
- **Invested product.** For a random walk of valuations, Σ recognised gains − Σ recognised losses = final value − net paid in.
- **Currency.** For random accounts in KES, USD and JPY with random rates, On hand, Safe to spend cap and net worth equal Σ convert(balance), or report incomplete. They are never a raw sum.
- **Role symmetry.** For every category type T and amount a, an outflow of a in T followed by an inflow of a in T leaves income, spending, tax and saving totals and every journal asset at their starting values (this would have caught E6 and E7).
- **SACCO.** For random sequences of contributions and statement updates (deposits, shares), the SACCO balance equals opening + Σ moves + Σ explained differences, and editing the shares split never changes the total.
- **Closed periods.** Generate random late-arriving older flows after closing a month. The closed month's income, spending and balances stay byte-identical, and the deltas appear as dated corrections in the open month.
