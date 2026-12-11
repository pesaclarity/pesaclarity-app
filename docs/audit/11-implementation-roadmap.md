# 11 — Implementation roadmap

PR-sized, ordered within each phase. Risk: L/M/H. **Owner** = needs owner review (schema, migration, navigation or UI). Each PR adds or un-skips the test named in doc 10.

## Phase 1 — Stop visibly wrong numbers (in progress: `claude/money-correctness`)

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 1.1 | Safe-to-spend capped by cash without goals | PF-05 | L | — |
| 1.2 | Fees in safe-to-spend | PF-08 | L | — |
| 1.3 | P2P money-in / unlinked loans not income | PF-09, LG-11 | M | — |
| 1.4 | Journal balance enforced at posting | LG-01, AR-04 | M | — (legacy handling in 3.4 is Owner) |
| 1.5 | Cross-screen invariant test | AR-02, PF-10 | L | — |

## Phase 2 — Personal correctness (next)

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 2.1 | Interest vs principal: `interestPartMinor`, "Loan interest" expense, debt owed = starting − principal; un-skip golden PF-02 | PF-02, PF-03, PF-11 | M | **Owner** (column, categories) |
| 2.2 | Loan inflow not income: bank-kind uncategorised inflow → neutral, lender disbursement → borrowing; un-skip PF-01 | PF-01 | M | **Owner** (historic income changes) |
| 2.3 | Net-worth opening balance as month-start value; un-skip PF-14 | PF-14 | L | — |
| 2.4 | Single classification path: remove role fallback in `LedgerTotals.of`; move role-only consumers to posted parts; Insights filter keeps journal | AR-01, AR-02, AR-03, PF-10 | H | — |
| 2.5 | Net worth incomplete on unknown opening; FX for non-KES accounts and debts | PF-06, PF-07, PF-13, AR-10 | M | **Owner** (UI flag) |
| 2.6 | Unregistered-loan liability + prompt | PF-04 | M | **Owner** (UI) |
| 2.7 | `ref.watch` in safe-to-spend | PF-12 | L | — |

## Phase 3 — Ledger integrity

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 3.1 | Migration test gaps 2, 12, 13, 38, 64 + schema snapshots + pre/post snapshot helper | 09 §2, §5 | L | — |
| 3.2 | `reversal_reason`, `is_live`, unique live index (after dedupe pass) | LG-04, LG-07 | M | **Owner** (migration) |
| 3.3 | Integer FX rounding; `insertReturning` | LG-09, LG-12 | L | — |
| 3.4 | Legacy unbalanced entries → Not yet sorted on upgrade | 09 §4.5 | M | **Owner** |
| 3.5 | Backfill failure surfaced; rebuild compare | LG-08 | M | — |
| 3.6 | One balance engine for on-hand / net worth | AR-05 | M | — |

## Phase 4 — Business books, reconciliation, period close

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 4.1 | Persist business postings via `_repostOnce` | LG-05, LG-06 | H | **Owner** (restock semantics, migration) |
| 4.2 | `reconciliation_exceptions` + item list UI | LG-02 | M | **Owner** (schema, UI) |
| 4.3 | `period_closes` + posting guard + as-at reports | LG-03, AR-07 | H | **Owner** (policy, schema) |

## Phase 5 — Fiscal model

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 5.1 | Income class + TOT eligibility; prompt existing services spaces | TX-01 | H | **Owner** |
| 5.2 | Below-band income tax | TX-02 | L | — |
| 5.3 | KES statutory conversion, rate stored, WHT pending without rate | TX-03, TX-04, CW-11 | M | — |
| 5.4 | Obligations, payments, allocations, credits | TX-05, TX-06, TX-10, TX-15 | H | **Owner** (schema, UI) |
| 5.5 | WHT receivable + AR at invoice issue | TX-12, CW-14 | H | **Owner** (migration) |
| 5.6 | VAT accounts and obligation | TX-08 | H | **Owner** |
| 5.7 | Effective-dated rules/profile, fiscal periods, instalments | TX-09, TX-11, TX-13, TX-14 | M | **Owner** (schema) |
| 5.8 | Tax adjustments (capital, private, eTIMS) | TX-07 | M | **Owner** (UI) |

## Phase 6 — Consulting workflow

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 6.1 | Atomic invoice create, `UNIQUE(number)`, `UNIQUE(billsFor)` | CW-03, CW-06 | M | **Owner** (index migration) |
| 6.2 | Conditional hour lock | CW-07 | L | — |
| 6.3 | Group payment suggestions by client + currency | CW-09 | L | — |
| 6.4 | Clients table + merge | CW-01 | H | **Owner** (schema, UI) |
| 6.5 | Foreign-currency AR at issue | CW-04 | M | — (after 5.5) |
| 6.6 | Credit note / void / unapply / on-account credit | CW-08, CW-10, UX-09 | H | **Owner** (UI) |
| 6.7 | Rebillable expenses; per-client profitability | CW-05, CW-12 | M | **Owner** (UI) |

## Phase 7 — UX and navigation

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 7.1 | Money format rule (decimals per column, currency on totals, minus) | UX-03 | L | **Owner** (UI) |
| 7.2 | Text cut at 1.3x+, 2x hero layout, table scroll hint | UX-04, UX-05, UX-06 | L | **Owner** (UI) |
| 7.3 | Consulting tabs from "bills time"; route/label cleanup | CW-02, UX-01, UX-02 | M | **Owner** (nav) |
| 7.4 | Personal nav (Accounts tab, More) | doc 06 | M | **Owner** (nav) |
| 7.5 | Shared empty state, amount-hide rule, offline note, glossary | UX-07, UX-08, UX-11, UX-12, UX-13 | L | **Owner** (UI) |
| 7.6 | Dead code removal | AR-11 | L | — |
