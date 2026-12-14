# 11 — Implementation roadmap

Phases follow the owner's brief. Items are PR-sized and ordered within each phase. Risk: L/M/H. **Owner** means the item needs owner review because it touches schema, a migration, navigation or UI. Each PR adds or un-skips the test named in doc 10. Phases 5 and 6 (UX) go ahead only after the owner approves mockups.

## Phase 1 — Repository discovery and baseline testing (done)

| # | Item | Output |
|---|---|---|
| 1.1 | Architecture and money pipeline map | doc 01 |
| 1.2 | Baseline analyze and full suite (4491 pass, 149 skip), money_audit, golden run | doc 13 |

## Phase 2 — Personal finance mathematical audit and regression fixtures

| # | PR | Findings | Risk | Owner | State |
|---|---|---|---|---|---|
| 2.1 | Safe-to-spend capped by cash, fees included | PF-05, PF-08 | L | — | Delivered (PR #610) |
| 2.2 | Cross-screen month test | AR-02, PF-10 | L | — | Delivered (PR #610) |
| 2.3 | Golden month fixture with skips tagged by finding | PF-01, PF-02, PF-14 | L | — | Done (`golden_scenario_test.dart`) |
| 2.4 | Interest vs principal: `interestPartMinor`, "Loan interest" expense, debt owed = starting − principal; un-skip PF-02 | PF-02, PF-03, PF-11 | M | **Owner** (column, categories) | Next |
| 2.5 | Loan inflow is not income: an uncategorised bank-kind inflow is neutral; a lender disbursement is borrowing; un-skip PF-01 | PF-01 | M | **Owner** (historic income changes) | Next |
| 2.6 | Net worth counts an opening balance as month-start value; un-skip PF-14 | PF-14 | L | — | Next |
| 2.7 | P2P money in and unlinked loans are not income; needs a personal/business flag on entries | PF-09, LG-11 | M | **Owner** (schema) | Deferred from PR #610 |
| 2.8 | Net worth marked incomplete when an opening is unknown; non-KES accounts and debts converted with FX | PF-06, PF-07, PF-13, AR-10 | M | **Owner** (UI flag) | |
| 2.9 | Liability for unregistered loans, with a prompt | PF-04 | M | **Owner** (UI) | |
| 2.10 | `ref.watch` in safe-to-spend | PF-12 | L | — | |
| 2.11 | More fixtures: Fuliza, unknown opening, USD, no goals | doc 10 §2 | L | — | |

## Phase 3 — Ledger correctness and financial reporting architecture

| # | PR | Findings | Risk | Owner | State |
|---|---|---|---|---|---|
| 3.1 | Journal balance enforced on write | LG-01, AR-04 | M | — | Delivered (PR #610) |
| 3.2 | Single classification path: remove role fallback; move role-only consumers to posted parts; Insights filter keeps the journal | AR-01, AR-02, AR-03, PF-10 | H | — | Next |
| 3.3 | `reversal_reason`, `is_live`, unique live index | LG-04, LG-07 | M | **Owner** (migration) | |
| 3.4 | Integer FX rounding; `insertReturning` | LG-09, LG-12 | L | — | |
| 3.5 | One balance engine for on-hand and net worth | AR-05 | M | — | |
| 3.6 | Store business postings through `_repostOnce` | LG-05, LG-06 | H | **Owner** (restock, migration) | |
| 3.7 | `reconciliation_exceptions` and an item list | LG-02 | M | **Owner** (schema, UI) | |
| 3.8 | `period_closes`, posting guard, as-at reports | LG-03, AR-07 | H | **Owner** (policy, schema) | |

## Phase 4 — Fiscal correctness

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 4.1 | Income class and TOT eligibility; prompt existing services spaces | TX-01 | H | **Owner** |
| 4.2 | Income tax below the TOT band | TX-02 | L | — |
| 4.3 | KES statutory conversion with stored rate; WHT stays pending when there is no rate | TX-03, TX-04, CW-11 | M | — |
| 4.4 | Obligations, payments, allocations, credits, penalties | TX-05, TX-06, TX-10, TX-15 | H | **Owner** (schema, UI) |
| 4.5 | WHT receivable; AR raised when the invoice is issued | TX-12, CW-14 | H | **Owner** (migration) |
| 4.6 | VAT accounts and obligation | TX-08 | H | **Owner** |
| 4.7 | Effective-dated rules and profile, fiscal periods, instalments | TX-09, TX-11, TX-13, TX-14 | M | **Owner** (schema) |
| 4.8 | Tax adjustments (capital, private, eTIMS); WHT threshold | TX-07, TX-16 | M | **Owner** (UI) |

## Phase 5 — Personal Space workflow and UX rehabilitation (mockup-gated)

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 5.1 | Money format rule | UX-03 | L | **Owner** (UI) |
| 5.2 | Text cut, 2x hero layout | UX-04, UX-05 | L | **Owner** (UI) |
| 5.3 | Personal nav: Accounts tab, More | doc 06 | M | **Owner** (nav) |
| 5.4 | Shared empty state, amount-hide rule, glossary | UX-08, UX-11, UX-13 | L | **Owner** (UI) |
| 5.5 | Dead code removal | AR-11 | L | — |

## Phase 6 — Consulting Space workflow and UX rehabilitation (mockup-gated)

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 6.1 | Atomic invoice create; `UNIQUE(number)` and `UNIQUE(billsFor)` | CW-03, CW-06 | M | **Owner** (index migration) |
| 6.2 | Conditional hour lock | CW-07 | L | — |
| 6.3 | Group payment suggestions by client and currency | CW-09 | L | — |
| 6.4 | Clients table and merge | CW-01 | H | **Owner** (schema, UI) |
| 6.5 | AR for foreign-currency invoices at issue | CW-04 | M | — (after 4.5) |
| 6.6 | Credit note, void, unapply, on-account credit | CW-08, CW-10, UX-09 | H | **Owner** (UI) |
| 6.7 | Rebillable expenses; per-client profitability | CW-05, CW-12 | M | **Owner** (UI) |
| 6.8 | Consulting tabs from "bills time"; route cleanup; table hint; payment form | CW-02, UX-01, UX-02, UX-06, UX-07 | M | **Owner** (nav) |

## Phase 7 — Production migration, regression testing and release validation

| # | PR | Findings | Risk | Owner |
|---|---|---|---|---|
| 7.1 | Schema snapshots; migration tests from versions 2, 12, 13, 38, 64 | 09 §2, §7 | L | — |
| 7.2 | Pre/post financial-position snapshot in each migration | 09 §5, LG-08 | M | **Owner** |
| 7.3 | Legacy unbalanced entries posted to Not yet sorted | 09 §4.5 | M | **Owner** |
| 7.4 | Surface a failed backfill; compare after rebuild | LG-08 | M | — |
| 7.5 | "Your books were corrected" notes | 09 §6 | M | **Owner** (copy) |
| 7.6 | Release gate: full suite, money_audit with no PF/LG/TX skips left for shipped fixes, offline FX check | UX-12, doc 10 §7 | L | — |

## Update 2026-12-14 (`feat/financial-and-consulting-rehabilitation`)

The programme now runs as eight phases on one branch (`AGENTS.md`).
Order: Phase 1 (doc 14) and the consulting billing core (doc 16) → the
approved consulting schema groups (doc 15 §F: clients, engagements and
projects, rates, timesheets, expenses, invoices, payments, FX, eTIMS) →
screens from mockups 04–16. Ledger controls and the tax engine wait for
approval (doc 15 §A, §D).
