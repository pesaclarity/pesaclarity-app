# T2 — Personal-finance tables: inventory, lineage, ER and consolidation

> Area file for [doc 20](../20-database-architecture-and-lineage.md). The merged finding ID (DB-n) is shown next to each finding. Line numbers are at `be142a4`: commits `482cb84` and `be142a4` landed after this review and moved lines in `transactions_repository.dart` and `message_twins_store.dart`. Tests re-run at `be142a4` give the same results as recorded here.

Reviewer T2. Branch `ledger-phase-1`, schema version 95. Scope is 33 tables: categories, payees, debts, lending, savings, goals and Plan. Paths are relative to `lib/src/` unless stated. Nothing under `lib/`, `test/`, `docs/` or `tool/` was changed.

Tests: `test/data/db_personal_plan_test.dart` (13 tests) and `test/data/personal_loans_audit_test.dart` (6 tests). Each test asserts the **correct** behaviour.

- Result on 2026-12-20: **19 tests. 18 fail as designed, and 1 control passes** (P6f: `plan_payments` does refresh the ledger).
- `flutter analyze --no-pub --fatal-infos --fatal-warnings test_audit/db_personal_*` reports no issues.
- Run: `flutter test --no-pub test/data/db_personal_plan_test.dart test/data/personal_loans_audit_test.dart`.

Defects already in doc 19 are not re-reported. Where a table here is the root cause of one, its ID is cited: D9, D10, D11, D14, D15, E1, E2, E8, E9, E12, A13.

---

## 1. Verdict for this scope

The journal is not the owner of any personal liability, receivable or plan actual in this scope. Four tables hold **money of their own** that never reaches the journal:

- `loan_payments`
- `lent_loans.amount_minor`
- `debts.starting_balance_minor`
- `plan_payments.amount_minor`

A fifth table, `savings_readings`, **writes transactions**. Each screen then reads whichever of these copies is nearest:

| Screen | What it reads |
|---|---|
| Debts, Lent and borrowed | Register tables |
| Net worth | Accounts from the journal, plus debts and lending from the registers (E8) |
| Plan | Transactions, plus plan payments |
| Insights, Home, Books | Journal |

There are three results:

- The same loan has two owed figures. Tests L1–L4 show it.
- Plan's actual differs from Insights' spending for the same category and month. Test P4 shows it.
- Several financially significant tables do not refresh the shared ledger providers, or the journal keeper. Tests P6 and L5 show it.

---

## 2. Table inventory (one row per table)

The class codes:

| Code | Meaning |
|---|---|
| AUTH | authoritative source record |
| EVID | external financial evidence |
| OPS | operational or workflow record |
| POST | accounting-posting source |
| REL | relationship or allocation |
| PROJ | derived projection or cache |
| SNAP | immutable snapshot |
| CONF | configuration |
| LEG | legacy |

The recommendation codes: **R** retain, **C** consolidate, **D** derive, **X** retire.

FK means foreign key. "FK✓" lists keys that are declared. "Missing" lists what should be declared and is not.

| # | Table | Class | Purpose; money columns | Declared FK / unique; **missing** | Main writes | Main reads | Overlap / issue | Rec |
|---|---|---|---|---|---|---|---|---|
| 1 | categories | CONF | Classification tree, `incomeClass`, `isSystem`, `isDailySpending`. No money. | FK✓ `parent_id`; unique `name`, `key`. **Missing:** CHECK on one level of nesting (enforced only in the repository). | `categories_repository.dart:135,172,241`; `category_controls_repository.dart:60-106,233`; `category_seeds.dart`; migrations v12, v48, v91 (`app_database.dart:1313-1348`) | Every reader: journal (`books.dart` `BookAccount.category`), `month_plan.dart`, Insights, tax, export | `type` drives `roleOf` and so the journal. A retype or merge reposts all accounts through a trigger (`journal_repository.dart` `journal_dirty_category_update`). | R |
| 2 | category_merges | OPS (undo log) | One merge, kept so it can be undone. | FK✓ `into_id`. **Missing:** FK on `from_id`. | `category_controls_repository.dart:176,235` | Same file | — | R |
| 3 | category_merge_moves | REL (undo) | What a merge moved, as `(table.column, row_id)`. | FK✓ `merge_id` (cascade). Polymorphic, with no FK to the moved row. | `category_controls_repository.dart:194` | `undoMerge` | `_moving` (`:23-40`) leaves out `budget_moves`, `budget_archives`, `budget_revisions.category_id` and `spending_priorities(target_kind='category')`. **P5 fails.** | R (extend the list) |
| 4 | category_corrections | CONF | The person's category for a payee key. | FK✓ `category_id` (cascade); PK `payee_key`. | `category_suggestions_repository.dart:127`; `payee_merges_repository.dart:583` | `suggester.dart` | Overlaps `payees.default_category_id`: two "this payee's category" stores. | C (later) |
| 5 | category_confirmations | OPS (ML training) | Accepted or changed suggestions, as features. | FK✓ `transaction_id` (set null), `category_id`. | `category_suggestions_repository.dart:94` | Categoriser training | None on money | R |
| 6 | spending_priorities | CONF (analytic) | Basic, secondary or luxury for a target. | Unique `(target_kind, target_id, part_position)`. Polymorphic target with **no FK**: rows orphan when a transaction is deleted or a payee is merged. | `priorities_repository.dart:39,51` | Priorities screen, Insights | Never posts. Orphan cleanup is missing. | R (add cleanup triggers) |
| 7 | leakage_assessments | PROJ plus OPS state | One leak assessment per transaction component; stores `amount_minor`. | FK✓ `transaction_id` (cascade); unique `(transaction_id, component, part_position)`; CHECK `amount > 0`. | `leakage_repository.dart:95,108` | `all()`, which re-reads the current amount (`:159-200`): Insights, Health | Stored amount can drift from the transaction's fee or amount; readers cap it at the recognised amount, so this is safe. Overlaps `payees.leak_type` (42 reads). | R; C `payees.leak_type` into rules |
| 8 | leakage_events | SNAP (audit trail) | Every state change. | FK✓ (cascade) | `leakage_repository.dart:142` | Review sheet | — | R |
| 9 | payees | AUTH (counterparty identity) | Name, default category, `leak_type`, `ask_purpose`. | FK✓ `default_category_id`. | `payees_repository.dart:108,145`; `payee_merges_repository.dart:271,409-468`; `purpose_repository.dart` | `roleOf` (via category), suggester, debts matching | Identity is duplicated by name in `debts.lender`, `lent_loans.person` and `quick_records.party` (matched by lower-case name: `message_links.dart:191`, `quick_records_repository.dart:664`). | R; link registers by `payee_id` |
| 10 | payee_identifiers | AUTH (identity keys) | Phone, till or paybill numbers for a payee. | FK✓ (cascade); unique `(kind, value)`. | `payees_repository.dart:124`; merges | Ingest, debts suggestions | — | R |
| 11 | payee_merges | OPS (undo log) | "Same person?" merge. | FK✓ `payee_id`. `former_payee_id` has no FK, by design. | `payee_merges_repository.dart:219-273` | `split()` | `split()` **hard-deletes** the merge row (`:459`). `category_merges` stamps `undone_at` instead. The former payee row is deleted (`:233`), which cascades away its `split_rules`. Split cannot restore them. | R; make append-only |
| 12 | payee_merge_moves | REL (undo) | What a merge moved: identifier, transaction, debt or subscription. | FK✓ `merge_id`. | `:277` | `split()` | Does not cover `split_rules` or `spending_priorities`. | R (extend) |
| 13 | payees_apart | CONF | "Someone else" answers. | PK `(a, b)`. | `:95` | Merge suggestions | — | R |
| 14 | debts | AUTH (loan terms) **and** a second liability ledger | Lender, terms, schedule. Money: `starting_balance_minor`, `balance_minor` with `balance_as_of` (latest stated balance, overwritten in place), `minimum_payment_minor`, `planned_payment_minor`. | FK✓ `payee_id`, `next_due_transaction_id`. **Missing:** CHECK `starting_balance_minor >= 0`; no link to a journal opening entry. | `debts_repository.dart:117-223`; `loan_links_repository.dart:236` (`borrowInto`); `message_links.dart:196,220,230,280` (auto-create by lender name, overwrite the stated balance); `debt_cascade.dart:35`; `payee_merges_repository.dart:331`; migration v63 `repairDebtOrphans` | `DebtsRepository.debts()` feeds `debtsOverviewProvider`, `goalsOverviewProvider` (net worth `debtsOwedMinor`), `lendingOverviewProvider`, `debtPlanProvider`, `payday_split.dart`, `bills_calendar.dart` | Owed is computed in **four places**: `_toDebt` (`debts_repository.dart:581-591`), `owedOn` (`sacco_links.dart:433-454`, which ignores the interest part and adjustments), journal `Borrowed` (D14) and net worth (register). The starting balance is never posted (D14). The stated balance is overwritten, so the history lives only in `transactions.owed_after_minor`. | R as terms register; **D** owed from a journal sub-ledger `Borrowed(debtId)` |
| 15 | debt_instalments | CONF (schedule) | Agreed instalments on a family loan. | FK✓ (cascade). **Missing:** CHECK `amount > 0`. | `debts_repository.dart:206`; `quick_records_repository.dart:188`; `transaction_edits.dart:394,521` | `FamilyLoanStatus` | Schedule only; it is matched against payments from both stores (D9). | R |
| 16 | debt_interest_adjustments | POST (with evidence) | Dated interest from a lender-balance gap: `amount_minor`, `lender_balance_minor`, `app_balance_minor`. | FK✓ (cascade); CHECK `amount > 0`, reason. | `debts_repository.dart:390` | `BooksAdjustmentsJournal` → `adjustment_postings.dart:160-172` (Dr Loan interest / Cr Borrowed); register `_adjustedSince` | Posts only on the next unrelated sync (**L5 fails**). Not in `ledgerTableUpdates` (**P6a fails**). Left out of `JournalRepository.read()` (`journal_repository.dart:858-862`), so `JournalBalances` Borrowed (net worth, Balances) is not equal to Books Borrowed. | R; wire into keeper and invalidation |
| 17 | lent_loans | AUTH (loan terms) **and** a second receivable ledger | Person, `amount_minor`, `currency`, `lent_on`, `due_date`. | No FK from `transactions.lent_loan_id` to here (`tables.dart:661`). **Missing:** that FK. | `lending_repository.dart:122,136,168`; `loan_links_repository.dart:86` (`lend`, with the amount typed separately from the transaction); `sales_repository.dart:137,330` (credit sales); `transaction_edits.dart:516` | `lending_repository.dart:47` `lent()` feeds Lent screen, net worth `lentOutstandingMinor`, reminders; business `takeOffOwed` | The amount is stored apart from the transaction that lent it (**L3 fails**). Repayments by transaction are capped at what is owed; the journal is not capped (**L4 fails**, Owed to you −5,000). Personal loans and business customer credits share the table and are matched by name. | R as terms; **D** outstanding from `OwedToYou(loanId)` |
| 18 | loan_payments | **LEG/duplicate monetary record** | Repayments by hand on a lent loan or a debt: `amount_minor`, `interest_part_minor`. Also written by inference from SACCO check-offs, and by the business "Got paid" flow. | FK✓ both (cascade); CHECK exactly one parent. **Missing:** `transaction_id`, `from_account_id`, evidence status, idempotency key. | `debts_repository.dart:280`; `lending_repository.dart:149`; `sacco_links.dart:402-448` (`takeCheckOffs`, run from `debts_overview_provider.dart:144` on read); `quick_records_repository.dart:684` (`takeOffOwed`); `transaction_edits.dart:380,387,529` | `_repaymentsByDebt` (`debts_repository.dart:511-549`), `lent()`, `owedOn`, `year_review_queries.dart:31`, `invoices_repository.dart:245`, `handPaymentInterest` (`transactions_repository.dart:1106`, which posts only the interest, to Opening balances) | Principal never reaches the journal and moves no account (**L1, L2 fail**). Duplicates linked transactions with no guard (D9). SACCO rows are invented from the schedule (**L6 fails**). | **C** into a `loan_settlements` allocation (§6) |
| 19 | goals | CONF (earmark) | Target, `saved_minor` (typed), `saved_in_pocket_id`. | FK✓ pocket (set null); unique pocket. | `goals_repository.dart:131-211`; `savings_repository.dart:584` | `goalsOverviewProvider`, `goals_aside_providers` (On hand and Safe to spend, capped in `goals_aside.dart:140-145`) | Typed `saved_minor` is an earmark, not money: acceptable. `transactions.goal_id` (FK to here) has **no writer** in `lib/` (LEG). Kept-aside state lives in an app-settings JSON blob. Not in `ledgerTableUpdates` (**P6b fails**). | R; X `transactions.goal_id` |
| 20 | savings_pockets | CONF / REL | Pockets of a kept savings account (by paybill code). | FK✓ account (cascade); unique `(account_id, code)`. | `savings_links.dart:761-1104`; `savings_repository.dart:412,662` | Settlement, goals | — | R |
| 21 | savings_entries | REL **and** a projection flag on derived transactions | Pocket allocation per transaction, plus `kind` (paidIn, takenOut, interest, correction). | PK `transaction_id` (FK cascade); FK pocket. | `savings_links.dart:719,841,886,1139,1289`; `savings_repository.dart:648,699` | `_settled`, `isSavingsEntry`, savings screen | Interest and correction rows are transactions **made by settlement** (`savings_links.dart:1220-1300`). They have no link to the readings that justify them, and are updated or deleted in place (E1, E2). | R for paidIn and takenOut; **C** interest and correction into evidenced postings |
| 22 | savings_readings | EVID (observation) | Balance typed or printed for a pocket: `balance_minor`, `gap_is_interest` (default **true**), `from_message`. | FK✓ pocket; unique `(pocket_id, at)`. **Missing:** a source-transaction or document FK for `from_message`; a tri-state "unknown". | `savings_repository.dart:531`; `savings_links.dart:1056-1074` (from messages), `:198,211` (hard delete on undo) | `_settled` → `settleAccount` → `_settle` | An observation drives postings (E1 root): the reading wins and a transaction closes the gap. | R as evidence; stop it creating income |
| 23 | recurring | CONF (plan bill) | Name, category, `amount_minor`, frequency, `account_id`, `debt_id`. | FK✓ category, account, debt (cascade). **Missing:** currency. | `plan_repository.dart:715,739,745`; `debt_cascade.dart`; `account_edits.dart:219,282`; migration v63 | `monthPlan`, bills calendar, reminders, `upcoming_bills` | `debt_id` is re-inferred on every save (`debtRepaidBy`, `plan_repository.dart:701`). An amount edit rewrites unfrozen months' plan (only logged in `budget_revisions`). It overlaps `subscriptions` and debt instalments (calendar dedupes by **name**). | R; make effective-dated |
| 24 | subscriptions | PROJ / CONF | A tracked repeat charge: `amount_minor`, `next_date` ("as last saved"). | FK✓ payee; unique payee. **Missing:** transaction evidence link. | `subscriptions_repository.dart:60-114`; payee merge | Plan screen, bills calendar, reminders | A cached amount and date derived from transactions. Not in `ledgerTableUpdates`. | R; mark as cache |
| 25 | budget_items | CONF (plan) plus a projection (arrears) | One-offs and carried arrears: `amount_minor`, `is_paid`. | FK✓ category. | `plan_repository.dart:527` (arrears written at freeze), `:761,783`; `month_close.dart` `_leave` | `monthPlan` | Arrears are **also** stored as JSON in `app_settings 'plan.carried_arrears'` (`plan_repository.dart:786-815`). `is_paid` marks a line paid with no amount; `plan_payments` adds an amount to actuals. These are two "mark paid" meanings. | R; C arrears JSON into a column |
| 26 | budget_moves | CONF (append-only) | One-month budget move: `amount_minor`. | FK✓ both; CHECK. | `plan_repository.dart:463,477` | `monthPlan`, `_revisedBy` | Not moved by a category merge (**P5**). Not in invalidation (**P6c**). | R |
| 27 | budget_parts | CONF (effective-dated) | Subcategory split of a budget. | FK✓; CHECK. | `plan_repository.dart:325-379` | `monthPlan` | Not in invalidation (**P6e**). | R |
| 28 | budget_archives | CONF | A budget put away from a month. | FK✓. **Missing:** CHECK `from_month`. | `plan_repository.dart:393-412` | `_archivesBy` | Not moved by a merge (the merged budget reappears under the target category). Not in invalidation (**P6d**). | R |
| 29 | budget_rollovers | CONF | Show the previous month's remainder. | FK✓; CHECK. | `plan_repository.dart:240-257` | `planCarryProvider` | Display only. Not in invalidation. | R |
| 30 | budget_snapshots | SNAP | Frozen month-end planned and actual per category. | FK✓; unique `(month, category_id)`, which **does not hold for NULL** (**P7 fails**). | `plan_repository.dart:510` (insert once) | `snapshot()`, Plan's past months, `settleCarriedArrears` | Can drift from the live `MonthReview` by design. Its actual includes off-journal `plan_payments`, so it is not comparable with `period_closes.snapshot_json`. | R; fix the unique key; record the basis |
| 31 | budget_revisions | SNAP (append-only log) | Plan line amount changes: `previous_minor`, `amount_minor`. | CHECK on kind. Polymorphic `item_id`, `category_id` with no FK. | `plan_repository.dart:578` | `_revisedBy`, `revisions` | — | R |
| 32 | plan_payments | OPS **plus monetary effect outside the journal** | A bill marked paid without a transaction: `amount_minor`, `account_id`, `matched_transaction_id`, status. | FK✓ recurring (cascade), proof. **Missing:** FK on `account_id` and `matched_transaction_id`; partial unique `(recurring_id, due_on) WHERE undone_at IS NULL`; unique matched transaction; currency (**P8 fails**). | `plan_payments_repository.dart:83-288`; `matchWaiting` is called **inside** `planViewProvider` on read (`plan_providers.dart:205`) | `markedPaidMinor` feeds `MonthReview.of` (`month_plan.dart:345`), `month_close.dart`, `upcoming_bills_provider.dart:21`, reminders | Adds to Plan actuals with no journal entry (**P4**). Matched by amount and ±3 days only (**P1**). A late real payment is counted twice (**P2**). A deleted match counts nowhere (**P3**). | R as workflow; **D** its money (§6) |
| 33 | bill_parts | CONF | Parts of a Plan bill. | FK✓ recurring (cascade), category (set null). | `split_repository.dart:265` | `monthPlan` | Revisions log `bill_part`, but `_revise` is never called for parts. | R |

Counts:

| Class | Count |
|---|---|
| AUTH | 3 (payees, payee_identifiers, and debts/lent_loans as terms) |
| EVID | 1 (savings_readings) |
| OPS | 6 |
| POST | 1 (debt_interest_adjustments) |
| REL | 4 |
| PROJ | 3 (leakage_assessments, subscriptions, arrears) |
| SNAP | 3 (budget_snapshots, budget_revisions, leakage_events) |
| CONF | 13 |
| LEG / duplicate monetary | 1 table (loan_payments) and 1 column (`transactions.goal_id`) |

Some tables are counted twice because they carry two classes.

Doc 20 counts each table once, by its primary class and one recommendation: **retain 27, consolidate 2 (loan_payments, savings_entries), derive 4 (debts, lent_loans, subscriptions, plan_payments)**. The arrears JSON and `transactions.goal_id` are not tables; they are listed under DB-43.

Recommendations:

| Recommendation | Tables |
|---|---|
| Retain | 29 |
| Consolidate | 3 (loan_payments, the savings interest and correction rows, the arrears JSON) |
| Derive money from the journal | 4 (debts owed, lent_loans outstanding, plan_payments actuals, subscriptions as cache) |
| Retire | 1 column |

---

## 3. Current ER diagram (scope)

Solid lines are declared foreign keys. Dotted lines are logical links that are not declared.

```mermaid
erDiagram
  CATEGORIES ||--o{ CATEGORIES : parent_id
  CATEGORIES ||--o{ CATEGORY_MERGES : into_id
  CATEGORY_MERGES ||--o{ CATEGORY_MERGE_MOVES : merge_id
  CATEGORIES ||--o{ CATEGORY_CORRECTIONS : category_id
  CATEGORIES ||--o{ CATEGORY_CONFIRMATIONS : category_id
  TRANSACTIONS ||--o{ CATEGORY_CONFIRMATIONS : transaction_id
  TRANSACTIONS ||--o{ LEAKAGE_ASSESSMENTS : transaction_id
  LEAKAGE_ASSESSMENTS ||--o{ LEAKAGE_EVENTS : assessment_id
  CATEGORIES ||--o{ PAYEES : default_category_id
  PAYEES ||--o{ PAYEE_IDENTIFIERS : payee_id
  PAYEES ||--o{ PAYEE_MERGES : payee_id
  PAYEE_MERGES ||--o{ PAYEE_MERGE_MOVES : merge_id
  PAYEES ||--o{ DEBTS : payee_id
  TRANSACTIONS ||--o{ DEBTS : next_due_transaction_id
  DEBTS ||--o{ DEBT_INSTALMENTS : debt_id
  DEBTS ||--o{ DEBT_INTEREST_ADJUSTMENTS : debt_id
  DEBTS ||--o{ LOAN_PAYMENTS : debt_id
  LENT_LOANS ||--o{ LOAN_PAYMENTS : lent_loan_id
  DEBTS ||--o{ TRANSACTIONS : debt_id
  GOALS ||--o{ TRANSACTIONS : "goal_id (no writer)"
  CATEGORIES ||--o{ TRANSACTIONS : category_override_id
  PAYEES ||--o{ TRANSACTIONS : payee_id
  ACCOUNTS ||--o{ SAVINGS_POCKETS : account_id
  SAVINGS_POCKETS ||--o| GOALS : saved_in_pocket_id
  TRANSACTIONS ||--|| SAVINGS_ENTRIES : transaction_id
  SAVINGS_POCKETS ||--o{ SAVINGS_ENTRIES : pocket_id
  SAVINGS_POCKETS ||--o{ SAVINGS_READINGS : pocket_id
  CATEGORIES ||--o{ RECURRING : category_id
  ACCOUNTS ||--o{ RECURRING : account_id
  DEBTS ||--o{ RECURRING : "debt_id (inferred)"
  RECURRING ||--o{ BILL_PARTS : recurring_id
  RECURRING ||--o{ PLAN_PAYMENTS : recurring_id
  DOCUMENT_FILES ||--o{ PLAN_PAYMENTS : proof_document_id
  PAYEES ||--o| SUBSCRIPTIONS : payee_id
  CATEGORIES ||--o{ BUDGET_ITEMS : category_id
  CATEGORIES ||--o{ BUDGET_MOVES : "from/to"
  CATEGORIES ||--o{ BUDGET_PARTS : category_id
  CATEGORIES ||--o{ BUDGET_ARCHIVES : category_id
  CATEGORIES ||--o{ BUDGET_ROLLOVERS : category_id
  CATEGORIES ||--o{ BUDGET_SNAPSHOTS : category_id
  LENT_LOANS ||..o{ TRANSACTIONS : "lent_loan_id (no FK)"
  TRANSACTIONS ||..o{ PLAN_PAYMENTS : "matched_transaction_id (no FK)"
  ACCOUNTS ||..o{ PLAN_PAYMENTS : "account_id (no FK)"
  CATEGORIES ||..o{ CATEGORY_MERGES : "from_id (no FK)"
  CATEGORIES ||..o{ SPENDING_PRIORITIES : "target polymorphic"
  CATEGORIES ||..o{ BUDGET_REVISIONS : "category_id/item_id polymorphic"
  SAVINGS_READINGS ||..o{ SAVINGS_ENTRIES : "interest derived, unlinked"
  PAYEES ||..o{ LENT_LOANS : "person = name"
  PAYEES ||..o{ DEBTS : "lender = name"
  RECURRING ||..o{ SUBSCRIPTIONS : "dedupe by name"
```

Other undeclared links:

- Polymorphic undo links: `category_merge_moves(table_name, row_id)` and `payee_merge_moves(kind, row_id)`.
- `spending_priorities(target_kind, target_id)` has no FK.
- App-settings JSON blobs hold money state: `plan.carried_arrears` (frozen arrears), the goals kept aside (gaps and dips) and the surplus debt share.
- `sacco_details.loan_debt_id → debts` is declared, but sits in another reviewer's scope.

---

## 4. Lineage of the personal figures this scope feeds

| Figure (screen) | Provider | Repository and domain | Tables | Journal? |
|---|---|---|---|---|
| Owed per loan; Debts total; payoff plan | `debtsOverviewProvider`, `debtPlanProvider` | `DebtsRepository.debts` → `_toDebt` | debts, linked transactions, loan_payments, debt_interest_adjustments, debt_instalments | **No.** The register reads transactions, not postings. |
| SACCO loan owed / check-off cap | `sacco_providers.dart:50` | `owedOn` (`sacco_links.dart:433`) | debts, transactions, loan_payments | No; a different formula from `_toDebt` |
| Net worth: debts and lent parts | `goalsOverviewProvider` | `NetWorth.at(debtsOwedMinor, lentOutstandingMinor)` | debts register, lent_loans register | Accounts yes; debts and lending **no** (E8, D11) |
| Owed to you (Lent screen) | `lendingOverviewProvider` | `lent()` | lent_loans, loan_payments, transactions (inflows, capped) | No |
| Books Borrowed / Owed to you | `booksProvider` | `JournalRepository.entries` (including adjustments) | journal | Yes, but without hand principal or off-books loans |
| Balances / net-worth journal view | `readJournal` | `JournalRepository.read` (**excludes adjustments**) | journal | Partly |
| Plan actual per category | `planViewProvider` | `MonthReview.of` + `markedPaidByCategory` | transactions (journal parts), plan_payments | Partly: plan payments are off-journal (P4) |
| Plan frozen month | `monthCloseProvider` | `MonthSnapshot.freeze` | budget_snapshots, budget_items (arrears) | As Plan |
| Upcoming bills (Home) | `upcoming_bills_provider` | `markedPaidMinor` | recurring, plan_payments | No |
| Safe to spend day-to-day budget | `safeToSpendTodayProvider` | `dayToDayBudgetMinor` | recurring, budget_moves, budget_parts, budget_archives | n/a (planned figure). Refreshed only by `refreshPlan` (`plan_providers.dart:384-389`), not by the ledger stream. |
| Savings interest / income | Insights, Home, Health | `LedgerTotals` on transactions made by `_settle` | savings_readings → transactions + savings_entries | Yes, but the posting is invented from an observation (E1) |
| Goal saved | `goalsOverviewProvider` | `GoalsRepository.goals` | goals, or pocket (readings + entries) | No (earmark) |
| On hand less goals aside | `goals_aside_providers` | `GoalsAside` | goals + app settings | No (earmark) |

---

## 5. Confirmed inconsistencies (new; reproducible)

Each row: what is broken, where, what the test expected against what it got, and the test result.

| ID | What | Where | Expected vs actual | Test → result |
|---|---|---|---|---|
| T2-1 (DB-1) | A hand repayment of a borrowed loan never posts. The register and the journal hold different owed amounts. This is the schema root of D9 and confirms D-hypothesis H4. | `debts_repository.dart:272-289` writes `loan_payments` only; `adjustment_postings.dart:84-97` posts only `interest_part` | Family loan of 100,000 borrowed into M-Pesa; 20,000 recorded by hand. Register 80,000; journal Borrowed **100,000**; no account paid. | L1 → **fail** |
| T2-2 (DB-1) | The same for money lent | `lending_repository.dart:146-157` | Lent 10,000; 4,000 by hand. Register 6,000; journal Owed to you **10,000**. | L2 → **fail** |
| T2-3 (DB-28) | `lent_loans.amount_minor` is independent of the lending transaction | `loan_links_repository.dart:77-103` | 10,000 payment filed "I lent this" with 12,000 typed. Register 12,000; journal **10,000**; nothing refused. | L3 → **fail** |
| T2-4 (DB-29) | Over-repayment: the register caps it, the journal does not | `lending_repository.dart:65-91` (cap) against `books.dart:528-533` | 10,000 lent, 15,000 paid back. Register 0; journal Owed to you **−5,000** (an asset with a credit balance). | L4 → **fail** |
| T2-5 (DB-13) | Adjustment postings wait for an unrelated transaction | `JournalKeeper.start` follows 6 tables (`journal_repository.dart:1322-1334`); `BooksAdjustmentsJournal.dependencies` lists 12 | Interest adjustment of 150 saved: **0** interest-adjustment entries after the keeper is idle. The keeper also ignores `loan_payments`, `lent_loans`, sales and invoices (by inspection). Those tables do move the ledger generation, so their postings appear at the next journal read; `debt_interest_adjustments` moves neither (DB-11). | L5 → **fail** |
| T2-6 (DB-2) | SACCO check-off writes inferred repayments as fact, on read | `sacco_links.dart:377-428`, called from `debts_overview_provider.dart:144` | Check-off loan of 120,000 with a 10,000 instalment from September. Opening Debts writes **3** `loan_payments` rows; register 90,000; journal unchanged. There is no inferred flag. | L6 → **fail** |
| T2-7 (DB-19) | A plan payment is "matched" to an unrelated same-amount payment in another category | `plan_payments_repository.dart:202-251` (amount ±3 days, any category) | Rent marked paid 32,000, then an uncategorised 32,000 payment the next day. Rent actual **0**; an arrear will be carried. | P1 → **fail** |
| T2-8 (DB-20) | A waiting plan payment and the real payment more than 3 days apart are counted twice | `planMatchDays = 3` (`plan_payment.dart:26`); duplicates are raised only for `final` | Rent actual **64,000** against one 32,000 bill; no possible duplicate raised. | P2 → **fail** |
| T2-9 (DB-21) | Deleting the matched transaction leaves the payment matched to nothing | `matched_transaction_id` has no FK or trigger (`tables.dart:2954`) | Status `matched`, transaction 1 gone; Rent actual **0**. | P3 → **fail** |
| T2-10 (DB-18) | Plan's actual is not the journal's for the same scope | `month_plan.dart:345` seeds actuals with `markedPaidMinor` | Plan Rent 32,000; journal Rent **0** (Insights, Home, Books). | P4 → **fail** |
| T2-11 (DB-23) | A category merge leaves `budget_moves` (and `budget_archives`) on the archived category | `category_controls_repository.dart:23-40` | Merged category still has a plan line of **−2,000**; the target is planned 10,000 instead of 8,000. | P5 → **fail** |
| T2-12 (DB-11, DB-12) | Financially significant tables are missing from `ledgerTableUpdates` | `transactions_repository.dart:1531-1575` | No event for debt_interest_adjustments, goals, budget_moves, budget_archives, budget_parts (**5 fail**). Also missing by inspection: budget_rollovers, budget_snapshots, budget_revisions, subscriptions, spending_priorities, leakage_assessments. plan_payments fires (control passes). | P6a–e → **fail**; P6f → pass |
| T2-13 (DB-38) | The `budget_snapshots` unique key does not hold for Uncategorised | `tables.dart:1062-1064` | A second NULL-category row for 2026-11 is **accepted**. | P7 → **fail** |
| T2-14 (DB-38) | `plan_payments` duplicate guard exists only in the app | `plan_payments_repository.dart:44-55` | A second live row for the same bill, due date and matched transaction is **accepted**. | P8 → **fail** |

Confirmed by reading the code, with no test:

| ID | Finding | Where |
|---|---|---|
| T2-15 (DB-30) | Four owed formulas. `_toDebt` subtracts principal only, adds adjustments and floors at 0 (D10). `owedOn` subtracts the full amount, ignores the interest part and adjustments, and caps check-offs with it. Journal Borrowed (D14). Net worth uses the register. | `debts_repository.dart:581-591`; `sacco_links.dart:433-454` |
| T2-16 (DB-16) | `JournalRepository.read()` drops every adjustment source (hand interest, interest adjustments, owedBefore, credit sales). `JournalBalances` Borrowed and Owed to you therefore differ from `Books`. | `journal_repository.dart:858-862` |
| T2-17 (DB-43) | `transactions.goal_id` is an FK with no writer anywhere in `lib/`; it is only read and cleared. | `transaction_edit.dart:62`, `goals_repository.dart:211` |
| T2-18 (DB-43) | Payee merge deletes the former payee, so `split_rules` (PK payee_id, cascade) are lost; `split()` cannot restore them. `spending_priorities(payee)` orphan. `payee_merges` is hard-deleted on split. | `payee_merges_repository.dart:233,459` |
| T2-19 (DB-17) | Write-on-read. `planViewProvider` runs `matchWaiting()`, which updates `plan_payments`. `debtsOverviewProvider`, `sacco_providers` and `SaccoRepository` run `takeCheckOffs`, which inserts `loan_payments`. | `plan_providers.dart:205`; `debts_overview_provider.dart:144` |
| T2-20 (DB-43) | Carried arrears are stored twice: `budget_items` rows and the app-settings JSON `plan.carried_arrears` (frozen amounts). | `plan_repository.dart:786-815`, `month_close.dart` |
| T2-21 (DB-43) | Two meanings of "marked paid". `budget_items.is_paid` (one-offs) marks the line paid and adds nothing to actuals. `plan_payments` (recurring bills) adds its amount to actuals. | `month_plan.dart:274`; `:345` |
| T2-22 (DB-43) | `recurring.debt_id` is re-inferred on every save by name, category and amount (`debtRepaidBy`). An amount edit rewrites every unfrozen past month's live plan; `budget_revisions` only logs it, and `bill_parts` edits are never logged although the CHECK allows `bill_part`. | `plan_repository.dart:690-733`; `tables.dart:282` |
| T2-23 (DB-3) | `takeOffOwed` (business "Got paid") allocates to `lent_loans` by lower-case person name, counting only `loan_payments`. Repayments already linked by transaction are ignored, so a customer credit can be taken off twice. | `quick_records_repository.dart:657-700` |

---

## 6. Proposed target (scope)

Principle: the journal owns every money amount. Registers own terms, schedules and identity. Operational rows reference a transaction or a journal entry; they never hold a monetary effect of their own.

### 6.1 Target ER

`[+]` marks a new table or column, `[~]` a changed one, `[−]` a retired one.

```mermaid
erDiagram
  DEBTS ||--o{ LOAN_SETTLEMENTS : "debt_id [+]"
  LENT_LOANS ||--o{ LOAN_SETTLEMENTS : "lent_loan_id [+]"
  TRANSACTIONS ||--o{ LOAN_SETTLEMENTS : "transaction_id FK [+] (null = off-books)"
  ACCOUNTS ||--o{ LOAN_SETTLEMENTS : "from_account_id [+]"
  LOAN_SETTLEMENTS ||--o{ JOURNAL_ENTRIES : "JournalSource.loanSettlement [+]"
  DEBTS ||--o{ JOURNAL_ENTRIES : "opening: Borrowed(debtId) [+] (fixes D14)"
  LENT_LOANS ||--o{ JOURNAL_ENTRIES : "off-books opening: OwedToYou(loanId) [+]"
  DEBTS ||--o{ DEBT_BALANCE_OBSERVATIONS : "debt_id [+] (stated balance + source txn/doc)"
  TRANSACTIONS ||--o{ DEBT_BALANCE_OBSERVATIONS : "source_transaction_id [+]"
  DEBTS ||--o{ DEBT_INTEREST_ADJUSTMENTS : debt_id
  DEBT_INTEREST_ADJUSTMENTS ||--o| DEBT_BALANCE_OBSERVATIONS : "evidence_id [+]"
  LENT_LOANS ||--o{ TRANSACTIONS : "lent_loan_id FK [~]"
  SAVINGS_POCKETS ||--o{ SAVINGS_READINGS : pocket_id
  TRANSACTIONS ||--o{ SAVINGS_READINGS : "source_transaction_id [+] (from_message)"
  SAVINGS_READINGS ||--o{ SAVINGS_RECONCILIATIONS : "reading_from/reading_to [+]"
  SAVINGS_RECONCILIATIONS ||--o| JOURNAL_ENTRIES : "posted only when status=evidenced/confirmed [+]"
  TRANSACTIONS ||--|| SAVINGS_ENTRIES : "paidIn/takenOut only [~]"
  RECURRING ||--o{ PLAN_PAYMENTS : recurring_id
  TRANSACTIONS ||--o| PLAN_PAYMENTS : "matched_transaction_id FK SET NULL + unique live [~]"
  ACCOUNTS ||--o{ PLAN_PAYMENTS : "account_id FK [~]"
  PLAN_PAYMENTS ||--o| JOURNAL_ENTRIES : "off-books payment: Dr category / Cr Paid outside [+] (or status-only)"
  CATEGORIES ||--o{ BUDGET_SNAPSHOTS : "unique (month, coalesce(category_id,-1)) [~]"
  PERIOD_CLOSES ||--o{ BUDGET_SNAPSHOTS : "period_close_id / basis [+]"
  BUDGET_ITEMS ||--o| BUDGET_ITEMS : "frozen_minor [+] (replaces app-settings JSON)"
  GOALS ||--o| SAVINGS_POCKETS : saved_in_pocket_id
  TRANSACTIONS }o..o| GOALS : "goal_id [−]"
```

### 6.2 Table changes

> Doc 20 §5 keeps the intent of `loan_settlements` but does not add the table. A settlement that names a transaction becomes a row in the shared `money_allocations`. A settlement with no transaction becomes a transaction on an "Outside the app" account (owner decision 3), so there is no second posting path. `debt_balance_observations` is folded into `balance_observations`, and `savings_reconciliations` into `reconciliation_items`.

**`loan_settlements`** consolidates `loan_payments`. Columns:

- `id`
- `debt_id` / `lent_loan_id`, with CHECK that exactly one is set
- `transaction_id` FK (SET NULL)
- `from_account_id`, NULL meaning "money outside the app"
- `amount_minor`, `interest_part_minor`, `currency`
- `evidence` CHECK in `('message', 'statement', 'stated', 'inferred_checkoff', 'credit_sale')`
- `confirmed_at`, `duplicate_of`, `created_at`, `undone_at`

It also gets UNIQUE(`transaction_id`, `debt_id`) and UNIQUE(`transaction_id`, `lent_loan_id`) WHERE `undone_at` IS NULL.

- A row with a transaction is a pure allocation. It splits one payment across loans and sets the interest part, which moves off `transactions.interest_part_minor` later.
- A row without one posts Dr Borrowed(debt) and Loan interest / Cr `paidOutsideApp` equity, or Dr that equity / Cr OwedToYou(loan).
- An `inferred_checkoff` row is shown as inferred. It counts in planning only once confirmed, or once a salary line with a deduction is matched.
- The UI's hand payment becomes "Paid from: <account> / outside the app". When an account is chosen, a transaction is created and linked, never a bare amount. This removes T2-1, T2-2, T2-6, D9 and H4.

**Journal sub-ledgers.** `BookAccount.borrowed(debtId)` and `BookAccount.owedToYou(lentLoanId)` are parameterised accounts, in the same pattern as `category(id)`. They come with:

- an opening entry per debt from `starting_balance_minor` at `lent_on`, `balance_as_of` or the books' start (D14);
- an opening entry per off-books lent loan.

The registers then read owed and outstanding from postings. `_toDebt`, `owedOn` and `lent()` collapse into one journal query (T2-15). Net worth subtracts journal liabilities, which fixes E8 and D11 for this scope.

**`lent_loans.amount_minor`** becomes "agreed principal". It is validated on write: when a lending transaction is linked, it must equal that transaction's amount (or a sum of settlements). Otherwise it must be an off-books opening entry (T2-3). Add the FK on `transactions.lent_loan_id`. Overpayment beyond the outstanding amount posts the excess as a separate, flagged item, not Owed to you (T2-4).

**`debt_balance_observations`** is new: `debt_id`, `at`, `stated_minor`, `source` (message, statement or typed), `source_transaction_id` or `document_id`. `debts.balance_minor` and `balance_as_of` become a view of the latest row. `debt_interest_adjustments.evidence_id` references the observation, and D15 derives interest from consecutive observations.

**Savings.**

- `savings_readings` stays as evidence. `gap_is_interest` becomes nullable, meaning unknown, and `from_message` readings get `source_transaction_id`.
- New `savings_reconciliations` table: `from_reading`, `to_reading`, `gap_minor`, `status` in (unexplained, interest_evidenced, interest_confirmed, missing_flow) and `journal_entry_id`.
- Interest and corrections are posted as journal entries (`JournalSource.savingsInterest`) only when evidenced or confirmed. Otherwise the gap goes to a savings-suspense item.
- `savings_entries` keeps only paidIn and takenOut. Existing interest and correction *transactions* migrate to reconciliations plus postings, and their rows are kept as history (§7).
- Recognised interest is never updated in place; a later explanation reverses it. This removes the E1 and E2 root.

**`plan_payments`**:

- add FK `matched_transaction_id → transactions ON DELETE SET NULL`, plus a trigger that sets `status = 'waiting'` (T2-9);
- add FK on `account_id`;
- add a partial unique index `(recurring_id, due_on) WHERE undone_at IS NULL` and a unique `matched_transaction_id WHERE undone_at IS NULL` (T2-14);
- add `currency`;
- matching requires the bill's category, or recategorises the transaction with the person's tap (T2-7);
- a waiting payment plus any transaction in the bill's category for the same due period raises a possible duplicate (T2-8).

Its money becomes **one** of two options. The owner chooses which; I recommend (a).

- (a) **Status-only.** The bill shows "paid outside the app". The actual stays journal-only, and Plan labels the difference.
- (b) An explicit off-books journal entry (Dr category / Cr `paidOutsideApp`), reversed when matched.

Either way, Plan, Insights and Home agree (T2-10).

**Budget tables** keep their rows; no new table.

- Add `budget_moves`, `budget_archives`, `budget_revisions.category_id` and `spending_priorities` to the category merge, and `split_rules` and `spending_priorities` to the payee merge (T2-11, T2-18).
- `budget_snapshots`: an expression unique index on `(month, COALESCE(category_id, -1))` (T2-13), plus a `basis` column (journal generation or `period_close_id`), so a frozen month can be compared with `period_closes`.
- Carried arrears: add `budget_items.frozen_minor` and drop the app-settings JSON (T2-20).
- Merge the two "marked paid" meanings (T2-21).
- Make `recurring` amounts effective-dated (`from_month`, like `budget_parts`) and store `debt_id` explicitly (T2-22).

**Invalidation.** Two changes are needed:

- One list, `financialTables`, is the single source for `ledgerTableUpdates`, `JournalKeeper.start` and `BooksAdjustmentsJournal.dependencies`. A test asserts that every table with an `amount_minor` column, or an FK into categories, debts, lent loans or recurring, is in it or in an explicit opt-out list (T2-5, T2-12).
- Move `matchWaiting` and `takeCheckOffs` out of providers into write paths: on ingest, and on an explicit refresh (T2-19).

**Retire:** `transactions.goal_id` (after checking it is NULL everywhere, or listing what is not), and the `plan.carried_arrears` JSON.

---

## 7. Migration notes

Every step is additive and transactional. Each is guarded by the doc 09 §5 pre and post snapshot: trial balance, Borrowed and Owed to you per currency, register owed per debt and per lent loan, Plan actual per month and category, and income per month. Any difference not listed below blocks the step.

1. **Constraints first** (no money changes).
   - Partial unique indexes on `plan_payments`, after scanning for existing duplicates. Duplicates are listed for the person and nothing is deleted.
   - The `budget_snapshots` expression index, after collapsing duplicate NULL rows only when they are byte-identical. Otherwise list them.
   - FK on `transactions.lent_loan_id` after nulling orphans, with each orphan logged.
   - FK and trigger on `plan_payments.matched_transaction_id`. Rows whose transaction is gone go back to `waiting`, and Plan figures change, as an explained delta.
2. **Invalidation list.** No schema change. A test enforces it.
3. **`loan_settlements` backfill.** Copy each `loan_payments` row with `transaction_id = NULL`, `from_account_id = NULL` and `evidence = 'stated'`. SACCO check-off rows (those on payday at the start of the day, with a check-off debt) get `evidence = 'inferred_checkoff'`. Credit-sale rows from `takeOffOwed` get `evidence = 'credit_sale'`.
   - Run the D9 duplicate scan: a linked transaction on the same loan within ±2 days and ±1 KES. Set `duplicate_of` and list each for the person; nothing is deleted.
   - Keep `loan_payments` read-only for one release, then retire it.
   - Expected difference: journal Borrowed and Owed to you fall by the hand principal, and the snapshot must show exactly Σ hand principal per loan. Register figures are unchanged.
4. **Loan openings (D14).** Post one opening entry per debt and per off-books lent loan.
   - Expected difference: journal Borrowed and Owed to you rise by the register opening amounts.
   - Then assert register owed equals the journal sub-ledger for every loan. Any loan that differs is listed and blocks the switch-over of the register read.
5. **Savings reconciliations.**
   - Create a reconciliation for each existing interest and correction entry. Keep the transactions as history, marked `superseded_by_reconciliation`, and reverse them in the journal.
   - Post the reconciliation's entry only where the reading was typed with the toggle seen, or a message states the interest. Everything else becomes "unexplained".
   - Expected difference: income per month falls by the reclassified interest. Show a per-month before and after report, as in E1's migration note.
6. **Plan payments money.** For option (a): Plan actuals per month fall by the unmatched amounts that were marked paid. Frozen `budget_snapshots` keep their values; `basis` records "pre-v9x".
7. **Rollback.** Each step runs in the migration transaction with the pre and post comparison. If it fails, it throws and the database stays at the old version. A backup is taken before steps 3–5. Old tables stay until two releases have shown equal figures.

---

## 8. Hypotheses (not confirmed)

- **TH1.** Safe to spend's bills still to pay may not read `plan_payments`, while Upcoming bills and Plan do. A bill could be paid in Plan and still due in Safe to spend. Not traced.
- **TH2.** The `budget_snapshots` actual and the `period_closes.snapshot_json` totals for the same month differ: plan payments, and role against journal parts. No fixture tried.
- **TH3.** Subscriptions and Recurring are deduplicated only by name in the bills calendar. The cash-flow forecast and reminders may count a subscription that is also a Plan bill twice.
- **TH4.** `payees.leak_type` (42 reads) and `leakage_assessments` may classify the same charge differently in Insights and Health.
- **TH5.** `payBackLent` files money in as an **own transfer** when no lent loan matches the name (`loan_links_repository.dart:283-289`). An unpaired own transfer then sits in transit, which may be a label chosen to place money.
- **TH6.** `linkLoanRepayment` matches a lender by lower-case name only. Two lenders with one name share a register; renaming a debt splits it. It also invents `starting_balance = owed_after + amount`.
- **TH7.** The goals kept aside live in an app-settings JSON blob keyed by goal id, so a stale id survives a goal delete. Low impact.

---

## 9. Cross-feature acceptance tests to add (scope)

- **Loan identity.** For every debt and lent loan, the register owed equals the journal sub-ledger after each of:
  - borrow, a hand payment from an account, a hand payment from outside the app, a message repayment, a duplicate hand and message repayment;
  - an interest adjustment, a check-off (confirmed and unconfirmed), an overpayment, a currency other than KES, a loan delete, a space switch.
- **Plan equals journal.** For each category and month, under one basis, the Plan actual equals Insights spending equals Books. It holds after a mark-paid, a match, an unmatch, a deleted match, a recategorise, a category merge and its undo, and a late statement line.
- **Snapshot stability.** A frozen month's `budget_snapshots` never changes after late data. The live review's difference is shown as an explained delta.
- **Invalidation completeness.** A write to each table in `financialTables` emits on `ledgerTableUpdates`, pokes `JournalKeeper`, and changes `BooksAdjustmentsJournal.signature()` where it is a dependency.
- **Savings.** A reading never creates income without an evidenced or confirmed reconciliation. Recognised interest is reversed, never updated. Opposing pocket gaps net to zero before any classification.

---

## 10. Priority (scope)

1. Invalidation list and keeper (T2-5, T2-12). Low risk, high staleness impact.
2. `plan_payments` constraints and matching (T2-7, 8, 9, 14). Small schema change.
3. Loan sub-ledgers and openings, then `loan_settlements` (T2-1–4, T2-6, T2-15, D9, D14). Needs approval; a major schema change.
4. Savings reconciliations (E1, E2 root). Needs approval; recognised income changes.
5. Merge completeness and the snapshot key (T2-11, 13, 18). Small.
6. Arrears JSON, `is_paid` semantics, effective-dated `recurring` (T2-20–22). Low.
