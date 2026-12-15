# 00 — Executive summary (financial audit)

First audit: branch `claude/financial-audit`, 2026-12-11. Updated 2026-12-14 on `feat/financial-and-consulting-rehabilitation` (see `AGENTS.md`; second-round findings in doc 14, phase plan and proposals in doc 15). Synthetic data only. Detail: 01 (AR), 02 (PF), 03 (LG), 04 (TX), 05 (CW), 06 (UX); formulas 08; migrations 09; test runs 13.

**Verdict.** Day-to-day cash figures (account balances, cash, income on clean data, own transfers, dedup, Fuliza fee, reversals) are right and tested (`test/money_audit/`: 37 passed, 0 skipped, doc 13 run 1). Wrong figures cluster in four places: loans (interest, proceeds, net worth), two classification paths, a journal with no integrity controls (balance, gaps, period close, business entries not stored), and a tax screen that is an estimator rather than a fiscal model. Loan interest, bank-credited loans and P2P income were fixed in PR #612. Current suite on this branch: 4559 passed, 0 failed, 141 skipped (doc 13 run 1).

## Findings by area

| Area | Doc | Total | Critical | High | Medium | Low | PR #610 status |
|---|---|---|---|---|---|---|---|
| Architecture | 01 | 12 | 0 | 3 | 5 | 4 | AR-04 delivered; AR-08 partly |
| Personal finance | 02 | 14 | 0 | 4 | 7 | 3 | PF-05, PF-08 delivered; PF-09 deferred |
| Ledger | 03 | 12 | 0 | 5 | 5 | 2 | LG-01 delivered; LG-11 deferred |
| Fiscal / tax | 04 | 16 | 1 | 7 | 6 | 2 | none (P2P fix changes TOT base) |
| Consulting | 05 | 14 | 0 | 5 | 6 | 3 | none |
| UI/UX | 06 | 13 | 0 | 1 | 5 | 6 | none (UX-10 positive) |
| **Total** | | **81** | **1** | **25** | **34** | **20** | **4 delivered, 2 deferred** |

Status mix: most are "Verified defect"; architectural risks are AR-01/05/06/07/09/10/12, PF-04/12, LG-04/08/12, CW-01; product proposals (need owner mockups) are TX-16, CW-02/05/08/12, UX nav and UX-13.

## Top 10 by user impact

| # | ID | Why it matters |
|---|---|---|
| 1 | TX-01 | Wrong tax regime: consultant on TOT understated by ~463,600 on 3M fees; salons refused TOT |
| 2 | PF-01 | Bank-credited loan shows as income (golden: 115,000 vs 100,000); inflates health and tax base |
| 3 | PF-02 | Loan interest never an expense; debt reduced by interest (golden: debt 9,500 vs 10,000) |
| 4 | PF-05 | Safe-to-spend offered money that does not exist (delivered, PR #610) |
| 5 | TX-08 | Output VAT counted as sales; no VAT payable shown |
| 6 | TX-05 / TX-06 | KRA payments allocated by pay month; old unpaid TOT drops out of "owed" |
| 7 | AR-01 / AR-02 / PF-10 | Same month, different "spent" across Home, Plan, My plan, Ask, safe-to-spend |
| 8 | PF-04 | Unregistered loan raises net worth by the full loan |
| 9 | LG-02 | Opposing balance gaps net to zero; account shows reconciled with missing transactions |
| 10 | LG-03 / LG-05 | Past reports and filed tax periods change silently; business entries have no history |

Close behind: CW-03 (non-atomic invoice), CW-04 (USD invoices outside AR), TX-12 (WHT booking), PF-14 (opening balance as gain), CW-01 (no client entity).

## Delivered — PR #610 (`claude/money-correctness`)

| Change | Findings |
|---|---|
| Delivered: safe-to-spend capped by cash always | PF-05, AR-08 |
| Delivered: fees counted in safe-to-spend | PF-08, AR-08 |
| **Deferred:** P2P money-in and unlinked loans not income. Needs a personal/business flag on entries, which is a schema change for owner review | PF-09, LG-11 |
| Delivered: journal balance enforced on write | LG-01, AR-04 |
| Delivered: cross-screen month test | AR-02, PF-10 (partial) |

Golden test: all assertions pass on this branch (doc 13 run 1); no finding-tagged skips remain.

**Phase 2 (`claude/phase2-money`):** decisions 1-3 implemented (PF-01, PF-02, PF-03, PF-09/LG-11 for P2P, PF-14); all golden assertions pass. Interest entry UI awaits a mockup.

## Decisions needed from the owner

1. Loan interest model (PF-02/03): new `interestPartMinor` column and "Loan interest"/"Loan received" categories (pesaclarity-ml labels change too).
2. Personal/business flag on entries (schema), so the deferred P2P/unlinked-loan fix can land (PF-09, LG-11).
3. Uncategorised non-salary inflows default to neutral (`awaitingPayee`) instead of income (PF-01) — changes historic income.
4. Closed-period policy: block vs post-forward; do tax filings auto-close (LG-03, 09 §4.3).
5. Legacy unbalanced entries: auto-balance to Not yet sorted on upgrade (09 §4.5).
6. Restock semantics when business postings are stored (LG-05/06, 09 §4.1).
7. Tax: income-class per category/invoice and a prompt for existing services spaces (TX-01); scope of the fiscal model (doc 04 §4).
8. Client entity + merge UI (CW-01), credit notes (CW-08), consulting nav for mixed businesses (CW-02/UX-01), personal nav (doc 06).
9. "Your books were corrected" copy and which schema versions are supported for upgrade (09 §6, §8).

## Status on `feat/financial-and-consulting-rehabilitation` (2026-12-14)

| Item | Status | Doc |
|---|---|---|
| N01 inferred payday candidates | Fixed (domain + provider); UI prompt pending | 14 |
| N02 historical loan reconciliation | Domain done; storage approved 2026-12-14 with §A, not built yet | 14, 15 §A.2.4 |
| N03 v66 migration verification, income explanation, review queue | Verified; domain + provider done; UI pending | 14 |
| N04 savings estimates (WHT, compounding, day count, copy) | Fixed; KRA validation pending | 14 |
| Consulting billing core + October fixture + payment status | Domain/repository done (payment status apart from overdue, as-at reports, cash vs WHT/charges, runtime validation, exact FX); UI pending | 16, 12 |
| Consulting schema (clients, rates, timesheets, expenses, invoices, payments, FX, eTIMS) | Built (schema 71–79) and repository tested; screens pending; Books posting pending | 15 §B, §C, §F |
| Upgrade safety and Profile › Storage | Done (screens, tests, accessibility) | 17 |
| Ledger controls (§A) and tax engine (§D) | Approved by owner 2026-12-14; queued after consulting screens | 15 |

Owner design decisions D1–D8 are in doc 15; billing defaults 1–11 in doc 16. Mockups 01–16 approved (`docs/audit/mockups/`).
