# 10 — Testing strategy

Builds on what exists: `test/money_audit/` (golden month, case/month totals, refresh), `test/helpers/journal_history.dart`, hand-built migration DBs in `test/data/`, screenshot harness. Rule: expected values are written by hand and never changed to pass; failing assertions are skipped with the finding ID and un-skipped when the fix lands.

## 1. Invariant / property tests

| Invariant (08 §4) | Test | Findings |
|---|---|---|
| Every posted entry balances per currency | Property test over `postJournal` for all fixtures in `test/domain/fixtures.dart` + random transactions; `flush` throws and rolls back on unbalanced | LG-01, AR-04 |
| One live entry per source | Two concurrent `sync()` calls → one live entry | LG-04 |
| Posting idempotent | `rebuild()` twice → identical postings | LG-08 |
| Σ ΔB(a) = income − expenses + borrowing − principal − saving − lending + lending repaid | Golden month and random months | PF-01, PF-02 |
| Δ net worth = net income (no unknown opening / FX) | Golden `net worth change this month is net income` | PF-02, PF-14 |
| Debt owed + principal repaid = starting | Per debt, golden | PF-02, PF-11 |
| Journal path = role path for posted entries | Every entry, before and after `JournalKeeper.idle` | AR-01, PF-10 |
| Walked balance = journal balance at each checkpoint | Per account | AR-05 |
| FX partial withdrawals sum exactly | Many small lots, integer rounding | LG-09 |

## 2. Golden fixtures

- Personal golden month (exists): un-skip PF-01/PF-02/PF-14 as fixed (doc 13 table).
- Add: Fuliza month; unknown-opening account (PF-06); USD account + USD debt (PF-07, PF-13); unregistered loan (PF-04); no-goals low cash (PF-05).
- Business golden: credit sale, purchase, stock, restock, delete-in-later-month (LG-05/06); two opposing gaps → two open exceptions (LG-02); recategorise a closed month (LG-03).
- Consulting golden: client rename (CW-01), invoice fault injection (CW-03), USD invoice in AR (CW-04), duplicate retainer (CW-06), double hour lock (CW-07), mixed-currency suggestion (CW-09), WHT with null rate (CW-11), partial payment WHT (CW-14).

## 3. Migration tests (09 §7)

- Add drift schema snapshots (`drift_dev make-migrations`) and `SchemaVerifier` tests.
- Fill starting-version gaps **2, 12, 13, 38, 64** in `test/data/app_database_test.dart`.
- Synthetic v63/v64 fixture DB; assert pre/post snapshot equality for 09 §4.1–4.4, zero unbalanced after §4.5, idempotence, failure injection leaves old version, v60 backup restore.
- Backfill failure path (`markForRebuild`) surfaces a state, not silence (LG-08).

## 4. Cross-screen reconciliation

One fixture month, every metric function from 01 §4: Home in/out, Activity, Insights (filtered and unfiltered), Plan, My plan, safe-to-spend, cash-flow forecast, Ask, Year figures, payday, net worth. Assert equal income/spending/fees. Started on `claude/money-correctness`; extend to all role-only consumers (AR-02, AR-03).

## 5. Tax fixtures (doc 04)

| Case | Expected | Finding |
|---|---|---|
| Salon, services, 3M sales | TOT 45,000 | TX-01 |
| Consultant "Both", 3M fees, 1M costs | income tax, not TOT | TX-01 |
| Company 900k sales, 500k costs | 120,000 | TX-02 |
| USD 10,000 at 129 | +1.29M KES in sales and band | TX-03 |
| Base currency USD | tax in KES; null rate → WHT pending | TX-04, CW-11 |
| March TOT paid 25 May | allocated to March; IT payment never reduces TOT | TX-05 |
| January unpaid | still owed in March | TX-06 |
| 150k costs without eTIMS | shown as not deductible | TX-07 |
| Invoice 100,000 + VAT 16,000 | income 100,000, VAT payable 16,000 | TX-08 |
| WHT 150k vs tax 100k | credit 50k carried | TX-10 |
| Past month after band change | old figure frozen | TX-11 |
| Invoice 100,000, 5% WHT, bank 95,000 | income 100,000, AR 0, WHT receivable 5,000 | TX-12 |
| 21 Dec | next instalment in next year | TX-13 |

Each pack rule gets a test reading its `effectiveFrom` (TX-14).

## 6. Provider invalidation

Existing `totals_refresh_test.dart` pattern: change input, assert dependent provider recomputes without manual refresh. Add: rainy-day fund / `countsOnHand` change → safe-to-spend recomputes (PF-12); journal repost after auto-categorise → Home settles to journal figures (AR-09); account filter in Insights (AR-03).

## 7. CI

Money tests run on every PR touching `lib/src/domain/{ledger,books,budget,goals,tax}` or `journal_repository.dart`. Full suite `-j 2` (doc 13). Count of `PF-`/`LG-`/`TX-` skips is reported; it must only go down.
