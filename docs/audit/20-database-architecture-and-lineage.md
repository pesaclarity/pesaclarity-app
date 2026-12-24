# 20 — Database architecture and financial data lineage

Date: 2026-12-20. Branch `ledger-phase-1` at `be142a4`. Nothing under `lib/`, `test/` or `tool/` was changed. **This is a proposal.** Every schema change in it needs the owner's approval (AGENTS.md, "Approval gates"). Nothing here is fixed.

**Question asked:** is the double-entry journal the one source of financial truth? If not, which tables compete with it, and how do we get there without a parallel engine, a universal table, or merged space databases?

**Verdict:** the journal is **sound where it is used, and bypassed in many places.** Entries balance and the posting rules are consistent. But many pages do not read it, or read part of it:

- Four tables hold money that never reaches the journal: `loan_payments`, `plan_payments`, `client_receipts` and `lent_loans.amount_minor`.
- Six tables can each claim the same client payment, and nothing stops a second claim.
- Two invoice engines read the same rows and disagree on "paid".
- Pages pick different bases for one word. "Profit", "money in", "spending", "owed to you" and "withheld" each have two to five definitions in the code.
- Three invalidation mechanisms disagree. A write to five of the tables the journal posts from leaves every journal reader stale.

Most fixes are in the query and invalidation layers. The schema work starts additive: six thin tables. Later phases consolidate 13 tables and retire 4 dead ones.

| | Count |
|---|---|
| Tables registered in `AppDatabase` | **122** (`app_database.dart:30-153`). The owner's figure of 118 is out of date. No unregistered `Table` classes; no tables made only by raw SQL |
| Schema version | **95** (`app_database.dart:159`). The owner's figure of v92 is out of date |
| Confirmed findings (merged, unique) | **43**: 11 high, 1 medium-high, 22 medium, 7 low, 2 structural |
| Of those, backed by a failing test | 34. The other 9 are confirmed by code reading, with file:line checked for this document |
| Repro tests (25 files) | **109**: **82 fail by design** (each asserts the correct result), 27 controls pass |
| Reviewer findings merged | 78 confirmed IDs from five reviewers, merged into 43 (§4). Two more (L1-4, L1-16) widen doc 19's D12 (§4.6) |
| Hypotheses | 37, in the area files (one more, L2-H6, is now confirmed as part of DB-16) |

Area files, with full inventories, matrices, ER diagrams and hypotheses:

- [T1 — core money, ledger, evidence, infrastructure (44 tables)](db/T1-core.md)
- [T2 — personal: categories, payees, loans, savings, Plan (33 tables)](db/T2-personal.md)
- [T3 — business, consulting, tax (45 tables)](db/T3-business.md)
- [L1 — personal page lineage](db/L1-personal-lineage.md)
- [L2 — business and cross-space page lineage](db/L2-business-lineage.md)

Defect IDs from doc 19 (A1–E13) are cited, never re-numbered. Where a DB finding has the same root as a doc 19 defect, it says so.

---

## 0. Method and verification

- Five reviewers each took one slice. The three table reviewers (T1–T3) split all 122 tables between them with no overlap. The two lineage reviewers (L1, L2) traced every money figure on every page and export.
- Each confirmed finding has a test that asserts the **correct** result and fails, or is marked "code" with a path I checked myself.
- Every test file was re-run one at a time at `be142a4` for this document: `flutter test --no-pub test_audit/<file>`. All 82 failures are assertion failures. None is a compile error or an exception.
- The cited code was read by hand for the top findings: DB-1, DB-3, DB-4, DB-5, DB-6, DB-7, DB-9, DB-10, DB-11, DB-13, DB-15, DB-16, DB-18, DB-31, DB-34 and DB-40, as well as the code-only findings.
- The reviewers worked at `f0b3033`. Commits `482cb84` (D3/D4) and `be142a4` (A1/A2/A4/A6/A12) landed afterwards and moved line numbers in `transactions_repository.dart` (+12 after line 219, +21 after line 388, +22 after line 1479) and `message_twins_store.dart`. This document and the area files use `be142a4` line numbers.
- All 82 failures still fail at `be142a4`. The two commits that landed after the review (D3/D4 and the dedupe fix) changed no DB or lineage result.

### Per-file results (re-run at `be142a4`)

| File | Tests | Fail | Pass | Findings |
|---|---|---|---|---|
| `db_core_constraints_test.dart` | 5 | 5 | 0 | DB-36, DB-37, DB-3 |
| `db_core_ledger_invalidation_test.dart` | 25 | 7 | 18 | DB-11, DB-14 |
| `db_core_quick_record_link_test.dart` | 1 | 1 | 0 | DB-3 |
| `db_core_transfer_pair_test.dart` | 2 | 2 | 0 | DB-10 |
| `db_personal_loans_test.dart` | 6 | 6 | 0 | DB-1, DB-28, DB-29, DB-13, DB-2 |
| `db_personal_plan_test.dart` | 13 | 12 | 1 | DB-18–21, DB-23, DB-38, DB-11, DB-12 |
| `db_biz_invalidation_test.dart` | 5 | 4 | 1 | DB-11, DB-12 |
| `db_biz_legacy_view_test.dart` | 4 | 4 | 0 | DB-6, DB-5 |
| `db_biz_receipts_test.dart` | 3 | 3 | 0 | DB-4, DB-7, DB-3 |
| `db_biz_withholding_test.dart` | 3 | 3 | 0 | DB-31, DB-32, DB-33 |
| `lin_biz_export_vs_screen_test.dart` | 1 | 1 | 0 | DB-34 |
| `lin_biz_home_received_test.dart` | 3 | 2 | 1 | DB-7 |
| `lin_biz_invalidation_test.dart` | 5 | 5 | 0 | DB-11, DB-12, DB-13 |
| `lin_biz_owed_paths_test.dart` | 4 | 3 | 1 | DB-6 |
| `lin_biz_profit_paths_test.dart` | 2 | 2 | 0 | DB-8 |
| `lin_biz_stock_value_test.dart` | 1 | 1 | 0 | DB-35 |
| `lin_biz_wht_paths_test.dart` | 4 | 3 | 1 | DB-32, DB-31 |
| `lin_personal_fuliza_visibility_test.dart` | 7 | 5 | 2 | D12 (wider reach, §4.6) |
| `lin_personal_insights_filter_test.dart` | 3 | 3 | 0 | DB-9 |
| `lin_personal_loan_interest_test.dart` | 1 | 1 | 0 | DB-16 |
| `lin_personal_money_in_test.dart` | 1 | 1 | 0 | DB-26 |
| `lin_personal_plan_payments_test.dart` | 2 | 2 | 0 | DB-18, DB-19 |
| `lin_personal_savings_interest_test.dart` | 2 | 1 | 1 | DB-25 |
| `lin_personal_stale_test.dart` | 2 | 2 | 0 | DB-15, DB-11 |
| `lin_personal_year_test.dart` | 4 | 3 | 1 | DB-24 |
| **Total** | **109** | **82** | **27** | |

By reviewer: T1 33 tests (15 fail), T2 19 (18), T3 15 (14), L1 22 (18), L2 20 (17). Each reviewer's own count matches this re-run.

---

## 1. Current ER diagram

Space isolation: there is one SQLite database per space (`space_databases.dart`), each with all 122 tables. Cross-space links are strings (`transactions.link_id` ↔ `balance_records.link_id`), never foreign keys. The diagrams show one space database.

### 1.1 Overview (money spine)

Solid lines are declared foreign keys. Dotted lines are logical links with no FK.

```mermaid
erDiagram
  ACCOUNTS ||--o{ TRANSACTIONS : account_id
  TRANSACTIONS ||--o{ TRANSACTION_PARTS : "split (cascade)"
  TRANSACTIONS |o..o| TRANSACTIONS : "transfer_pair_id (no unique, no symmetry)"
  TRANSACTIONS ||..o{ JOURNAL_ENTRIES : "source_kind=transaction, source_id"
  JOURNAL_ENTRIES ||--o{ POSTINGS : entry_id
  JOURNAL_ENTRIES |o--o{ JOURNAL_ENTRIES : "reverses (not unique)"
  ACCOUNTS ||--o{ BALANCE_RECORDS : "cross-space evidence"
  BALANCE_RECORDS ||..o{ JOURNAL_ENTRIES : "source"
  DEBTS ||--o{ LOAN_PAYMENTS : "hand repayments (never posted)"
  LENT_LOANS ||--o{ LOAN_PAYMENTS : "hand repayments (never posted)"
  DEBTS ||--o{ TRANSACTIONS : debt_id
  LENT_LOANS ||..o{ TRANSACTIONS : "lent_loan_id (no FK)"
  DEBTS ||--o{ DEBT_INTEREST_ADJUSTMENTS : "posts (adjustment)"
  RECURRING ||--o{ PLAN_PAYMENTS : "marked paid (money outside journal)"
  TRANSACTIONS ||..o{ PLAN_PAYMENTS : "matched_transaction_id (no FK)"
  SAVINGS_POCKETS ||--o{ SAVINGS_READINGS : observations
  TRANSACTIONS ||--|| SAVINGS_ENTRIES : "pocket allocation + interest rows"
  TRANSACTIONS ||..o{ QUICK_RECORDS : "transaction_id (not unique)"
  TRANSACTIONS ||--o{ SALE_PAYMENTS : transaction_id
  TRANSACTIONS ||..o{ INVOICE_PAYMENTS : "transaction_id (no FK)"
  TRANSACTIONS ||..o{ CLIENT_CREDITS : "transaction_id (no FK)"
  TRANSACTIONS ||..o{ REIMBURSABLE_EXPENSES : "transaction_id (no FK)"
  TRANSACTIONS ||--o{ TAX_PAYMENT_ALLOCATIONS : transaction_id
  INVOICES ||--o{ INVOICE_PAYMENTS : invoice_id
  INVOICES ||..o{ JOURNAL_ENTRIES : "consulting/<id>/..."
  INVOICE_PAYMENTS ||--o| WITHHELD_TAXES : invoice_payment_id
  CLIENTS ||--o{ CLIENT_RECEIPTS : "no live writer"
```

Undeclared links that matter for money:

- `journal_entries.source_id` points to `transactions`, `accounts`, `balance_records` or a consulting or adjustment row, chosen by `source_kind`.
- `postings.account` is a key string (`money:<id>`, `category:<id>`). It is not an FK.
- `lent_loans.person`, `debts.lender`, `quick_records.party` and `withheld_taxes.person` are matched to one another by `lower(trim(name))`.
- Tombstones are keyed four ways: `set_aside_messages.message_hash`, `moved_transactions.dedupe_key`, `deleted_transactions.transaction_id` and resolved `review_items`.

### 1.2 Core: evidence, journal, reconciliation

```mermaid
erDiagram
  ACCOUNTS ||--o| SACCO_DETAILS : account_id
  ACCOUNTS ||--o{ IMPORTS : account_id
  ACCOUNTS ||--o{ MOVED_TRANSACTIONS : "tombstone by dedupe_key"
  ACCOUNTS ||--o{ RECONCILIATION_EXCEPTIONS : "keyed by window"
  ACCOUNTS ||--o| ACCOUNT_RATES : account_id
  TRANSACTIONS ||--o{ TRANSACTION_TAGS : cascade
  TRANSACTIONS ||--o{ DECLINED_TRANSFERS : "out/in"
  TRANSACTIONS |o--o{ RECONCILIATION_EXCEPTIONS : resolution_transaction_id
  SET_ASIDE_MESSAGES ||..o{ TRANSACTIONS : "message_hash"
  REVIEW_ITEMS ||..o{ TRANSACTIONS : "message_hash"
  DELETED_TRANSACTIONS ||..|| TRANSACTIONS : "snapshot json"
  JOURNAL_DIRTY ||..|| ACCOUNTS : "account_id (trigger queue)"
  PERIOD_CLOSES ||..o{ JOURNAL_ENTRIES : "snapshot_json"
  RATE_SNAPSHOTS ||..o{ POSTINGS : "rate at post time"
  FX_SNAPSHOTS ||--o{ INVOICES : fx_snapshot_id
```

### 1.3 Personal: loans, savings, Plan

```mermaid
erDiagram
  PAYEES ||--o{ PAYEE_IDENTIFIERS : payee_id
  PAYEES ||--o{ DEBTS : payee_id
  PAYEES ||..o{ LENT_LOANS : "person = name"
  CATEGORIES ||--o{ RECURRING : category_id
  CATEGORIES ||--o{ BUDGET_MOVES : "from/to"
  CATEGORIES ||--o{ BUDGET_PARTS : category_id
  CATEGORIES ||--o{ BUDGET_ARCHIVES : category_id
  CATEGORIES ||--o{ BUDGET_SNAPSHOTS : "unique (month, category) fails for NULL"
  DEBTS ||--o{ DEBT_INSTALMENTS : debt_id
  DEBTS ||--o{ RECURRING : "debt_id (re-inferred on save)"
  ACCOUNTS ||--o{ SAVINGS_POCKETS : account_id
  SAVINGS_POCKETS ||--o| GOALS : saved_in_pocket_id
  SAVINGS_READINGS ||..o{ SAVINGS_ENTRIES : "interest derived, unlinked"
  RECURRING ||--o{ BILL_PARTS : recurring_id
  ACCOUNTS ||..o{ PLAN_PAYMENTS : "account_id (no FK)"
  TRANSACTIONS ||--o{ LEAKAGE_ASSESSMENTS : transaction_id
  CATEGORIES ||..o{ SPENDING_PRIORITIES : "polymorphic target"
```

### 1.4 Business: retail, consulting, tax

```mermaid
erDiagram
  SALES ||--o{ SALE_LINES : sale_id
  SALES ||--o{ SALE_PAYMENTS : sale_id
  LENT_LOANS ||--o{ SALE_PAYMENTS : "credit sale"
  ITEMS ||--o{ STOCK_MOVES : item_id
  CLIENTS ||--o{ INVOICES : client_id
  INVOICES ||--o{ INVOICE_LINES : invoice_id
  INVOICES ||--o{ INVOICE_WRITE_OFFS : invoice_id
  INVOICES ||--o{ CREDIT_NOTES : "dead table"
  INVOICE_PAYMENTS ||--o| INVOICE_PAYMENTS : "reverses_id (not unique)"
  CLIENTS ||--o{ CLIENT_CREDITS : client_id
  CLIENTS ||--o{ HOUR_ENTRIES : client_id
  HOUR_ENTRIES ||--o| CLIENT_RECEIPT_ENTRIES : hour_entry_id
  CLIENT_RECEIPTS ||--o{ CLIENT_RECEIPT_ENTRIES : receipt_id
  REIMBURSABLE_EXPENSES ||--o| EXPENSE_ALLOCATIONS : expense_id
  INVOICE_LINES ||--o{ EXPENSE_ALLOCATIONS : invoice_line_id
  TAX_OBLIGATIONS ||--o{ TAX_PAYMENT_ALLOCATIONS : obligation_id
  TAX_OBLIGATIONS ||--o{ TAX_OBLIGATION_AMENDMENTS : obligation_id
  INVOICES ||..o| SALES : "sale_id (no FK): legacy credit sale"
  HOUR_ENTRIES ||..o| INVOICES : "invoice_id (no FK)"
```

Full per-domain diagrams with column detail are in T1 §2, T2 §3 and T3 §1.

---

## 2. Table inventory summary

Each table gets one primary class. Tables with two roles are counted once, by the role that drives the recommendation. The full rows (purpose, money columns, constraints, writes, reads, overlap) are in T1 §1, T2 §2 and T3 §2.

### 2.1 By class

| Class | Core (T1) | Personal (T2) | Business (T3) | Total | Examples |
|---|---|---|---|---|---|
| Authoritative source record | 2 | 4 | 7 | **13** | Accounts, Transactions, Payees, Debts (terms), Invoices, StockMoves, HourEntries |
| External financial evidence | 8 | 1 | 4 | **13** | BalanceRecords, Imports, ReviewItems, SavingsReadings, WithheldTaxes, EtimsDocuments |
| Operational / workflow | 12 | 4 | 6 | **22** | QuickRecords, PlanPayments, Sales, Tabs, ReconciliationExceptions |
| Accounting posting (or posting source) | 2 | 1 | 2 | **5** | JournalEntries, Postings, DebtInterestAdjustments, InvoiceWriteOffs, ClientCredits |
| Relationship / allocation | 3 | 3 | 6 | **12** | TransactionParts, SavingsEntries, SalePayments, InvoicePayments, TaxPaymentAllocations |
| Derived projection / cache | 2 | 2 | 0 | **4** | JournalDirty, DailyAmounts, LeakageAssessments, Subscriptions |
| Immutable historical snapshot | 3 | 3 | 3 | **9** | PeriodCloses, FxSnapshots, BudgetSnapshots, TaxObligations, DayCloses |
| Configuration | 10 | 14 | 14 | **38** | Categories, Recurring, Budget*, Contracts, BillingRates, AppSettings |
| Legacy / redundant | 2 | 1 | 3 | **6** | ParserPacks, ShareSeen, LoanPayments, ClientReceipts, CreditNotes, CreditNoteLines |
| **Total** | **44** | **33** | **45** | **122** | |

Tables with a second role worth naming: `items` holds configuration plus a persisted stock cache; `debts` and `lent_loans` hold terms plus a second money ledger; `app_settings` holds configuration plus hidden ledger state (rates, own-move answers, carried arrears, the rainy day fund).

### 2.2 By recommendation

| Recommendation | Count | Tables |
|---|---|---|
| **Retain** | **99** | About 25 of them gain additive constraints (unique, FK, CHECK) or a column. See §6 |
| **Consolidate** | **13** | Absorbed, then retired: DeletedTransactions, MovedTransactions, SetAsideMessages (→ `evidence`); DeclinedTransfers (→ `pair_evidence`); ReconciliationExceptions (→ `reconciliation_items`); LoanPayments, ClientReceipts (→ `money_allocations`). Kept, with their money role moved out: SaccoDetails (shares → observations), QuickRecords, SalePayments, InvoicePayments (claims → `money_allocations`), WithheldTaxes (evidence only), SavingsEntries (interest and correction rows → reconciliation postings) |
| **Derive** | **6** | The table stays but its money becomes a journal projection: Debts (owed), LentLoans (outstanding), PlanPayments (status only), Subscriptions (cache), Items (stock value), DailyAmounts (labelled snapshot) |
| **Retire** | **4** | ParserPacks, ShareSeen, CreditNotes, CreditNoteLines. Nothing in `lib/` reads or writes them (DB-40) |

**New tables proposed: 6**, all thin: `evidence`, `pair_evidence`, `pending_settlements`, `balance_observations`, `reconciliation_items`, `money_allocations` (§5).

**Net count after the last phase:** 122 − 4 retired − 7 absorbed + 6 new = **117**. The count is not the goal. What matters is that each money fact ends up with one owner.

---

## 3. Page → metric → source lineage (condensed)

Basis key:
- **J**: the stored journal through `JournalRepository.entries()`, including adjustment entries.
- **JB**: `readJournal` / `JournalBalances`. This is the journal **without** adjustment entries (`journal_repository.dart:858-862`), with Track Fuliza applied (`:1452`).
- **R**: the role path over transactions (`roleOf`, `spendingOf`, `incomeOf`), with no journal.
- **LL**: ledger level, meaning every inflow or outflow.
- **Reg**: a register table's own arithmetic.
- **O**: an operational table read directly.
- **C**: consulting read-time Books (`InvoiceAccount`).

Full matrices, with provider, domain function, repository, tables, scope and refresh for each widget, are in L1 §1 (personal, about 60 rows) and L2 §1 (business and exports, 41 rows).

| Page | Metric | Basis | Source | Same metric elsewhere | Finding |
|---|---|---|---|---|---|
| Home | Money in / out | J (+ hand interest R) | `homePeriodViewProvider` → `InOut.of` | Insights chart (R), Your year (LL), Ask (R) | DB-24, DB-26, DB-27 |
| Home | On hand | JB + transit walk | `onHandProvider` | Safe to spend `_onHand`, Until next money | E13, DB-15 |
| Home | Safe to spend | R spend + Reg budget + JB On hand | `safeToSpendTodayProvider` | Plan left (J + Reg) | E9, DB-15 (§7.4) |
| Home (business) | Profit this month | J accrual | `businessProfitProvider` | Pay yourself sheet (R cash) | DB-8 |
| Home (business) | Clients owe | O (legacy rules) | `invoicesProvider` / `owedTotals` | Consulting Home (C), Books (J) | DB-6 |
| Home | Financial health | J + JB + Reg | `healthIndexProvider` (whole payments) | Plan (split parts) | DB-22 |
| Activity | Week in/out | J, account filter keeps journal | `activityJournalProvider` | Insights with filter (R) | DB-9 |
| Balances | Held / wallet / Fuliza owed | JB | `balancesOverviewProvider` | Debts Fuliza (Msg) | D12 (§4.6), D5 |
| Insights | Summary, chart, findings, look back, priorities | J, **R once any account is picked** | `_filtered` (`insights_providers.dart:71-82`) | Activity (J) | DB-9 |
| Insights | Money in chart | R `incomeOf` | `spending_charts.dart:277` | Home money in (J) | DB-26 |
| Insights | Patterns, On repeat, priority buckets | R only | `spending_patterns.dart:71,138,215` | Insights summary (J) | DB-27 |
| Plan | Actual per category | J + `plan_payments` (Reg) | `MonthReview.of` (`month_plan.dart:345`) | Insights spending (J), notifications (R) | DB-18, DB-19, DB-22 |
| Plan | Budget alert notification | R, no marked-paid | `reminders_controller.dart:172-180` | In-app alert (J + Reg) | DB-22 |
| Goals | Net worth | JB accounts + Reg debts and lending | `goalsOverviewProvider` | Journal balance sheet | E8, D11, DB-1 |
| Debts | Owed per loan | Reg (4 formulas) | `_toDebt`, `owedOn`, journal Borrowed | Net worth, SACCO | DB-1, DB-2, DB-30 |
| Lending | Owed to you | Reg | `lent()` | Books Owed to you (J) | DB-1, DB-28, DB-29 |
| Savings | Interest, balance | Reg readings | `settleAccount` | Home income (J rows from `_settle`) | DB-25 |
| Your year | In, out, kept | LL, no currency filter | `YearFigures.of` | Σ Home months | DB-24 |
| Your year (business) | Invoice paid on | O via sales and loan payments | `wrapInvoices` | Consulting `InvoiceAccount` | DB-6 |
| Books / Money | Profit, balance sheet, sales today | J | `booksProvider` | Pay yourself (R), Stock screen (O) | DB-8, DB-35 |
| Books / Money | Cash book | JB + txn lines, `openings(betweenSpaces:true)` | `cashBookProvider` | Report export `openings()` | DB-34 |
| Consulting Home | Outstanding / aging | C | `InvoiceAccount` | Business Home (O), Books (J) | DB-6, DB-5 |
| Consulting Home | Received this month | O, `client_receipts` only | `receivedBetween` | Invoice payments (C), journal cash | DB-7 |
| Tax | Income, turnover, profit | J (accrual) | `taxFigures` | P&L | DB-31; hypothesis L2-H3 |
| Tax | Withheld | J, `JournalSource.withheld` only | `tax_providers.dart:174-180` | Books WHT credit (J) | DB-32 |
| Tax | Withheld list | O, legacy rows only | `TaxRepository.withheld` | Consulting Home WHT | DB-32 |
| Stock / report | Stock value | O cache | `Item.valueMinor` | Balance sheet Stock (J) | DB-35 |
| Export | Business report cash book | JB + lines, `openings()` | `reportCashBookProvider` | Money screen | DB-34 |
| Export | Firefly, share sync | transactions only | triggers | Books (J) | hypothesis L2-H9 |
| Ask | Spent / money out / money in | R, own definitions | `engine.dart:1883-1893` | Home (J) | DB-27 |

**Reconciliation status:** no page filters or flags figures by evidence status. The exceptions are `OnHand.known` and Safe to spend, which return null on an unanchored account. Not yet sorted appears only as its own card.

---

## 4. Confirmed inconsistencies

Severity follows doc 19: money at stake, and how silently it happens. "Merges" lists the reviewer IDs. Tests are in `test_audit/`. Locations are under `lib/src/`.

### 4.1 One economic event held as several monetary records

| ID | Sev. | Finding | Location | Repro | Impact | Merges |
|---|---|---|---|---|---|---|
| DB-1 | High | A hand repayment on a loan, borrowed or lent, writes `loan_payments` only. Principal never posts and no account moves | `data/repositories/debts_repository.dart:272-289`, `lending_repository.dart:146-157`; `domain/books/adjustment_postings.dart:84-97` posts only the interest part | `db_personal_loans_test` L1, L2 | Borrowed 100,000 is repaid 20,000 by hand: register 80,000, journal **100,000**. Lent 10,000 with 4,000 repaid: register 6,000, journal 10,000. The schema root of D9; confirms D-H4 | T2-1, T2-2 |
| DB-2 | High | A SACCO check-off writes inferred repayments as fact, **when the Debts screen is read** | `data/repositories/sacco_links.dart:402-428`, called from `features/debts/application/debts_overview_provider.dart:144` | `db_personal_loans_test` L6 | Opening Debts inserts **3** `loan_payments` with no evidence and no inferred flag. Register 90,000; journal unchanged. Breaks doc 19 I13 | T2-6 |
| DB-3 | High | One transaction can be claimed by several operational records. Each claim writes its own money | `data/repositories/quick_records_repository.dart:466-472, 658-693`; `consulting_billing_repository.dart:2442` (`_takenFrom` checks only `invoice_payments` and `client_credits`) | `db_core_quick_record_link_test`; `db_core_constraints_test` "one transaction settles at most one quick record"; `db_biz_receipts_test` T3-R3 | "Customer paid" twice on one KES 500 receipt: **repaid 1,000, with 2 links**. One KES 100,000 receipt is both a Sell sale of 100,000 and an invoice payment of 100,000 | C-T1-9, T3-R3, T2-23 |
| DB-4 | High | A consulting allocation on a transaction filed as Customer payments relieves Owed to you twice | `domain/books/books.dart:479-490` (role credits Owed to you); `domain/consulting/billing/books_journal.dart:125-152` (`replaceLinkedIncome` swaps income lines only) | `db_biz_receipts_test` T3-R1 | Owed to you **−100,000**, Payments to match **+100,000** (expected 0 and 0) | T3-R1 |
| DB-5 | High | The background invoice matcher settles consulting invoices by first word of the name and exact amount. It writes `on_sale` with no sale, so the next receipt of the same amount settles the invoice again | `features/invoices/application/invoice_providers.dart:300-384`; `domain/documents/invoice_payment.dart:346` | `db_biz_legacy_view_test` T3-L3 | **2 payments; Owed to you −100,000** | T3-L3 |
| DB-6 | High | The legacy invoice readers count discarded drafts as open and reversal rows as payments. They never see consulting payments | `invoice_providers.dart:66-105`; `data/repositories/invoices_repository.dart:228-236` (`all()`, no status filter), `:257-289` (`payments()` includes reversals); `year_review_queries.dart:11-63` | `db_biz_legacy_view_test` T3-L1, L2, L4; `lin_biz_owed_paths_test` ×3 | Business Home "clients owe" shows 0 after a bounced payment; Books show 100,000. Part payment then reversal: 20,000 vs 100,000. A voided draft is counted as owed. Your year never marks a consulting invoice paid | T3-L1, T3-L2, T3-L4, L2-2, L2-12 |
| DB-7 | High | Consulting Home "Received this month" reads only `client_receipts`. Its only writer, `payOutsideInvoice`, has no caller in `lib/` | `features/consulting/application/home_providers.dart:100` → `consulting_billing_repository.dart:1758-1772`; writer `:1282` | `db_biz_receipts_test` T3-R2; `lin_biz_home_received_test` ×2 | An invoice paid in full shows "Nothing received yet this month" | T3-R2, L2-1 |
| DB-8 | High | "Profit this month" means Books on accrual on Home, and the role path on cash in the Pay yourself sheet. Both use the same label | `features/home/presentation/home_screen.dart:729-742` vs `features/sales/presentation/records_sheets.dart:963` → `domain/spaces/space_summary.dart:51-129` | `lin_biz_profit_paths_test` ×2 | Unpaid invoice of 100,000: 100,000 vs 0. An October invoice paid in November: 0 vs 100,000. Same root as E-H5 | L2-6, L2-7 |
| DB-9 | High | Insights switches from the journal to the role path when any account is picked, even every account | `features/insights/application/insights_providers.dart:71-82` | `lin_personal_insights_filter_test` ×3 | Same records, picking the only account: November fees 31.00 → **1.00**, December 0 → **30.00**. Activity keeps the journal under an account filter, so the two disagree | L1-1 |
| DB-10 | High | `match()` pairs an inflow that is already paired and leaves the old partner one-sided. No unique index on `transfer_pair_id` | `data/repositories/transactions_repository.dart:920-933`; `data/database/tables.dart:717` | `db_core_transfer_pair_test` ×2 | Two outflows of 1,000 matched to one inflow: journal ownTransfers **+1,000 forever**. Same family as C1 and C6 | C-T1-3, C-T1-4 |

### 4.2 Invalidation, snapshots and partial journal reads

| ID | Sev. | Finding | Location | Repro | Impact | Merges |
|---|---|---|---|---|---|---|
| DB-11 | High | Five journal inputs are missing from `ledgerTableUpdates`: `client_credits`, `debt_interest_adjustments`, `fx_snapshots`, `invoice_write_offs`, `reimbursable_expenses` | `transactions_repository.dart:1531-1575` vs `consulting_journal.dart:33-40`, `books_adjustments_journal.dart:29-42` | `db_core_ledger_invalidation_test` (6); `db_personal_plan_test` P6a; `db_biz_invalidation_test` I1–I3; `lin_biz_invalidation_test` (2); `lin_personal_stale_test` test 2 | After a write-off, Books still show Owed to you 100,000 and Bad debt 0. After an interest adjustment, net worth and Debts show the old debt. Stale until an unrelated ledger write | C-T1-1, T2-12 (P6a), T3-I1, T3-I2, T3-I3, L2-8, L1-8 |
| DB-12 | Medium | Other money-bearing tables also fire no refresh: `goals`, `budget_moves`, `budget_parts`, `budget_archives`, `client_receipts`, `expense_allocations`, `tax_obligations`, `tax_payment_allocations`, `tax_obligation_amendments`, `day_closes`, `period_closes`, `reconciliation_exceptions`, `etims_documents`. `refreshPlan` invalidates only part of the consumers | same list; `features/plan/application/plan_providers.dart:374-389` | `db_personal_plan_test` P6b–e; `db_biz_invalidation_test` I4; `lin_biz_invalidation_test` "money-bearing business tables" | Safe to spend's day-to-day budget, Until next money, Health and the tax obligations stay stale after a plan or tax edit | T2-12 (P6b–e), T3-I4, L2-8, L1-15 |
| DB-13 | Med-high | `JournalKeeper` follows only 6 tables. Adjustment and consulting postings wait for a read or an unrelated write. `closeMonth` reads `balances()` without a sync | `data/repositories/journal_repository.dart:1322-1334`, `:877-896`; `features/balances/application/ledger_controls_actions.dart:86-89` | `db_personal_loans_test` L5; `lin_biz_invalidation_test` "keeper posts consulting writes", "a month closed after issuing an invoice holds its receivable" | A month closed after an invoice is issued snapshots **no** receivable. The snapshot is stored (PeriodCloses) | T2-5, L2-9 |
| DB-14 | Medium | Shared-space apply writes `transactions` and `accounts` with `customStatement`, which notifies no stream | `data/repositories/share_repository.dart:1646-1665` (also 1437, 1522, 1529, 1691) | `db_core_ledger_invalidation_test` "a transaction that arrives from another member" | A member's new payment is stored. Home, Activity and the journal generation stay stale. The other raw-SQL writers (`sacco_links`, `account_edits:222`, the category merge) are hypothesis H-T1-1 | C-T1-2 |
| DB-15 | Medium | Safe to spend reads the rainy day fund with `ref.read`, so a fund move leaves its On hand stale | `features/home/application/safe_to_spend_provider.dart:84` | `lin_personal_stale_test` test 1 | Home On hand 15,000; Safe to spend still caps at **20,000**. The fix changes the value (input only, §7.4) | L1-5 |
| DB-16 | Medium | `JournalRepository.read()` drops every adjustment entry. Every `readJournal` reader therefore misses interest adjustments, credit sales, stock and legacy withholding | `journal_repository.dart:858-862` (`adjustmentSources`) | `lin_personal_loan_interest_test` | A 10,000 interest adjustment raises the debt and posts loan interest, but Home December money out is **0**. JB Borrowed and Owed to you ≠ Books | L1-9, T2-16, L2-H6 |
| DB-17 | Medium | Providers write while building: `matchWaiting` (plan_payments), `takeCheckOffs` (loan_payments), `raiseLeakage`, `daily_amounts`, carried arrears | `plan_providers.dart:205`; `debts_overview_provider.dart:144`; `features/home/application/home_safe_provider.dart:68`; `insights_providers.dart:104` | code | Opening a page changes financial state and bumps the generation for every other page (DB-2, DB-19) | T2-19, L1-14 |

### 4.3 Personal figures

| ID | Sev. | Finding | Location | Repro | Impact | Merges |
|---|---|---|---|---|---|---|
| DB-18 | Medium | A bill marked paid adds to Plan actuals with no journal entry | `domain/plan/month_plan.dart:345` | `db_personal_plan_test` P4; `lin_personal_plan_payments_test` test 1 | Plan Rent 32,000; Insights, Home and Books Rent 0. Breaks invariant 08 §4.4 | T2-10, L1-3 (A) |
| DB-19 | Medium | A marked-paid bill is "matched" to any payment of the same amount within ±3 days, in any category | `data/repositories/plan_payments_repository.dart:189-251` | `db_personal_plan_test` P1; `lin_personal_plan_payments_test` test 2 | An unrelated 32,000 phone purchase consumes the rent mark. Rent actual **0** and an arrear is carried | T2-7, L1-3 (B) |
| DB-20 | Medium | A waiting mark-paid and the real payment more than 3 days apart are counted twice | `domain/plan/plan_payment.dart:26` (`planMatchDays = 3`) | `db_personal_plan_test` P2 | Rent actual **64,000** against one 32,000 bill; no possible duplicate is raised | T2-8 |
| DB-21 | Medium | Deleting the matched transaction leaves the plan payment matched to nothing | `tables.dart:2954` (`matched_transaction_id`: no FK, no trigger) | `db_personal_plan_test` P3 | The bill becomes silently unpaid | T2-9 |
| DB-22 | Medium | Budget actuals are computed four ways. Notifications use no journal and no marked-paid; Health uses whole payments instead of split parts | `features/reminders/application/reminders_controller.dart:172-180`; `features/home/application/health_index_provider.dart:52-56` | code | The in-app alert says rent is paid; the notification says 0% used | L1-10, L1-13 |
| DB-23 | Medium | A category merge leaves `budget_moves` and `budget_archives` on the archived category | `data/repositories/category_controls_repository.dart:23-40` | `db_personal_plan_test` P5 | Target planned 10,000 instead of 8,000 | T2-11 |
| DB-24 | Medium | Your year counts at ledger level. Loans, Fuliza draws and savings count as money in and out | `domain/wrapped/year_figures.dart:72-90` | `lin_personal_year_test` ×3 | Money in 71,000 vs Σ Home months 50,000; kept 85% vs 91%. Confirms E-H7; extends E10 | L1-2 |
| DB-25 | Medium | Savings interest is held twice: in the readings settlement and in the transaction row that `_settle` wrote. Reclassifying the row splits them | `domain/savings/savings_account.dart:253`; `data/repositories/savings_links.dart:1263-1300` | `lin_personal_savings_interest_test` | The person files the interest as an own move: Home income 0; the Savings screen still shows **150** | L1-6 |
| DB-26 | Low | The Insights "Money in" chart uses `incomeOf`, not Home's money in | `domain/insights/spending_charts.dart:274-283` | `lin_personal_money_in_test` | Home 52,000; Insights 50,000 | L1-7 |
| DB-27 | Medium | Insights mixes rules within one screen, and Ask has its own definitions of "spent", "money out" and "money in" | `domain/priorities/spending_priorities.dart:120`; `domain/insights/spending_patterns.dart:71,138,215`; `domain/insights/month_look_back.dart:58,67`; `domain/ask/engine.dart:1883-1893` | code | Priority buckets (R) do not reconcile with Financial costs (J). Ask's "spent" is gross | L1-11, L1-12 |
| DB-28 | Medium | `lent_loans.amount_minor` is typed apart from the lending transaction, and a mismatch is not refused | `data/repositories/loan_links_repository.dart:77-103` | `db_personal_loans_test` L3 | Register 12,000; journal 10,000 | T2-3 |
| DB-29 | Medium | An over-repayment is capped in the register but not in the journal | `lending_repository.dart:65-91` vs `domain/books/books.dart:528-533` | `db_personal_loans_test` L4 | Register 0; journal Owed to you **−5,000**. Same family as D10 | T2-4 |
| DB-30 | Medium | Four "owed" formulas for one loan: `_toDebt`, `owedOn`, journal Borrowed and net worth | `debts_repository.dart:581-591`; `sacco_links.dart:433-454` | code | `owedOn` ignores the interest part and adjustments, and caps check-offs with them | T2-15 |

### 4.4 Business figures

| ID | Sev. | Finding | Location | Repro | Impact | Merges |
|---|---|---|---|---|---|---|
| DB-31 | Medium | Legacy withholding posts Dr Tax (expense). Consulting withholding posts Dr Withholding tax credit (asset) | `domain/books/adjustment_postings.dart:148-158` | `db_biz_withholding_test` T3-W1; `lin_biz_wht_paths_test` "legacy WHT is a tax credit too" | P&L costs 5,000 too high on the legacy path. TX-12 is still present on this path | T3-W1, L2-5 |
| DB-32 | Medium | The Tax screen's withheld figure and withheld list omit consulting withholding | `features/tax/application/tax_providers.dart:174-180`; `data/repositories/tax_repository.dart:90-104` | `db_biz_withholding_test` T3-W2; `lin_biz_wht_paths_test` ×2 | Income tax still to pay is overstated by 5,000. Two screens each show half the withholding | T3-W2, L2-3, L2-4 |
| DB-33 | Medium | Legacy withholding relieves the oldest debt of anyone with the same name, not its own invoice | `quick_records_repository.dart:658-694` | `db_biz_withholding_test` T3-W3 | Loan 1 is relieved instead of invoice 2's loan | T3-W3 |
| DB-34 | Medium | The report export's cash book drops the owner's accounts that the Money screen shows | `features/business_insights/application/business_report_providers.dart:221` vs `features/books/application/cash_book_providers.dart:23-25` | `lin_biz_export_vs_screen_test` | Screen money in 5,000; exported 3,000 | L2-10 |
| DB-35 | Low | Stock value on the Stock screen (cached `items`) differs from balance-sheet Stock (Σ moves) | `domain/stock/stock.dart:56` vs `adjustment_postings.dart:181-201` | `lin_biz_stock_value_test` | 0.33 vs 0.36 after ten small counts. The gap grows with each fractional move | L2-11 |

### 4.5 Schema integrity and structure

| ID | Sev. | Finding | Location | Repro | Impact | Merges |
|---|---|---|---|---|---|---|
| DB-36 | Medium | A journal entry can be reversed twice, and postings can be edited in place | `tables.dart:872-873` (no unique on `reverses`), `:900-914` | `db_core_constraints_test` ×2 | A second reversal of 250 leaves −250 in spending. Decision 0018 ("never edit a posting") is not enforced. Latent: no code path found that does either | C-T1-5, C-T1-6 |
| DB-37 | Low | A negative transaction amount is accepted, and `transactions.lent_loan_id` has no FK | `tables.dart:608-609, 660` | `db_core_constraints_test` ×2 | An outflow of −100 reads as money in. A dangling loan id moves the row out of spending | C-T1-7, C-T1-8 |
| DB-38 | Low | Plan keys hold only in the app: a live duplicate `plan_payments` row is accepted, and `budget_snapshots` is not unique for a NULL category | `tables.dart:2954`, `:1062-1064` | `db_personal_plan_test` P7, P8 | Duplicate rows are possible from sync, restore or a race | T2-13, T2-14 |
| DB-39 | Low | `imports.reconciliation_gap_minor` is computed once at import and never refreshed | `features/statements/application/statement_importer.dart:449` (write), `:61` (read) | code | History shows a 400 gap after the missing line is added | C-T1-10 |
| DB-40 | Low | Dead tables: `parser_packs`, `share_seen`, `credit_notes`, `credit_note_lines`. Dead engines: `ConsultingBillingRepository.position()` and `journal()` | `tables.dart:1099, 2204, 2691, 2707`; `consulting_billing_repository.dart:1443, 1515` | code (no reads or writes in `lib/` beyond creation and one delete) | A credit-note row arriving by restore or sync would be silently ignored. `journal()` is a second read-time journal that only tests use | C-T1-11, T3 §2 |
| DB-41 | Structural | Four tombstone mechanisms with four keys: message hash, dedupe key, id snapshot and resolved review item | `tables.dart:819, 1119, 1163, 1180` | structural | Root of A13. Moves, merges and deletes cannot be undone uniformly. Since `be142a4`, a second code-less dedupe key gets an order-dependent `\|#n` suffix, so `moved_transactions` keyed by dedupe key is weaker still (hypothesis) | C-T1-12 |
| DB-42 | Structural | At least seven places store an exchange rate: `app_settings 'currency.rates'`, `rate_snapshots`, `transactions.fx_rate_micros`, `transactions.tax_kes_rate_micros`, `postings.rate_micros`, `fx_snapshots`, `preferred_fx_rates` (and `invoices.fx_rate_micros`) | `data/repositories/stored_currency.dart:13`; `tables.dart:622, 632, 913, 1866, 2623, 2660` | structural | One day's rate can differ between the converter, a posting and a tax figure. C7 is the lossy part | C-T1-13 |
| DB-43 | Low | Register hygiene. `transactions.goal_id` has no writer that sets a new value. A payee merge deletes the former payee, so its `split_rules` cascade away, and split hard-deletes the merge row. Carried arrears are stored twice. "Marked paid" has two meanings. `recurring.debt_id` is re-inferred by name on every save | `goals_repository.dart:210`, `transaction_edits.dart:572`; `payee_merges_repository.dart:233, 459`; `plan_repository.dart:786, 701`; `month_plan.dart:274` | code | Low money impact, but each is a second truth or an irreversible change | T2-17, T2-18, T2-20, T2-21, T2-22 |

### 4.6 Doc 19 defects with a wider reach than recorded

Not re-numbered. Each fix belongs to the doc 19 ID.

| Doc 19 ID | What the DB and lineage review adds | Evidence |
|---|---|---|
| D12 | Track Fuliza hides the liability on **five tested pages**, not two: Home On hand, Goals net worth, Debts, Balances and M-Pesa family "after debts". By reading, Safe to spend, Until next money and the cash flow forecast are affected too. The access fee stays in money out. Outside `readJournal`, `fulizaShown` defaults to true, so period close and Ask fees disagree with the screens | `lin_personal_fuliza_visibility_test`: 5 fail, 2 pass (L1-4, L1-16) |
| D9, D14, E8, D11 | DB-1, DB-28, DB-29 and DB-30 are the table-level root: the registers own money the journal never sees | T2 §1 |
| E1, E2 | `transactions.other_balance_minor` is copied into `savings_readings`, and `savings_entries` interest rows are transactions made by settlement. DB-25 shows the result after a reclassification | T1 §1, T2 #21–22 |
| E10, A9, A11 | DB-24 shows Your year also counts loans, draws and savings as in and out | `lin_personal_year_test` |
| E13, E3 | DB-15 adds a fourth way On hand goes stale (fund via `ref.read`) | `lin_personal_stale_test` |
| B1, B4, B13 | `reconciliation_exceptions` keyed by window cannot follow the journal's `balanceDifference` entries. A `written_off` answer posts nothing (hypothesis H-T1-6) | T1 §5 |
| C1, C6 | DB-10: hand `match()` also corrupts existing pairs. Own-move answers still live in `app_settings` | `db_core_transfer_pair_test` |
| TX-12 (doc 04) | Still present on the legacy withholding path (DB-31) | `db_biz_withholding_test` |

### 4.7 Where the landed P0 fixes intersect

| P0 fix (landed) | Intersection |
|---|---|
| B8, C5, C6, B12 (guess leads, `58ad40f`) | DB-10: `match()` still writes an own-move answer to `app_settings` when `remember` is true. The proposed `pair_evidence` (§5) gives the person-confirmed status its own column, so that answer no longer needs a settings blob |
| E1 (savings interest, `f0b3033`) | DB-25 still fails after the fix: the fix stops *creating* income from messages, but interest is still held in two places. `savings_entries` interest rows and `savings_readings` remain the two owners. `reconciliation_items` (§5) is the table-level follow-up |
| D3, D4 (Fuliza pairing by code, `482cb84`; `LedgerEntry.receiptNo`) | The receipt code now reaches the domain. `evidence` and `pair_evidence` (§5) would store it as an identity key, so Fuliza pairing and transfer pairing share one rule. No DB test changed result |
| A1, A2, A4, A6, A12 (dedupe, `be142a4`) | The unique `(account_id, dedupe_key)` index is kept by adding `\|#n` to code-less keys. Identity is now "printed code, else message hash", which is the `evidence` table's key rule, still held in columns. `moved_transactions` (keyed by dedupe key) did not change with it (DB-41) |

---

## 5. Target ER diagram

**Principle:** the journal owns every money amount. Registers own terms, schedules and identity. Operational rows reference a transaction or a journal entry, and **never hold a monetary effect of their own**. Space databases stay separate. There is no universal table and no second posting engine.

`[NEW]` marks a new table and `[ALTER]` a changed table. Each is a schema change that needs approval.

```mermaid
erDiagram
  ACCOUNTS ||--o{ TRANSACTIONS : account_id
  TRANSACTIONS ||--o{ EVIDENCE : "transaction_id [NEW]"
  EVIDENCE }o--o| REVIEW_ITEMS : message_hash
  TRANSACTIONS ||--o{ TRANSACTION_PARTS : "category allocation (sum = amount)"
  TRANSACTIONS ||--o{ MONEY_ALLOCATIONS : "transaction_id [NEW] (sum <= amount)"
  MONEY_ALLOCATIONS }o--o| INVOICE_PAYMENTS : "invoice (FX detail)"
  MONEY_ALLOCATIONS }o--o| SALE_PAYMENTS : "sale (method)"
  MONEY_ALLOCATIONS }o--o| QUICK_RECORDS : "quick record"
  MONEY_ALLOCATIONS }o--o| CLIENT_CREDITS : "credit"
  MONEY_ALLOCATIONS }o--o| REIMBURSABLE_EXPENSES : "expense"
  MONEY_ALLOCATIONS }o--o| TAX_PAYMENT_ALLOCATIONS : "obligation"
  MONEY_ALLOCATIONS }o--o| DEBTS : "loan settlement"
  MONEY_ALLOCATIONS }o--o| LENT_LOANS : "loan settlement"
  MONEY_ALLOCATIONS }o--o| PLAN_PAYMENTS : "bill paid by txn"
  MONEY_ALLOCATIONS }o--o| CLIENT_RECEIPT_ENTRIES : "hours paid outside invoice"
  TRANSACTIONS ||--o{ PAIR_EVIDENCE : "out/in [NEW]"
  TRANSACTIONS ||--o| PENDING_SETTLEMENTS : "outflow_id [NEW]"
  ACCOUNTS ||--o{ BALANCE_OBSERVATIONS : "account_id [NEW]"
  DEBTS ||--o{ BALANCE_OBSERVATIONS : "debt_id (lender statement)"
  TRANSACTIONS |o--o{ BALANCE_OBSERVATIONS : "printed on"
  SAVINGS_POCKETS ||--o{ SAVINGS_READINGS : "observations [ALTER: source_transaction_id, gap_is_interest nullable]"
  BALANCE_OBSERVATIONS ||--o{ RECONCILIATION_ITEMS : "from/to [NEW]"
  SAVINGS_READINGS ||--o{ RECONCILIATION_ITEMS : "from/to"
  RECONCILIATION_ITEMS |o--o| JOURNAL_ENTRIES : "posted only when evidenced or confirmed"
  JOURNAL_ENTRIES ||--o{ POSTINGS : "entry_id (immutable)"
  JOURNAL_ENTRIES |o--o| JOURNAL_ENTRIES : "reverses UNIQUE [ALTER]"
  DEBTS ||..o{ POSTINGS : "Borrowed(debtId) sub-ledger"
  LENT_LOANS ||..o{ POSTINGS : "OwedToYou(loanId) sub-ledger"
  INVOICES ||--o{ INVOICE_PAYMENTS : "one dialect [ALTER: kind NOT NULL, reverses_id UNIQUE]"
  INVOICE_PAYMENTS ||--o| WITHHELD_TAXES : "certificate evidence only [ALTER]"
  INVOICES ||--o{ INVOICE_WRITE_OFFS : "kind: write_off | credit_note [ALTER]"
  EVIDENCE {
    int id PK
    text kind
    text key UK
    int transaction_id
    text state
    text space_id
    text snapshot_json
  }
  PAIR_EVIDENCE {
    int outflow_id
    int inflow_id
    text status
    text reason
  }
  PENDING_SETTLEMENTS {
    int outflow_id PK
    int to_account_id
    text status
    datetime expires_at
  }
  BALANCE_OBSERVATIONS {
    int id PK
    int account_id
    int debt_id
    datetime at
    int balance_minor
    text kind
    int transaction_id
    int import_id
  }
  RECONCILIATION_ITEMS {
    int id PK
    text subject
    int from_obs
    int to_obs
    int amount_minor
    text status
    int journal_entry_id
    text reason
  }
  MONEY_ALLOCATIONS {
    int id PK
    int transaction_id FK
    text target_kind
    int target_id
    int amount_minor
    text request_id UK
    int reverses_id UK
    datetime undone_at
  }
```

The six new tables, and what each replaces:

| New table | Replaces / absorbs | Fixes |
|---|---|---|
| `evidence` | SetAsideMessages, MovedTransactions, DeletedTransactions (the snapshot moves into `snapshot_json`), `twin_message_hash`; identity columns of Transactions and BalanceRecords, kept read-only for one release | A13, DB-41 (doc 19 §6.2) |
| `pair_evidence` | DeclinedTransfers. Only `proven_code`, `proven_account` or `person_confirmed` pairs set `transfer_pair_id`, which gets a partial unique index and a symmetry trigger | C1, C8, DB-10 (doc 19 §6.3) |
| `pending_settlements` | `transferAccountId` waits and "waiting for the bank" | C3, C4 |
| `balance_observations` | The five checkpoint columns on Transactions, `imports.closing`, `debts.balance_minor`/`balance_as_of` (which become a view of the latest row), and SACCO shares | E1 root, E5, D15 |
| `reconciliation_items` | ReconciliationExceptions; T2's proposed `savings_reconciliations` and `debt_balance_observations` interest are folded in. One item per unexplained segment, keyed to observations and to the journal entry that posts it | B1, B4, B13, E1, E2, D15 |
| `money_allocations` | Claims on a transaction scattered across sale_payments, quick_records, invoice_payments, client_credits, reimbursable_expenses, tax_payment_allocations and client_receipts. Also absorbs LoanPayments rows that name a transaction. Those tables keep their operational columns and reference `money_allocation_id` | DB-1, DB-3, DB-4, DB-5, DB-7 |

**Money with no transaction** (a hand loan repayment from cash outside the app, a bill paid outside the app). Two options, for the owner to choose (§11, decision 3):

- (a) **Recommended.** It becomes a transaction on an "Outside the app" money account (kind `external`, evidence `userAsserted`), and the allocation points at it. One posting engine, one row per event.
- (b) It stays a status with no money. The page labels the difference.

This replaces T2's separate `loan_settlements` design and its "paid outside app" equity entries. Those would need posting rules of their own, and a second posting path is what the owner asked to avoid.

**Journal sub-ledgers (no table):** `BookAccount.borrowed(debtId)` and `BookAccount.owedToYou(lentLoanId)` are parameterised account keys, like `category(id)`. Each debt and each off-books lent loan gets an opening entry (fixes D14). The registers read owed and outstanding from postings.

**The posting rule for allocations:** a transaction posts **only its unallocated remainder** by category. Each live allocation posts against its target's control account: Owed to you, Client credit, Recoverable, Tax payable, Borrowed(debt) or OwedToYou(loan). `replaceLinkedIncome` becomes "post the unallocated part", whatever the role. This is how DB-4 is fixed without a new engine.

---

## 6. Table-by-table recommendations (summary)

Full rows, with the reason and the doc 19 or DB link for each table, are in T1 §1, T2 §2 and T3 §2. Only tables that change are listed here. All other tables are retained as they are.

| Table | Rec. | Change | Schema? | Findings |
|---|---|---|---|---|
| Transactions | Retain | CHECK `amount_minor >= 0`; FK `lent_loan_id`; partial unique `transfer_pair_id`; identity and checkpoint columns become read-only, then move to `evidence` and `balance_observations`; retire `goal_id` | yes | DB-10, DB-37, DB-43 |
| JournalEntries | Retain | Partial unique `reverses`; immutability trigger (except `account_id`) | yes | DB-36 |
| Postings | Retain | Immutability trigger | yes | DB-36 |
| BalanceRecords | Retain | Identity into `evidence` | yes | DB-41 |
| DeletedTransactions, MovedTransactions, SetAsideMessages | Consolidate | Into `evidence` (state rows) | yes | DB-41, A13 |
| DeclinedTransfers | Consolidate | Into `pair_evidence(declined)` | yes | C1 |
| ReconciliationExceptions | Consolidate | Into `reconciliation_items` | yes | B1, B13 |
| SaccoDetails | Consolidate | Shares become dated observations; paybill and check-off stay as config | yes | E5 |
| Imports | Retain | Drop the stored gap or label it "at import"; derive the live gap | small | DB-39 |
| RateSnapshots | Retain | Absorb `app_settings 'currency.rates'`; add source and purpose; exact rates | yes | DB-42, C7 |
| QuickRecords | Consolidate | Link through `money_allocations`; unique live link | yes | DB-3 |
| AppSettings | Retain | Move ledger state out: rates, own-move answers, carried arrears, kept-aside | yes | DB-42, DB-43 |
| DailyAmounts | Derive | Label as a snapshot with its inputs version, or compute | small | DB-17 |
| LoanPayments | Consolidate | Rows with a transaction → allocations; rows without → "outside" transactions (option a); then retire | yes | DB-1, DB-2 |
| Debts | Derive | Owed from `Borrowed(debtId)`; opening entry; stated balance → observations | yes | DB-1, DB-30, D14 |
| LentLoans | Derive | Outstanding from `OwedToYou(loanId)`; amount validated against the lending transaction | yes | DB-28, DB-29 |
| DebtInterestAdjustments | Retain | Add to invalidation and keeper; link to the observation it came from | code | DB-11, DB-13 |
| SavingsEntries | Consolidate | Keep paidIn and takenOut; interest and correction → reconciliation items plus postings | yes | DB-25, E1, E2 |
| SavingsReadings | Retain | `source_transaction_id`; `gap_is_interest` nullable (unknown) | small | E1 |
| PlanPayments | Derive | Status only, or an allocation to an "outside" transaction; FK and trigger on `matched_transaction_id`; partial unique live keys; currency | yes | DB-18–21, DB-38 |
| BudgetSnapshots | Retain | Expression unique `(month, COALESCE(category_id, -1))`; `basis` column | small | DB-38 |
| BudgetItems | Retain | `frozen_minor` replaces the `plan.carried_arrears` JSON | small | DB-43 |
| Recurring | Retain | Effective-dated amount; explicit `debt_id` | small | DB-43 |
| Subscriptions | Derive | Mark as a cache of transactions | none | — |
| CategoryMergeMoves, PayeeMergeMoves | Retain | Extend the merge to budget moves, archives, revisions, priorities and split rules | code | DB-23, DB-43 |
| SalePayments | Consolidate | Claim through `money_allocations` | yes | DB-3 |
| InvoicePayments | Consolidate | One dialect: `kind` NOT NULL, `on_sale` retired, partial unique `reverses_id`, claim through allocation | yes | DB-5, DB-6 |
| WithheldTaxes | Consolidate | Certificate evidence only; `invoice_payment_id` unique; one posting rule (asset) | yes | DB-31–33 |
| ClientReceipts | Consolidate | Into `money_allocations(target=hour_receipt)` plus `client_receipt_entries`; then retire | yes | DB-7 |
| ClientCredits | Retain | Partial unique `reverses_id`; FKs; add to invalidation | yes | DB-11 |
| InvoiceWriteOffs | Retain | `kind` (write-off or credit note); one live per invoice; add to invalidation | yes | DB-11, DB-40 |
| ReimbursableExpenses | Retain | FK `transaction_id` through allocation; add to invalidation | yes | DB-3, DB-11 |
| Items | Derive | Stock and average become a rebuildable cache, checked against the Stock balance | small | DB-35 |
| Invoices, HourEntries, Milestones, RetainerSchedules, Engagements | Retain | Declare the undeclared FKs (T3 §1) in one rebuild step | yes | T3 H5 |
| ParserPacks, ShareSeen, CreditNotes, CreditNoteLines | Retire | Drop after two releases with no reads; keep in the restore path | yes | DB-40 |

### 6.1 Phase D status (schema versions 102 and 103)

Nothing below drops a table or a column. Where data moved, the old place stays and is still written for one release, or is frozen, and retires after two releases with no reads.

- **WithheldTaxes (DB-31).** Withholding once booked as Tax expense is moved to Withholding tax credit by a reversal and a repost of each such entry, both dated in the current open period; a closed period is never rewritten. The `books.withheldBookedAsTaxThrough` setting is no longer read or written.
- **RateSnapshots, AppSettings (DB-42, DB-43, C7).** Exchange rates live in `dated_rates`, one exact, dated store of integer ratios (`day` rows from `rate_snapshots`, `latest` rows from `currency.rates`), and own rates in `own_rates`. Own-move answers (`own_move_answers`), goals kept aside (`kept_aside_goals`) and turned-down likely matches (`dismissed_matches`, Plan and Debts) have tables of their own. Every reader reads the tables; `rate_snapshots` and the settings are still written beside them for one release.
- **BudgetItems (DB-43).** Carried arrears moved from the `plan.carried_arrears` JSON to `carried_arrears` (with `frozen_minor` and `left_minor`), not to a column on `budget_items`: an arrear can outlive its budget item, so it keeps the item's id without a foreign key.
- **SavingsEntries (DB-25).** Each typed balance with a gap is a `reconciliation_items` row (`savings_pocket`): resolved as interest, correction or opening, by evidence or the person, or open while a rise is unanswered. The interest and correction entries still carry the postings; moving the postings onto the items is still to do.
- **ParserPacks, ShareSeen, CreditNotes, CreditNoteLines (DB-40).** Retiring: no reads or writes in the app (the one leftover delete on `share_seen` is gone). Each is marked in `tables.dart` and in `FinancialTables`. The dead `ConsultingBillingRepository.position()` and `journal()` engines are marked retiring too; only the money audit tests call them, so they go once those tests read the journal's query layer.
- **Items (DB-35).** The stock value is read from the moves. The `stock_milli` and `average_cost_minor` writes stay: the cost each sale takes comes from the running average, not from the moves alone.

Version 103 (D1, D2, D3, D8):

- **LoanPayments, Debts, LentLoans (D2: DB-1, DB-28–30, D14).** Done for Personal spaces. Each hand repayment is a `money_allocations` row, on its transaction or `outside:loan_payment:<id>`, kept in step by triggers. Each debt and lent loan opens in the journal (`loanOpening`), and each loan's sub-ledger is read from Borrowed and Owed to you by the entry's source. A stated balance (Confirm balance, a lender's message, a SACCO update) is a `balance_observations` row. Owner decision (24 Dec 2026): wherever the lender stated a balance, Debts and every surface (the loan screen, Goals' net worth, the query layer, Ask, Plan and People, all through `DebtsRepository.debts`; exports carry no debt figure) show the lender's latest figure, worked out as version 102 did (the stated balance less principal repaid since), so no figure changes on the upgrade; a debt with no stated balance and every lent loan show the sub-ledger, which equals the register. A gap between the stated balance and the sub-ledger is one open `reconciliation_items` row per debt (`debt`), asked on the loan as "Repaid outside messages?" where the lender says less: Yes resolves it by the person (`missing_transaction`) and posts one `loanCorrection` entry (Borrowed against Paid from outside the app), dated when they answered in the open period, never in a closed one, which brings the sub-ledger to the lender's figure; No dismisses it by the person as disputed, posts nothing, and the loan shows "Your records: KES X" under the lender's figure. An open item the books come to agree with is dismissed with a reason. The stated balance is the readers' source rather than a posted opening, because an opening holding the gap would be dated at the loan's start, often in a closed month, and Yes would then have to move it out of that month. Expected journal differences only (doc 20 §8.3): Borrowed and Owed to you hold every loan's opening and hand principal, and Borrowed before the records leaves out transactions on loans that open on their own. `loan_payments` and `debts.balance_minor` stay and are still written. Not yet: Fuliza, supplier debts, a customer's credit and every Business loan still read the register; hand repayments still post against Opening balances, not an Outside the app account; per-loan account keys (`borrowed(debtId)`) are not used (the source attributes each line).
- **SalePayments, QuickRecords, InvoicePayments, ClientReceipts (D3: DB-3, DB-5–7).** Done. Each claim on a transaction is one live `money_allocations` row, kept in step by triggers; a claim that does not fit stays on its own row and still counts, so no figure moved. `invoice_payments.on_sale` is written and no longer read; `kind` is never empty (triggers, no rebuild). `client_receipts` keeps dual-write; a receipt claims on its first time entry. Not yet: the posting rule "a transaction posts only its unallocated remainder" (DB-4).
- **DeletedTransactions, MovedTransactions, SetAsideMessages, Tombstones, DeclinedTransfers (D1: DB-41, A13, C1).** Done. One `evidence` table (kinds `set_aside`, `moved`, `tombstone`, `deleted`, `declined_pair`) holds all five, kept in step by triggers; every reader reads it, and the five tables are still written. Proven pairs stay in `transfer_evidence` (version 100). Not yet: the identity columns of Transactions and BalanceRecords.
- **Transactions checkpoints, Imports, DailyAmounts, SaccoDetails, `goal_id` (D8: DB-37, DB-39, DB-17, E5, DB-43).** Partly done. Each transaction's printed and checked balance is copied into `balance_observations` (`message`, `typed`) and kept in step; the journal and the balance check still read the columns (switching them reposts every balance difference, so it waits for a replay of its own). Stopped, with reasons: the import gap is labelled "as at import" (the statement lines that gave it are not kept, so it cannot be worked out again); DailyAmounts is labelled a snapshot (working past days out again from today's records would change their verdicts, and Safe to spend may not change); SACCO shares need an observation kind (`shares`) that the version 101 CHECK on `balance_observations` refuses without a rebuild. `transactions.goal_id` is no longer read except by the space-leak repair (as a mark of the person's hand) and when a deletion is put back.

---

## 7. Shared query architecture

### 7.1 One query layer on the journal

`LedgerQueries` is one service over **the full journal** (`JournalRepository.entries(live: true)`, synced, **including** adjustment entries). It is not a second engine. It replaces page-level use of `spendingOf`, `incomeOf`, `feeOf`, the role branch of `LedgerTotals`, and register arithmetic. `roleOf` stays where it belongs: inside the journal builder (`domain/books/journal.dart`, `books.dart`), which applies the posting rules once. Every metric takes one scope object:

```dart
class FinancialScope {
  final String spaceId;            // the open space database; never cross-space
  final DateRange period;          // [from, to), Nairobi days; business day for retail
  final String currency;           // reporting currency; others converted at a dated rate or listed as unconverted
  final AccountScope accounts;     // all | tracked | dayToDay | savings | ids{...} | excludeBetweenSpaces
  final Basis basis;               // accrual (default) | cash, named on the page when cash
  final ReconFilter recon;         // all (default) | excludeInferred | verifiedOnly; open items always returned alongside
  final DateTime asOf;             // snapshot instant
}
```

**Rule: applying a filter must change the selected records, not the accounting rules.** `accounts`, `period` and `recon` narrow which postings are summed. They never switch the basis, drop a journal source, or fall back to the role path (DB-9, DB-8, DB-34). Track Fuliza is **not** a parameter. It is a widget flag (D12).

Each result carries the journal `generation` it was read at and an `incomplete` list: unknown opening, unconverted currency, open reconciliation items in scope, or inferred postings counted. Two pages can then prove they used the same snapshot.

### 7.2 Authoritative definitions

| Metric | Definition (journal) | Replaces | Call sites that switch |
|---|---|---|---|
| **Income** (personal) | Σ flows to income accounts in the period | `incomeOf`, `LedgerTotals` role branch | Insights summary, chart and look back; Your year; Ask SLM; `IncomeReclassification`; Health |
| **Money in** | Income + money awaiting a payee | `moneyInOf` | Home, Activity, week by week, Ask |
| **Revenue** (business) | −Σ operating income lines, accrual. `otherIncome` (realised FX gain, client credit released) is shown apart | `SpaceSummary` in, `taxFigures.incomeMinor` | Home all space kinds, Pay yourself, Tax |
| **Spending / expenses** | Σ flows to spending and expense accounts, split parts, refunds netted | `spendingOf` everywhere | Patterns, leakage, priority buckets, tags, big payments, Ask "spent", Your year |
| **Money out** | Spending + charges | — | Home, Activity |
| **Charges** | Σ Fees + Fuliza charges + exchange cost + loan interest (adjustment entries included) | `feeOf`, `FulizaLedger.feeOf`, `FulizaDebt.chargesIn`, `FulizaTracker` | Your year, Debts Fuliza charges, Insights Financial costs, Health |
| **Cash / wallet** | Balance of a money account at `asOf` | `walletAt`, `shownMinor` | Balances, M-Pesa family, Ask |
| **Transit** | Open `pending_settlements` (list and sum) | `waitingForBank` walk | On hand breakdown, net worth |
| **Available funds** (On hand) | Σ wallet (day-to-day ∩ tracked) − Fuliza owed − rainy day − goals kept aside − held for other spaces − pending in; per currency, or incomplete | `OnHand.at` ×3 | `onHandProvider`, Safe to spend input, Until next money, goal dips: **one provider, always `watch`** |
| **Savings and investments** | Balance of savings accounts + flow to interest income per account (evidenced only) | readings settlement, `earnedIn` | Savings screen, M-Pesa family saved and returns, Health |
| **Debt** | Fuliza owed (always) + Σ `Borrowed(debtId)`, per currency | `_toDebt`, `owedOn`, register | Debts, Goals debt progress, net worth, SACCO cap |
| **Receivables** | Balance of Owed to you, all sources, by currency. Aging from `InvoiceAccount`, reconciled to the balance | `owedTotals`, `InvoiceView.leftMinor`, `lent()` for business, `wrapInvoices` | Business Home, older Invoices, Lending, Your year |
| **Payables** | Owed to suppliers + Client credit (liability) | — | Report, Money screen |
| **Cash received from clients** | Σ debits to money accounts and Payments to match whose counter-line is a receivable, client credit or income, by original currency; reversals net. **Intentionally ≠ revenue** | `receivedBetween` | Consulting Home |
| **Withholding** | Σ debits to Withholding tax credit (both paths after the DB-31 repost); certificate status from `withheld_taxes` | `taxFigures.withheldMinor`, `TaxRepository.withheld`, `consultingWhtProvider` | Tax, Consulting Home |
| **Net worth** | Σ assets (money, savings, owed to you, transit) − Σ liabilities, converted or incomplete | `NetWorth.at` | Goals, M-Pesa family (renamed "M-Pesa net") |
| **Budget actuals** | Spending, tax, saving and debt-payment flows by category, split parts, for the month. No `plan_payments` money | `MonthReview._actualOf` + `markedPaidMinor` | Plan, notifications, Health, month close, payday checklist, alerts |
| **Safe to Spend** | Formula unchanged (`domain/budget/safe_to_spend.dart`). Inputs: available funds + day-to-day budget actuals | — | `safeToSpendTodayProvider` (§7.4) |
| **Financial health** | A composite of income, spending, budget actuals and net worth for the scored month, from one snapshot | `HealthInputs.forMonth` mixed inputs | `healthIndexProvider` |
| **Stock value** | Balance of the Stock account | `Item.valueMinor` | Stock screen, report |
| **Profit** | Accrual: revenue + other income − expenses, with tax below the line. Cash: cash received − cash paid, labelled "cash" | `SpaceSummary.profitMinor` | Home, Money, Insights, Pay yourself, Tax |

**Intentionally different metrics stay distinct and labelled:**

- income vs money in;
- spending vs money out;
- available funds vs net worth;
- revenue (accrual) vs cash received;
- week by week (day-to-day accounts only);
- Sell "today's sales" (operational; includes sales whose message has not arrived);
- "cash moved" on Your year, only if that card is kept, labelled cash flow and never "in/out";
- the Tax base (turnover vs income tax: an owner and tax-adviser decision, L2-H3).

Each gets a name on screen that no other metric uses.

### 7.3 Consistent snapshots and one invalidation source

- **One dependency list.** `financialTables` = transactions-side inputs ∪ `ConsultingJournal.dependencies` ∪ `BooksAdjustmentsJournal.dependencies` ∪ every table a money provider reads (budget structure, goals, tax obligations, `expense_allocations`, `period_closes`, `reconciliation_items`, `app_settings` money keys). It is the **single** input to `ledgerTableUpdates`, `JournalKeeper.start` and the journal `generation`. A test asserts that every table with an `amount_minor` column, or an FK into categories, debts, lent loans, recurring, invoices or transactions, is in the list or on an explicit opt-out list (fixes DB-11, DB-12, DB-13).
- **Raw-SQL writes notify.** After every `customStatement` that touches a listed table, call `notifyUpdates` (share apply, SACCO links, account edits, category merge) (DB-14).
- **Reads sync first.** `balances()` and `closeMonth` call `sync()` before reading (DB-13).
- **One snapshot per generation.** `journalAtGenerationProvider` holds the full journal, including adjustments, and every query derives from it with `ref.watch`. No money provider uses `ref.read` for an input (DB-15).
- **No writes on read.** `matchWaiting`, `takeCheckOffs`, `raiseLeakage`, `daily_amounts` and carried arrears move to write paths (ingest, an explicit refresh, the month-close job) (DB-17).
- Per-action `invalidate(invoiceRowsProvider)` workarounds go once the stream covers the tables.

### 7.4 Safe to Spend

**The formula does not change.** Only its inputs move to the shared query. Its value **will** change in these cases, and each needs the owner's approval before it ships:

| Input change | When the value moves | Finding |
|---|---|---|
| On hand read with `watch` from the one available-funds provider | after a rainy day move in the same session | DB-15 |
| Untracked accounts excluded (as Home's On hand does) | when an M-Pesa line is untracked | E13 |
| Other currencies converted or flagged | when a non-KES account exists | E3 |
| Fuliza owed always subtracted | when Track Fuliza is off | D12 |
| Transit out of available funds | when money is waiting for the bank | C3, C4 |
| Fees and Fuliza charges in day-to-day actuals (owner's choice) | every month with charges | E9 |
| Day-to-day budget refreshed on plan edits | after a budget move, part or archive | DB-12 |

---

## 8. Migration and rollback strategy

**Rules:**

- Every step is incremental, transactional, idempotent and non-destructive. Each step runs per space database through the existing per-database upgrade. Cross-space `link_id` stays a string.
- Preserve history, evidence, classifications, account identities, issued reports (period closes, budget snapshots, tax obligations, filed figures) and space isolation.
- **Unexplained changes block migration approval.**

### 8.1 Machinery (reuse what exists)

- **Backups:** `PreUpgradeCopy` takes a byte copy before the upgrade. A second explicit backup is taken before each phase that touches stored rows.
- **Before and after figures:** `UpgradeGuard` + `UpgradeFigures` (`upgrade_checks.dart`) record per-account balances, row counts and journal totals per currency. Extend them per space with:
  - each month's income, spending, charges, interest and Not yet sorted;
  - Borrowed and Owed to you, per debt and per loan;
  - register owed per loan;
  - Plan actual per category and month;
  - consulting outstanding per invoice and the legacy view per invoice;
  - net worth, On hand and the Safe to spend input;
  - the journal fingerprint (`journal_fingerprint.dart`, `tablesFingerprint`).
- **Rebuild:** `JournalRepository.backfill` (rebuild + `openGaps` + `unbalanced`).
- **Abort:** any difference not on the step's expected-difference list aborts the transaction, which rolls back whole (`app_database.dart:189-200`).

### 8.2 Order within each step

1. **Additive first.** Create the new table or constraint. Run the conflict query first, as `journalGuardConflicts` does. Rows that would break a new constraint are **parked as review items, never deleted**.
2. **Deterministic backfill.** Process tables in a fixed order and rows by id. The same inputs must give the same rows and the same fingerprint, and running the step twice changes nothing.
3. **Dual-write for one release.** Old columns and tables stay written and readable.
4. **Switch readers** behind a code flag on the reader, not a schema drop.
5. **Repost into a shadow generation** (doc 19 §7). Compare it with the snapshot and attribute every difference to a rule ID and a row id.
6. **Retire** old columns and tables only after a release with zero reads (a test greps `lib/` for reads). Keep them in the restore path.

### 8.3 Expected differences per change (anything else blocks)

| Change | Expected difference |
|---|---|
| `money_allocations` backfill | None in the journal. Any transaction whose claims sum above its amount goes to review and **blocks approval** until resolved (DB-3) |
| DB-4 rule (post unallocated remainder) | Owed to you and Payments to match change only on transactions linked to a consulting invoice **and** filed as Customer payments, each listed |
| DB-5 matcher duplicates | Second matcher-written payments (same invoice, `on_sale = 1`, invoice with `request_id`) become review items. Nothing is deleted |
| LoanPayments → allocations / outside transactions | Journal Borrowed and Owed to you fall by exactly Σ hand principal per loan. Register figures unchanged. D9 duplicates (a linked transaction on the same loan within ±2 days and ±1 KES) are listed, never merged |
| Loan openings (D14) | Journal Borrowed and Owed to you rise by the register opening amounts. Then register owed must equal the sub-ledger for every loan; any loan that differs blocks the reader switch |
| SACCO check-off rows (DB-2) | Marked `inferred`. They count for planning only once confirmed |
| Savings reconciliation items (E1, DB-25) | Income per month falls by reclassified interest, shown per month. Interest rows are kept as history and reversed in the journal, never deleted |
| Plan payments (DB-18) | Plan actuals fall by unmatched marked-paid amounts (option b), or are unchanged and become outside transactions (option a). Frozen `budget_snapshots` keep their values, with `basis = 'pre-v9x'` |
| Legacy WHT repost (DB-31) | P&L costs fall and WHT credit rises by legacy withholding, per period. **Closed and filed periods** get a dated forward adjustment with a reason, not a backdated change |
| `evidence` and `pair_evidence` | Evidence rows = distinct identity values. Pairs are preserved or downgraded (`legacy_unknown`), never added |
| Constraint additions | No money change. Offenders are parked |

### 8.4 Rollback

- In-place downgrade is unsupported (`app_database.dart:197`). Rollback restores the pre-upgrade copy, or the previous journal generation for derived-only steps.
- Review-item actions are reversed from their log.
- Steps stay additive until the readers switch, so a code rollback alone restores the old figures during dual-write.

### 8.5 Named unrecoverable cases

- `client_receipts` rows have no `transaction_id` (never written). They become unmatched receipts in reconciliation, not invented links.
- Legacy `withheld_taxes` rows with only a person name that cannot be matched deterministically go to an exception list.
- Hard-deleted payee merges (DB-43) cannot restore their `split_rules`.

---

## 9. Cross-feature acceptance tests

These extend doc 19 §9. They run against the database with real parser packs and synthetic text. Every figure is compared with an independently computed expectation, **never with app functions**.

### 9.1 Agreement matrix

For one scope (space, month, currency, all accounts, accrual), these must agree:

| Figure | Must be equal across |
|---|---|
| Income, spending, charges | Home, Activity (all accounts and each account), Insights (with and without an account pick), Your year Σ months, Ask, CSV export |
| Budget actual per category | Plan, budget notifications, Health, month close, Insights spending for the same categories |
| On hand / available funds | Home, Safe to spend input, Until next money, goal dips (net of other spaces' money) |
| Net worth | Goals = journal assets − liabilities = Balances totals ± register sub-ledgers |
| Debt per loan | Debts register = `Borrowed(debtId)`; Lending register = `OwedToYou(loanId)` |
| Profit | Home business card, Money screen, Business insights, report PDF/CSV, Pay yourself (or a labelled cash figure) |
| Receivables | Consulting Home, business Home owed card, older Invoices list, Books Owed to you, Your year paid-on, per currency |
| Cash received | Consulting Home "received" = Σ live payment allocations = Books cash debits from those allocations |
| Withholding | Tax screen withheld = Tax list = Consulting Home WHT = Books WHT credit movement |
| Stock | Stock screen = balance-sheet Stock |
| Cash book | Money screen = exported cash book |
| Savings interest | Savings screen = M-Pesa family returns = Home and Insights interest income |

### 9.2 Events that must keep the matrix green

Each event below is applied, then the full matrix is re-checked:

- an import (SMS, statement, overlapping statement);
- a manual entry, then its SMS;
- a loan repayment by message, by hand from an account, by hand from outside the app, a duplicate hand and message repayment, an overpayment, an interest adjustment, a check-off (confirmed and unconfirmed);
- an invoice issue, a payment, a part payment, a reversal, a write-off and its reversal, a credit kept, applied, refunded or released, a discarded draft, a legacy merge;
- an own transfer, a hand match, an unmatch, a re-pair of an already-paired row;
- a category edit, a category merge and its undo, a payee merge and its split;
- a reversal, a deletion and a rescan;
- a currency change (a non-KES account, a rate update);
- a space switch, and a shared-space change from another member;
- a mark-paid, a match, a deleted match;
- a stock count; a sale on the owner's line; a month close.

### 9.3 Freshness

**Every write refreshes every affected projection without a manual invalidate.** For each table in `financialTables`, a write must:

- emit on `ledgerTableUpdates`;
- poke `JournalKeeper`;
- change the journal generation;
- change `ConsultingJournal.signature()` / `BooksAdjustmentsJournal.signature()` where the table is a dependency.

A provider-level test opens Home, Insights, Plan, Books, Consulting Home and Tax, performs the write, and asserts that every listed figure changed to its expected value.

### 9.4 Exclusivity and snapshots

- A second claim on a transaction across any table is refused once its remaining amount is zero.
- A frozen month (`period_closes`, `budget_snapshots`) is byte-identical after late data. The live figure shows the difference as an explained delta.
- Two pages read at one generation return figures from the same snapshot (equal `generation` in the result).

---

## 10. Prioritised roadmap

Each phase ships with its repro tests moved from `test_audit/` to `test/` and passing. Expected values are never edited to pass. **[S]** marks a schema change that needs owner approval.

### Phase 0: queries and invalidation (no schema)

Depends on: doc 19 P0 steps 1–8 (B8/C5/C6/B12, E1, D3/D4 and A1/A2/A4/A6/A12 have landed; C2, C3/C4/C10, B2/B3/B4 and D11/D12 are still open).

1. One `financialTables` list feeding `ledgerTableUpdates`, `JournalKeeper` and the generation; `notifyUpdates` after raw SQL; `sync()` before `balances()` and `closeMonth`. Fixes DB-11, DB-12, DB-13, DB-14.
2. `ref.watch` for every money input; move writes out of providers. Fixes DB-15, DB-17.
3. Stop the legacy matcher and the legacy payment screen from touching invoices with `request_id` or a status other than issued. Legacy readers exclude consulting rows and net reversals. Fixes DB-5, DB-6.
4. Journal posts only the unallocated remainder. Fixes DB-4.
5. Consulting Home "received" from payment allocations. Tax withheld from the WHT credit account. Fixes DB-7, DB-32.
6. Insights always passes the journal, so the account pick filters records only. Report cash book uses `openings(betweenSpaces: true)`. Fixes DB-9, DB-34.
7. `match()` unpairs either side's old partner first. QuickRecords link refuses a claimed transaction (checks sale payments too). Fixes DB-10 (code part), DB-3 (code part).
8. Plan matching requires the bill's category; a possible duplicate is raised beyond 3 days; the category merge covers budget tables. Fixes DB-19, DB-20, DB-23.

### Phase 1: one query layer (no schema)

Depends on: Phase 0; doc 19 P1 steps 12–14 (net worth from the journal, period totals by entry date, one On hand).

9. `LedgerQueries` + `FinancialScope` over the full journal, including adjustments (DB-16). Switch Home, Activity, Insights, Your year, Ask, Health, Plan, notifications, Books, Tax and exports to it (DB-8, DB-22, DB-24, DB-26, DB-27).
10. Safe to Spend inputs from the shared query. **Owner decision on each value change (§7.4).**
11. D12 fix: Track Fuliza becomes a widget flag only.

### Phase 2: additive constraints [S]

Depends on: Phase 0. Can run in parallel with Phase 1.

12. Partial unique `journal_entries(reverses)`; immutability triggers on postings and journal entries; partial unique `transactions(transfer_pair_id)` with a symmetry trigger; partial unique `quick_records(transaction_id)`; partial unique `invoice_payments(reverses_id)` and `client_credits(reverses_id)`; `invoice_payments.kind` NOT NULL; plan_payments FK, trigger and live unique keys; `budget_snapshots` expression index. Fixes DB-10, DB-21, DB-36, DB-38.
13. Table-rebuild step: CHECK `amount_minor >= 0`; FK `lent_loan_id`; declared FKs from T3 §1. Fixes DB-37. **[S]**

### Phase 3: one claim table and loan sub-ledgers [S]

Depends on: Phases 1–2; doc 19 P1 step 16 (loans: D9, D10, D13, D15).

14. `money_allocations` with backfill and exceptions; sale, quick record, invoice, credit, expense, tax and client-receipt claims point at it. Fixes DB-3, DB-7. **[S]**
15. `Borrowed(debtId)` and `OwedToYou(loanId)` sub-ledgers with opening entries; LoanPayments → allocations or outside transactions; SACCO check-offs marked inferred; registers read from postings. Fixes DB-1, DB-2, DB-28, DB-29, DB-30, D14. **[S]**
16. Plan payments become status-only or outside transactions (owner's choice). Fixes DB-18. **[S]**
17. Withholding becomes evidence only, with one posting rule and a dated repost. Fixes DB-31, DB-33. **[S]**

### Phase 4: evidence, observations and reconciliation [S]

Depends on: doc 19 P2 step 18 (evidence table, reconciliation states, `pending_settlement`) and step 19 (replay and the "What changed" screen). Those **must land before any release that changes figures for existing users**.

18. `evidence` (absorbing the 3 tombstone tables) and `pair_evidence` (absorbing DeclinedTransfers). Fixes DB-41, A13, C1. **[S]**
19. `pending_settlements`. Fixes C3, C4. **[S]**
20. `balance_observations` and `reconciliation_items` (absorbing ReconciliationExceptions and savings interest rows). Fixes DB-25, DB-39, E1/E2 root, B1/B13, D15. **[S]**
21. Rates into one dated store. Fixes DB-42, C7. **[S]**

### Phase 5: retire [S]

22. Drop `parser_packs`, `share_seen`, `credit_notes`, `credit_note_lines` (or implement credit notes as a write-off `kind`). Drop the absorbed tables and the dead `position()` and `journal()` engines after two releases with no reads. Derive the `items` stock cache. Fixes DB-35, DB-40. **[S]**

---

## 11. Owner decisions

1. **Approve Phases 0 and 1.** They change no schema; they change derived figures only.
2. **Safe to Spend input changes** (§7.4): approve each, or all. The formula stays as it is.
3. **Money outside the app** (loan repayments, bills): (a) a transaction on an "Outside the app" account (recommended), or (b) status only, with the difference labelled.
4. **Schema changes:** approve Phase 2 constraints; the six new tables (`money_allocations`, `evidence`, `pair_evidence`, `pending_settlements`, `balance_observations`, `reconciliation_items`); loan sub-ledgers; and retiring the 4 dead tables. Approve each, or all.
5. **Legacy withholding repost** (DB-31): repost history with forward adjustments for filed periods, or apply the asset rule only from a date.
6. **Profit on non-business spaces** (farm, rental, household): accrual from the journal, or a labelled cash figure (DB-8).
7. **Your year:** drop the ledger-level "cash moved" card, or keep it under a cash-flow label (DB-24).
8. **Tax base:** define turnover (gross receipts, cash, operating revenue only?) and the statutory FX rate rule (L2-H1–H3). Needs the tax adviser.
9. **Credit notes:** implement them as a write-off `kind`, or retire the tables.
10. **Firefly and share sync** carry transactions only: export journal entries as well, or label them a cash ledger (L2-H9).

---

## 12. Reviewer claims corrected in consolidation

| Claim | Correction |
|---|---|
| Owner's figures: 118 tables, v92 | 122 tables, v95 |
| L2 §1 row 6: Consulting Home reads credit notes | Nothing in `lib/` reads `credit_notes` (DB-40). Removed |
| T3 §2: "retain 34; consolidate 4; derive 2; retire 2" does not add up to 45 | Re-counted per table: retain 38, consolidate 4, derive 1, retire 2 (= 45). The derive notes on `sales.total_minor` stay as retain-with-CHECK |
| T2 §2 counts mix tables, columns and JSON blobs | Re-counted per table: retain 27, consolidate 2, derive 4 (= 33). The columns and blobs are listed apart |
| T3 headline: "up to six separate monetary records" for one payment | Kept as "six tables can each record the same client payment". Four double-count routes are test-confirmed (DB-3, DB-4, DB-5, DB-31) |
| L1-6 was linked by one reader to E-H4 | E-H4 is `IncomeReclassification`, not savings. DB-25 is new; its root is shared with E1 |
| Line numbers in `transactions_repository.dart` and `message_twins_store.dart` | Updated to `be142a4` in every file |
