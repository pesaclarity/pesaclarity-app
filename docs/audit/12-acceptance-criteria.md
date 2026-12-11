# 12 — Acceptance criteria (definition of done)

Status as of 2026-12-11 on `claude/financial-audit` (`dev`); "in progress" items are on `claude/money-correctness` and count as Not met until merged. Test results: doc 13.

| # | Criterion | Measurable check | Test / findings | Status |
|---|---|---|---|---|
| 1 | Account balances and cash match hand-computed values | Golden M-Pesa 64,500, bank 30,000, cash 94,500 | `golden_scenario_test.dart` balances group | **Met** |
| 2 | Own transfers, duplicates, re-reads, reversals counted once | money_audit case/month tests pass | `month_totals_test.dart`, `case_totals_test.dart` | **Met** |
| 3 | Loan proceeds are never income or money in | Golden PF-01 assertion: income 100,000 (now 115,000) | PF-01, PF-09, LG-11 | **Not met** (P2P part in progress) |
| 4 | Loan interest is an expense; debt falls by principal only | Golden expenses 25,500, debt 10,000 (now 25,000 / 9,500) | PF-02, PF-03, PF-11 | **Not met** |
| 5 | Net worth correct and complete | Golden 84,500 (now 85,000); unknown opening → incomplete; non-KES converted | PF-04, PF-06, PF-07, PF-13 | **Not met** |
| 6 | Δ net worth = net income for the month | Golden 74,500 (now 85,000) | PF-02, PF-14 | **Not met** |
| 7 | Safe-to-spend never exceeds cash and includes fees | Unit: no goals, 2,000 on hand → ≤ 2,000; fees reduce budget | PF-05, PF-08 | **Not met** (in progress) |
| 8 | One figure per metric across screens | Cross-screen test over every 01 §4 consumer, filtered and unfiltered, before/after `JournalKeeper.idle` | AR-01, AR-02, AR-03, PF-10 | **Partly** (golden Home/Insights agree; test in progress; role-only consumers remain) |
| 9 | Every journal entry balances, enforced on write | `flush` throws on unbalanced; property test; `unbalanced()` empty after migration | LG-01, AR-04 | **Not met** (in progress) |
| 10 | One live journal entry per source, with reversal reason | Unique live index; concurrent sync test | LG-04, LG-07 | **Not met** |
| 11 | Business book history is stored and reversible | Delete April credit sale → Feb receivables unchanged, reversal row exists | LG-05, LG-06 | **Not met** |
| 12 | Reconciliation gaps listed as items, never netted | Two opposing gaps → two open exceptions | LG-02 | **Not met** |
| 13 | Closed periods are reproducible | Recategorise closed Jan → Jan report unchanged, correction in open period | LG-03, AR-07, TX-11 | **Not met** |
| 14 | Tax regime and liability correct for Kenyan fixtures | All doc 10 §5 cases pass | TX-01..TX-13 | **Not met** |
| 15 | Consulting money flows are atomic and tied to one client | Invoice fault injection all-or-nothing; renamed client resolves to one id; USD invoice in AR; no double billing | CW-01, CW-03, CW-04, CW-06, CW-07, CW-09 | **Not met** |
| 16 | Migrations are tested and preserve financial position | Start versions 2, 12, 13, 38, 64 covered; pre/post snapshot diff only as allowed; failure leaves old version | 09 §2, §5, §7; LG-08 | **Partly** (versions 1, 3-11, 14-37, 39-63 covered; no position check) |

Summary: 2 Met, 2 Partly, 12 Not met.
