# 12 — Acceptance criteria (definition of done)

These are the owner's 16 criteria. Status is as of 2026-12-11. "PR #610" means delivered on `claude/money-correctness`. Test results are in doc 13.

| # | Criterion | Measurable check | Tests / findings | Status |
|---|---|---|---|---|
| 1 | All posted journal entries balance | `flush` refuses an unbalanced entry; property test over `postJournal`; `unbalanced()` empty after upgrade | LG-01, AR-04; PR #610; 09 §4.5 | **Partly** (enforced on write; legacy entries not yet handled) |
| 2 | Financial totals reconcile across relevant screens | Cross-screen month test over every consumer in 01 §4, with and without a filter, before and after `JournalKeeper.idle` | AR-01, AR-02, AR-03, PF-10; PR #610 test | **Partly** (test added; role-only consumers remain) |
| 3 | Internal transfers do not inflate income or expenses | Golden transfer pairing; own-moves case; P2P money in not income | `golden_scenario_test.dart`, `case_totals_test.dart`; PF-09, LG-11 | **Partly** (own transfers pass; P2P deferred) |
| 4 | Loans, repayments and interest are correctly classified | Golden: income 100,000 with a bank loan (now 115,000); expenses 25,500 (now 25,000); debt 10,000 (now 9,500) | PF-01, PF-02, PF-03, PF-04, PF-11 | **Not met** |
| 5 | Spending recommendations respect known liquidity | With no goals and 2,000 on hand, safe-to-spend ≤ 2,000; fees reduce the budget | PF-05, PF-08; PR #610 | **Met** |
| 6 | Unknown balances are explicitly communicated | With an unknown opening, net worth, on hand and available all show "incomplete", never 0 | PF-06, 08 §3 | **Partly** (On hand yes; net worth no) |
| 7 | Tax obligations reconcile with payments and credits | Doc 10 §5 fixtures: late payment goes to the right period; old unpaid stays owed; credits carried; WHT receivable | TX-05, TX-06, TX-10, TX-12 | **Not met** |
| 8 | Existing user data survives migrations | Tests from start versions 2, 12, 13, 38, 64; pre/post snapshot diff only where allowed; failure leaves the old version | 09 §2, §5, §7; LG-08 | **Partly** (versions 1, 3-11, 14-37, 39-63 covered; no position check) |
| 9 | Every financial metric is traceable | Each figure maps to one formula (doc 08) and posted entries; reversals carry a reason; past periods reproducible | AR-07, LG-03, LG-05, LG-07 | **Not met** |
| 10 | Consultants can manage engagements from client workspaces | A client record by id; contracts, jobs, hours and invoices under it; tabs for mixed businesses | CW-01, CW-02, UX-01 | **Not met** |
| 11 | Billable work flows directly into invoices | Unbilled hours and milestones appear on the client's invoice; lock can't double-bill; rebillable costs selectable | CW-05, CW-07; `invoices_test.dart` | **Partly** (hours and milestones flow; CW-07 and CW-05 open) |
| 12 | Payments can be reconciled without duplicate entry | Exact match automatic; one certificate entry; same-currency grouping; unapply; WHT recorded without a rate | CW-09, CW-10, CW-11 | **Partly** (exact auto-match works) |
| 13 | Client profitability is calculated consistently | Client P&L = invoiced − rebilled − attributed costs, equal across report and client page | CW-12, CW-04 | **Not met** |
| 14 | Common workflows are demonstrably simpler | Doc 05 §2 targets met: new client < 30 s, expense < 10 s, time entry < 10 s, payment in 1 action | CW-01, doc 05 §2 | **Partly** (invoice and payment targets met; client, expense and free time entry missed) |
| 15 | All relevant regression tests pass | Full suite green; money_audit with no finding skips left for shipped fixes | doc 13: 4491 pass; money_audit 25 pass, 8 skipped (PF-01/02/14) | **Partly** |
| 16 | Remaining limitations are documented | Each open finding has ID, status and roadmap item | docs 00–13; doc 11 | **Met** |

Summary: 2 Met, 10 Partly, 4 Not met.

## Supporting criteria

| Check | Findings | Status |
|---|---|---|
| Δ net worth = net income for the golden month (74,500; now 85,000) | PF-02, PF-14 | Not met |
| One live journal entry per source; reversal reason stored | LG-04, LG-07 | Not met |
| Business book history stored and reversible | LG-05, LG-06 | Not met |
| Reconciliation gaps listed as items, never netted | LG-02 | Not met |
| Closed periods reproducible | LG-03, TX-11 | Not met |
| Tax regime correct for Kenyan fixtures (TOT eligibility, VAT, KES) | TX-01, TX-02, TX-03, TX-08 | Not met |
| Invoice creation atomic; numbers unique | CW-03, CW-06 | Not met |
