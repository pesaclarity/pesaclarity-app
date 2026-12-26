# T3 — Business, consulting and tax tables: inventory, lineage, consolidation

> Area file for [doc 20](../20-database-architecture-and-lineage.md). The merged finding ID (DB-n) is shown next to each finding. Line numbers are at `be142a4`: commits `482cb84` and `be142a4` landed after this review and moved lines in `transactions_repository.dart` and `message_twins_store.dart`. Tests re-run at `be142a4` give the same results as recorded here.

Branch `ledger-phase-1`, schema 95. Scope: 45 tables. Nothing in `lib/` changed. Tests: `test_audit/db_biz_*_test.dart`, **15 tests: 14 fail by design (each asserts the correct behaviour), 1 control passes**. `flutter analyze --fatal-infos --fatal-warnings test_audit/db_biz_*`: clean. Synthetic data only. Prior IDs cited, not re-reported: doc 19 (A1–E13) has no consulting/invoice findings; doc 04 TX-12, doc 05 CW-03/04/08/13 are cited where they're still present.

## 0. Headline

On this part of the schema, **six tables can each record the same client payment**: `transactions`, `invoice_payments`, `quick_records(gotPaid)`, `loan_payments`, `sale_payments`, `client_credits`/`client_receipts`. Nothing holds an exclusivity constraint across them. **Two independent invoice engines** read and write the same `invoices`/`invoice_payments` rows:

- *Legacy*: `InvoicesRepository`, `invoicesProvider`, `InvoicesController._match`, credit sale plus `lent_loans`.
- *Consulting*: `ConsultingBillingRepository`, `InvoiceAccount`, `ConsultingJournal`.

They disagree on what "paid", "open" and "withheld" mean. The double-entry journal is sound when only the consulting path touches a row. It goes wrong when the legacy path, or an ordinary Customer payments category, touches the same economic event (T3-R1, T3-L3, T3-W1).

## 1. Current ER (scope)

Solid lines are declared FKs. The undeclared logical links are listed under the diagram.

```mermaid
erDiagram
  SALES ||--o{ SALE_PAYMENTS : saleId
  SALES ||--o{ SALE_LINES : saleId
  SALES ||--o{ STOCK_MOVES : saleId
  ITEMS ||--o{ STOCK_MOVES : itemId
  ITEMS ||--o{ ITEM_MEASURES : itemId
  ITEMS ||--o{ SALE_LINES : itemId
  ITEM_MEASURES ||--o{ SALE_LINES : measureId
  TABS ||--o{ TAB_LINES : tabId
  ITEMS ||--o{ TAB_LINES : itemId
  TRANSACTIONS ||--o{ SALE_PAYMENTS : transactionId
  LENT_LOANS ||--o{ SALE_PAYMENTS : lentLoanId
  QUICK_RECORDS ||--o{ STOCK_MOVES : recordId
  CLIENTS ||--o{ INVOICES : clientId
  CLIENTS ||--o{ CONTRACTS : clientId
  CLIENTS ||--o{ ENGAGEMENTS : clientId
  CLIENTS ||--o{ HOUR_ENTRIES : clientId
  CLIENTS ||--o{ BILLING_RATES : clientId
  CLIENTS ||--o{ CLIENT_CREDITS : clientId
  CLIENTS ||--o{ CLIENT_RECEIPTS : clientId
  CLIENTS ||--o{ REIMBURSABLE_EXPENSES : clientId
  CLIENTS ||--o{ WITHHELD_TAXES : clientId
  CLIENTS ||--o{ CLIENT_PACKAGE_DEFAULTS : clientId
  CLIENTS ||--o{ CLIENT_MERGES : kept_merged
  CLIENT_MERGES ||--o{ CLIENT_MERGE_MOVES : mergeId
  CLIENTS ||--o{ CLIENT_MERGE_DISMISSALS : a_b
  CONTRACTS ||--o{ CONTRACT_PROJECTS : contractId
  CONTRACTS ||--o{ HOUR_ENTRIES : contractId
  ENGAGEMENTS ||--o{ MILESTONES : engagementId
  ENGAGEMENTS ||--o{ JOB_CHANGES : engagementId
  ENGAGEMENTS ||--o{ ENGAGEMENT_PROJECTS : engagementId
  ENGAGEMENTS ||--o{ RETAINER_SCHEDULES : engagementId
  ENGAGEMENTS ||--o{ HOUR_ENTRIES : engagementId
  BILLING_RATES ||--o{ HOUR_ENTRIES : rateId
  INVOICES ||--o{ INVOICE_LINES : invoiceId
  INVOICES ||--o{ INVOICE_PAYMENTS : invoiceId
  INVOICE_PAYMENTS ||--o| INVOICE_PAYMENTS : reversesId
  INVOICE_PAYMENTS ||--o| WITHHELD_TAXES : invoicePaymentId
  INVOICES ||--o{ INVOICE_WRITE_OFFS : invoiceId
  INVOICES ||--o{ CREDIT_NOTES : invoiceId
  CREDIT_NOTES ||--o{ CREDIT_NOTE_LINES : creditNoteId
  INVOICES ||--o{ INVOICE_PACKAGE_ITEMS : invoiceId
  INVOICES ||--o{ ETIMS_DOCUMENTS : invoiceId
  FX_SNAPSHOTS ||--o{ INVOICES : fxSnapshotId
  FX_SNAPSHOTS ||--o{ INVOICE_PAYMENTS : fxSnapshotId
  CLIENT_RECEIPTS ||--o{ CLIENT_RECEIPT_ENTRIES : receiptId
  HOUR_ENTRIES ||--o| CLIENT_RECEIPT_ENTRIES : hourEntryId
  REIMBURSABLE_EXPENSES ||--o| EXPENSE_ALLOCATIONS : expenseId
  INVOICE_LINES ||--o{ EXPENSE_ALLOCATIONS : invoiceLineId
  VENDORS ||--o{ REIMBURSABLE_EXPENSES : vendorId
  DOCUMENT_FILES ||--o{ REIMBURSABLE_EXPENSES : receiptDocumentId
  DOCUMENT_FILES ||--o{ INVOICE_PACKAGE_ITEMS : documentId
  DOCUMENT_FILES ||--o{ ETIMS_DOCUMENTS : documentId
  TRANSACTIONS ||--o| ETIMS_COSTS : transactionId
  TRANSACTIONS ||--o{ TAX_PAYMENT_ALLOCATIONS : transactionId
  TAX_OBLIGATIONS ||--o{ TAX_PAYMENT_ALLOCATIONS : obligationId
  TAX_OBLIGATIONS ||--o{ TAX_OBLIGATION_AMENDMENTS : obligationId
  TAX_OBLIGATION_AMENDMENTS ||--o| TAX_OBLIGATION_AMENDMENTS : supersedesId
```

**Logical links that aren't declared** (no FK, no index unless noted):

- `invoices`: `sale_id`→sales; `pay_to_account_id`→accounts; `accounting_fx_snapshot_id`, `reimbursement_fx_snapshot_id`→fx_snapshots; `duplicate_of_id`→invoices.
- `invoice_payments`: `transaction_id`→transactions (indexed); `statutory_fx_snapshot_id`.
- `client_credits`: `transaction_id` (indexed), `invoice_id`, `payment_id`, `reverses_id`.
- `client_receipts`: `transaction_id` (never written).
- `reimbursable_expenses`: `transaction_id`, `contract_id`, `engagement_id`.
- `hour_entries`: `invoice_id`, `project_id`→contract_projects, `engagement_project_id`.
- `milestones.invoice_id`, `engagements.retention_invoice_id`, `retainer_schedules.invoice_id`. Also `invoices.bills_for` (text key `retainer:3:202612`).
- `contracts.pay_into_account_id`; `document_files.invoice_id`; `quick_records.item_id`.
- Free-text links that stay in use after `client_id` was added: `*.client` and `withheld_taxes.person`, matched to `lent_loans.person` by `lower(trim())`.

## 2. Table inventory (45)

Class codes: **A** = authoritative source, **E** = external evidence, **O** = operational/workflow, **P** = accounting posting, **R** = relationship/allocation, **D** = derived/cache, **S** = immutable snapshot, **C** = configuration, **L** = legacy/redundant. Abbreviations: `cbr` = consulting_billing_repository.dart, `ccr` = consulting_clients_repository.dart, `tr` = transactions_repository.dart. All are in `lib/src/data/repositories/` unless stated. The `ledgerTableUpdates` column records whether the table fires `ledgerChangesProvider` (`tr:1531`).

| Table | Cls | Money / purpose | Writes | Reads | Overlap / issue | ledgerTableUpdates | Rec. |
|---|---|---|---|---|---|---|---|
| sales | O | `total_minor`; Sell sale header | sales_repository:109,199,361,407; documents_repository:271 (receipt no); space_queries.dart:95 (delete on space move) | sales_repository, stock, year_review_queries:20, ask_queries | Total also in sum(sale_lines) and sum(sale_payments); revenue reaches the journal only via transactions or creditSale | yes | Retain (operational); derive `total_minor` or add a CHECK against lines |
| sale_payments | R | `amount_minor` per method; `transaction_id`, `lent_loan_id` | sales_repository:152,208,271,304 | creditSales(), linkedTransactions(), invoices_repository.paidBySale, year review | Claims a transaction with no cross-table exclusivity (**T3-R3**); `transaction_id` not unique | yes | Consolidate into a shared transaction-allocation key (§5) |
| sale_lines | O | `total_minor`, quantity | stock_repository:236 | documents, ask, stock | — | yes | Retain |
| items | C+D | `stock_milli`, `average_cost_minor` running totals | stock_repository:138,189,215,252,357 | Sell, stock, report_content | `stock_milli` and average cost are persisted aggregates of stock_moves (stock_repository:215-218), with no rebuild | yes | Retain the item; derive stock and average as a rebuildable projection |
| stock_moves | A | `cost_minor`, quantity | stock_repository:173 | stockEntries() → JournalSource.stock | Authoritative for stock postings | yes | Retain |
| item_measures | C | price, `carry` (rounding remainder) | stock_repository:276-355 | stock, tabs | `carry` is hidden mutable state | yes | Retain |
| tabs / tab_lines | O | `total_minor` per line | tabs_repository:66-111 (batch insert :72) | tabs_repository, close_day | Become a sale when paid | yes | Retain |
| contacts | C | none (phone, reminder channel) | contacts_repository:38 | People | Third party registry beside clients/vendors and lent_loans.person | no (fine) | Retain; later link to a common party id |
| day_closes | S | `expected_minor`, `counted_minor` | day_closes_repository:46 | Close day | Difference is posted as a manual transaction (sales_providers.dart:417) | no | Retain (snapshot) |
| withheld_taxes | E+L | `amount_minor`, `certificate`; `invoice_payment_id`, `client_id`, `person` | tax_repository:73 (legacy; also takeOffOwed); cbr:1152 (consulting copy); cbr:1216, tax_repository:109 (certificate) | tax_repository.withheld/bookEntries (rows with null `invoice_payment_id` only) → JournalSource.withheld; cbr.withholdings() | Same amount as `invoice_payments(kind=withheldTax).applied_minor` and as `invoices.withheld_minor`. Certificate number is here; certificate KES is on invoice_payments. Two Books treatments (**T3-W1**), tax screen blind to consulting (**T3-W2**), name-matched relief (**T3-W3**) | yes | Retain as evidence (certificate); retire it as a monetary source (§5) |
| document_files | E | blobs | documents_repository:127,141,218; plan_payments:70-154; tax_filing:57 | documents, packages, expenses | — | no (fine) | Retain |
| hour_entries | A | minutes, `rate_snapshot_minor` (+ legacy `rate_minor`) | hours_repository:75-174; cbr:210,245,791,1837-1899,2826; contracts_repository:118,139; invoices_repository:205 | unbilled/earned, invoices, timesheets | `invoice_id` is undeclared; two project columns; two rate columns; free-text client | yes | Retain; declare FKs; retire `rate_minor` after backfill |
| contracts | C | rate, fee, `withholding_rate` | contracts_repository:101 | contract invoices, reminders | WHT rate also on clients, engagements, invoices (4 places, CW doc 05 §165) | yes | Retain |
| engagements | C | `quote_minor`, retention, `withholding_rate` | ccr:194; engagements_repository:94,156 | engagements, billing | `retention_invoice_id` undeclared | yes | Retain |
| milestones | C+R | `amount_minor`/`percent`; `invoice_id` | engagements_repository:102-145 | billing, reminders | `invoice_id` undeclared; not cleared by discardDraft (H5) | yes | Retain; FK |
| job_changes | C | `amount_minor` | engagements_repository:124,131 | billing | — | yes | Retain |
| engagement_projects / contract_projects | C | rate | ccr:230 / contracts_repository:133 | rates | Two project tables with the same role | no / yes | Retain (merging is not worth the risk) |
| invoices | A (+S at issue) | fees, fees_shown, costs, discount, vat, withheld totals; FX inline and as snapshots | invoices_repository:163,213,321 (legacy); cbr:752,876,1228,2405,2834 | **two engines**: invoicesProvider/owedTotals/matcher/wrapInvoices; consulting rows/booksOf | Legacy readers include drafts and voids (**T3-L1**, **T3-L4**); stored totals are not CHECKed against lines; `fx_rate_micros/fx_source/fx_date` duplicate `fx_snapshot_id` | yes | Retain as the single invoice header; one reader (§5) |
| invoice_payments | R (+P source) | applied, invoiced, arrived, received, rates, kind, reverses, `certificate_base_minor` | invoices_repository:298 (legacy rows: kind null, `on_sale`); cbr:988,1032,1111,2331,2537 | consulting account/booksOf/linked(); legacy invoicesProvider (sums reversals and every kind: **T3-L2**); linkedMoneyIn; yearBankCosts | Two row dialects in one table; matcher writes duplicates (**T3-L3**); no unique (reverses_id) or one-live-per-(transaction, invoice, kind) | yes | Consolidate: one allocation dialect; legacy rows backfilled to a kind |
| invoice_lines | A/S | `amount_minor`, rate snapshot | invoices_repository:191; cbr:777,796 | figuresOf, PDFs, expensesOf | Not in ConsultingJournal.dependencies (H2) | yes | Retain |
| invoice_series | C | next number | cbr:873 | nextNumber | Legacy numbering is in app settings (`nextInvoice`), CW-03 | no | Retain; retire the settings counter |
| invoice_write_offs | P-source | `amount_minor`, `reversed_on` | cbr:1244,1270 | account(), booksOf | No unique "one live write-off per invoice"; not in ledgerTableUpdates (**T3-I1**) | **no** | Retain; add to ledgerTableUpdates |
| invoice_package_items / client_package_defaults | C | none | cbr:1722 / cbr:1742 | package | — | no | Retain |
| credit_notes / credit_note_lines | L | `amount_minor` | **none** | **none** (only app_database.dart:1173 createTable) | Money columns that no engine reads; credit notes are not implemented (CW-08 still open) | no | Retire, or implement as a P-source through InvoiceAccount. Never leave it as a silent store |
| client_receipts | L/O | `amount_minor` | cbr:1312 (payOutsideInvoice, which has no caller in lib/: L2-1); `transaction_id` never written | receivedBetween → Consulting Home "received" (**T3-R2**) | Not in the journal, not in linked(), not in `_takenFrom`; parallel cash record with no link to its transaction | **no** (**T3-I4**) | Consolidate: replace with `invoice_payments`-style allocation of a transaction to hour entries (or a "no invoice" sales receipt) |
| client_receipt_entries | R | none | cbr:1324 | billing_triggers (blocks billing settled entries) | Fine as relationship | no | Retain (re-point at the new allocation) |
| client_credits | P-source | `amount_minor` ± | cbr:2583 | creditBooks → journal; creditBalance; `_takenFrom` | `reverses_id` not unique; `invoice_id`/`payment_id` undeclared | **no** (**T3-I2**) | Retain; FKs; add to ledgerTableUpdates |
| clients | A (party) | `withholding_rate`, `grace_days` | ccr:75-130,423,463; cbr:57; contact_import | everywhere | KRA PIN unique (partial) is good | no | Retain |
| client_merges / client_merge_moves / client_merge_dismissals | O (audit) | none | ccr:392,409,466 / ccr:287 | merge/undo | Moves rows in 9 tables (ccr:15-25) by raw update | no | Retain |
| billing_rates | C (effective-dated, immutable once used) | `amount_minor` | ccr:209; cbr:87 | rateOn, snapshots | Trigger guards edits | no | Retain |
| vendors | A (party) | none | vendors_repository:36-57 | expenses | — | no | Retain |
| reimbursable_expenses | A/E | amount, tax, discount, reimbursed; `basis`, `transaction_id` | cbr:284,309,332,374,2074; vendors_repository:64 | supplierBooks → journal; recharge; linked() | `transaction_id` undeclared and outside `_takenFrom` exclusivity | **no** (**T3-I3**) | Retain; FK; join the shared allocation key |
| expense_allocations | R | `amount_minor` | cbr:807; discardDraft raw delete cbr:2829 | expensesOf → booksOf | Not in ConsultingJournal.dependencies (H2) | no | Retain |
| retainer_schedules | C+R | `amount_minor`; `invoice_id` | retainer_schedules_repository:31,53,87 | retainers | `invoice_id` undeclared; duplicates `invoices.bills_for` | no | Retain; FK; derive bills_for |
| etims_costs | E (flag) | none | tax_repository:120; transaction_edits:600 | tax | Marker on transaction | yes | Retain |
| etims_documents | E | `amount_minor`, reference | cbr:1568 | figures, package | No unique(reference) | no | Retain; unique(reference) |
| tax_obligations | S (+O status) | `amount_minor` at pack version | tax_obligations_repository:45,341; tax_filing:42,85 | tax centre | Good immutable design | no | Retain |
| tax_payment_allocations | R | `amount_minor` | tax_obligations_repository:328 (sum ≤ payment guarded :312) | allocatedBy* | Guarded within the table, but not across other transaction claims | no | Retain; shared key |
| tax_obligation_amendments | S | previous/new | tax_obligations_repository:273 | history | Good | no | Retain |

Counts (one recommendation per table, re-counted for doc 20): **retain 38** (about 14 of them with FK or constraint additions; `sales` keeps a CHECK on its total), **consolidate 4** (sale_payments into the shared allocation key, invoice_payments dialects, client_receipts, withheld_taxes monetary role), **derive 1** (items stock and average), **retire 2** (credit_notes, credit_note_lines, unless implemented). Total 45. Dead engines in code: `ConsultingBillingRepository.journal()` / `BillingPosting` (cbr:1513) and `position()` / `BillingPosition` (cbr:1443) have no caller in lib/. They're a second read-time journal and a second "cash received" metric, both live only in tests. Retire.

## 3. Money-flow map

| Flow | Stored in (copies of the same amount) | How it reaches the journal | Double-count risk |
|---|---|---|---|
| Consulting invoice issue | invoices totals (S), invoice_lines | ConsultingJournal → `consulting/<id>/issue` Dr Owed to you / Cr Professional fees | Legacy credit sale skipped when `request_id` set (sales_repository:451) |
| Legacy KES invoice issue | invoices, invoice_lines, sales, sale_payments(credit), lent_loans (**5 rows, 3 amounts**) | creditSale Dr Owed to you / Cr Sales | Accrual for KES only; foreign-currency legacy invoices are recognised on cash (`invoiceFeesPaid`, invoice_payments.dart:339; CW-04 still present) |
| Client pays consulting invoice | transactions + invoice_payments (+client_credits if overpaid) | txn posts by its category; linked() credit replaced by Payments to match (journal_repository:499) | **T3-R1**: if the category is Customer payments the txn already credits Owed to you; replaceLinkedIncome swaps only income lines, so Owed to you is credited twice and Payments to match is left at +100,000 |
| Client pays legacy invoice (screen or matcher) | transactions + quick_records(gotPaid) + loan_payments (name-matched) + invoice_payments(on_sale) (**4 copies**) | txn as Customer payments, `customer_paid` computed by name and same-instant join (tr:522-531) | Matcher also runs on consulting invoices: **T3-L3** applies two receipts, Owed to you −100,000 |
| Same transaction also a Sell sale | sale_payments + invoice_payments | sale category income, then replaced by consulting link | **T3-R3**: accepted; one KES 100,000 = sale 100,000 + invoice payment 100,000 in the operational records |
| Paid outside an invoice | client_receipts (+client_receipt_entries) | **nothing**; cash only if the bank txn is categorised as income | No link to the txn; Consulting Home "received" reads only this (**T3-R2**) |
| Withholding (consulting) | invoice_payments(kind withheldTax, certificate_base_minor) + withheld_taxes(invoice_payment_id) + invoices.withheld_minor (**3**) | Dr WHT credit (asset) / Cr Owed to you | Tax screen ignores it (**T3-W2**) |
| Withholding (legacy) | withheld_taxes(person) + loan_payments (name-matched) + invoices.withheld_minor | Dr **Tax (expense)** / Cr Owed to you | **T3-W1** (TX-12 still present); relieves the wrong debt (**T3-W3**); for a consulting invoice paid by the matcher this posts on top of the consulting receivable |
| Write-off | invoice_write_offs | consulting `writeOff` legs | Stale screens (**T3-I1**) |
| Client credit / refund / release | client_credits (signed ledger) | creditBooks | Stale (**T3-I2**) |
| Reimbursement on behalf | reimbursable_expenses(+transaction_id) + expense_allocations + invoice line | supplierBooks + linked() negative (expense replaced) | Its transaction can also be claimed by a quick record or sale (no shared key) |
| Credit note | credit_notes (unused) | none | A row (import/restore/sync) would be silently ignored |
| KRA payment | transactions + tax_payment_allocations | txn Dr Tax | Guarded within the table |

**Can one client payment be counted twice?** Yes, by four confirmed routes:

1. as an invoice allocation and as a Customer payments receipt (R1);
2. as an invoice payment and as a Sell sale (R3);
3. by the matcher, the same invoice paid by two receipts (L3);
4. the WHT part as Tax expense and as a consulting receivable still open (W1 + L3 path).

Not reproduced: a client payment counted as bank income **and** consulting revenue in the same-currency income-categorised case. `replaceLinkedIncome` handles it (existing test `consulting_books_journal_test` "same currency, categorised as income").

## 4. Confirmed inconsistencies (tests)

All of these fail on `ledger-phase-1` at the time of writing, and again at `be142a4`.

| ID | Defect | Where | Expected | Actual | Test |
|---|---|---|---|---|---|
| T3-R1 (DB-4) | Consulting allocation on a txn filed as Customer payments relieves Owed to you twice | books.dart:479-490 (role credits Owed to you); books_journal.dart:125-152 (`replaceLinkedIncome` swaps income lines only); consulting_journal.dart:234 | Owed to you 0, Payments to match 0 | Owed to you **−10,000,000**, Payments to match **+10,000,000** | receipts T3-R1 FAIL |
| T3-R2 (DB-7) | Consulting Home "received this month" reads client_receipts only | home_providers.dart:100 → cbr:1758 | {KES 100,000} after an invoice payment | {} | receipts T3-R2 FAIL |
| T3-R3 (DB-3) | A transaction already claimed by a Sell sale is accepted as a consulting payment | cbr:2442 `_takenFrom` (invoice_payments + client_credits only) | refused | accepted; sale 100,000 and invoice paid 100,000 from one KES 100,000 | receipts T3-R3 FAIL |
| T3-W1 (DB-31) | Legacy WHT posts Dr Tax (expense); consulting WHT posts Dr WHT credit (asset) | adjustment_postings.dart:148-158; tax_repository:66 | tax 0, WHT credit 500,000 | tax 500,000, WHT credit 0 (TX-12 still present on this path) | withholding T3-W1 FAIL |
| T3-W2 (DB-32) | Tax screen "Withheld by clients" omits consulting WHT that the Books hold | tax_providers.dart:174-178 (counts only `JournalSource.withheld` on Tax) | withheld 500,000 | 0 (Books WHT credit = 500,000) | withholding T3-W2 FAIL |
| T3-W3 (DB-33) | Legacy withholding relieves the oldest same-name debt, not its invoice | quick_records_repository.dart:658-694 `takeOffOwed` by `lower(trim(person))`; `withhold()` takes no invoice | loan of invoice 2 | older loan 1 | withholding T3-W3 FAIL |
| T3-I1..I4 (DB-11; I4: DB-12) | invoice_write_offs, client_credits, reimbursable_expenses, client_receipts writes don't fire `ledgerTableUpdates`; Books/Home/Consulting Home stay stale until another ledger table changes. Controllers invalidate only `invoiceRowsProvider` (consulting invoice_providers.dart:95) | tr:1531-1575 | fires | doesn't fire (control I0 on invoice_payments passes) | invalidation I1–I4 FAIL, I0 PASS |
| T3-L1 (DB-6) | Discarded (void) consulting draft counted as open/owed by `invoicesProvider` → Today's Home owed card (home_screen.dart:867) | invoices_repository:228 `all()` (no status filter); invoice_providers.dart:67 | none open | ['Draft'] open | legacy_view T3-L1 FAIL |
| T3-L2 (DB-6) | Legacy view sums reversal rows as payments | invoice_providers.dart:80-83 | paid 0 after payment + reversal | paid 20,000,000 (2×) | legacy_view T3-L2 FAIL |
| T3-L3 (DB-5) | Background matcher (`invoiceMatcherProvider`, every Business space) settles consulting invoices by first-word name + exact amount, writes `on_sale: true` with no sale, so the invoice still looks unpaid to the matcher and is settled again by the next same-amount receipt | invoice_providers.dart:300-363, 346, 384; invoice_payment.dart:346 (`sameClient` first word) | 1 payment, Owed to you 0 | **2 payments, Owed to you −10,000,000** | legacy_view T3-L3 FAIL |
| T3-L4 (DB-6) | "Your year" invoices: consulting payments never mark an invoice paid; discarded drafts listed | year_review_queries.dart:11-63 (paid only via sale_payments/loan_payments) | [2026-11-20] | [null, null] | legacy_view T3-L4 FAIL |

Run: `flutter test --no-pub test_audit/db_biz_receipts_test.dart test_audit/db_biz_withholding_test.dart test/data/ledger_invalidation/db_biz_invalidation_test.dart test_audit/db_biz_legacy_view_test.dart` → `+1 -14`.

## 5. Hypotheses (not confirmed)

- **H1.** Legacy invoice resolved `merged`/`void_this` into a consulting invoice: its credit sale stops posting (sales_repository:451), but customer payments already received on it (loan_payments, Customer payments txn) still credit Owed to you. The result is Books Owed to you < consulting outstanding. Test: legacy credit sale + gotPaid + resolveDuplicate(merged), then compare raw Owed to you with `account().outstanding`.
- **H2.** `ConsultingJournal.dependencies` (consulting_journal.dart:33) omits `invoice_lines`, `expense_allocations`, `clients`, `credit_notes`. A change to `expense_allocations` (basis split) would not re-post. Test: signature before and after an allocation update.
- **H3.** `customer_paid` (tr:522-531) joins loan_payments by person name and `paid_on = occurred_at`. Two same-name customers, or two receipts at the same instant, mis-split Owed to you vs income. Its `readsFrom` omits quick_records, lent_loans and loan_payments (stream staleness of that query alone).
- **H4.** The legacy payment screen (`InvoicePaymentsController.record`) on a consulting invoice writes a kind-null row that consulting counts as cash. If the invoice has WHT it also writes legacy withheld_taxes (Dr Tax). The receivable is then relieved twice for the WHT part.
- **H5.** `discardDraft` (cbr:2822) clears hour entries and expense allocations but not `milestones.invoice_id`, `engagements.retention_invoice_id` or `retainer_schedules.invoice_id`. Those items can't be re-billed and point at a void invoice.
- **H6.** `invoices.number` is unique only for series rows; legacy numbers come from app settings (CW-03 still present). Legacy and consulting numbers can collide.

## 6. Proposed target ER (consistent with the journal-first principle)

Changes are marked **[NEW]**, **[ALTER]** or **[RETIRE]**. Space isolation is unchanged: per-space databases.

```mermaid
erDiagram
  TRANSACTIONS ||--o{ MONEY_ALLOCATIONS : "transaction_id [NEW]"
  MONEY_ALLOCATIONS }o--|| INVOICES : "target invoice"
  MONEY_ALLOCATIONS }o--|| SALES : "target sale"
  MONEY_ALLOCATIONS }o--|| CLIENT_CREDITS : "target credit"
  MONEY_ALLOCATIONS }o--|| REIMBURSABLE_EXPENSES : "target expense"
  MONEY_ALLOCATIONS }o--|| TAX_OBLIGATIONS : "target obligation"
  MONEY_ALLOCATIONS }o--|| LENT_LOANS : "target customer debt"
  INVOICES ||--o{ INVOICE_PAYMENTS : "allocation detail [ALTER: kind NOT NULL, money_allocation_id FK]"
  INVOICE_PAYMENTS ||--o| INVOICE_PAYMENTS : "reverses_id UNIQUE [ALTER]"
  INVOICE_PAYMENTS ||--o| WITHHOLDING_CERTIFICATES : "evidence [ALTER from withheld_taxes]"
  INVOICES ||--o{ INVOICE_ADJUSTMENTS : "write-off / credit note [NEW: kind]"
  INVOICES ||--o{ INVOICE_LINES : invoiceId
  CLIENTS ||--o{ INVOICES : clientId
  HOUR_ENTRIES }o--o| INVOICES : "invoice_id FK [ALTER]"
  HOUR_ENTRIES ||--o| CLIENT_RECEIPT_ENTRIES : "settled by allocation [ALTER]"
  JOURNAL_ENTRIES ||--o{ POSTINGS : entry
  INVOICES ||..o{ JOURNAL_ENTRIES : "source consulting/<id>/..."
  MONEY_ALLOCATIONS ||..o{ JOURNAL_ENTRIES : "replaces txn's own credit"
```

- **`money_allocations` [NEW]** is the one shared claim table on a transaction (doc 20 §5 also adds loan settlements and plan payments as targets). Columns: `id`, `transaction_id` FK, `target_kind` ∈ {invoice, sale, client_credit, expense, tax_obligation, customer_debt, hour_receipt}, `target_id`, `amount_minor` (in the txn currency), `request_id` UNIQUE, `reverses_id` UNIQUE, `created_at`. Invariant, enforced by trigger: sum(live allocations) ≤ |txn amount|. It replaces the scattered claims on `transactions.id` in sale_payments, quick_records, invoice_payments, client_credits, reimbursable_expenses, tax_payment_allocations and client_receipts. Those tables keep their operational columns and reference `money_allocation_id`. This is a thin relationship table, not a universal ledger. Fixes R3 and L3.
- **The journal rule:** the transaction posts **only** its unallocated remainder by category. Each allocation posts its own entry against the target's control account (Owed to you, Client credit, Recoverable, Tax payable). `replaceLinkedIncome` becomes "post the unallocated part", whatever the role. Fixes R1.
- **`invoice_payments` [ALTER]**: `kind` NOT NULL (backfill null → payment); `on_sale` retired; partial UNIQUE(`reverses_id`); FK `transaction_id` via the allocation.
- **`withheld_taxes` → `withholding_certificates` [ALTER]**: evidence only (certificate no., KES amount, date, client, `invoice_payment_id` UNIQUE NOT NULL). The monetary fact is the `invoice_payments` withheldTax row. Legacy person-only rows are backfilled to an allocation on the legacy invoice where it can be found deterministically, otherwise put on an exception list. Tax figures read the WHT credit account from the journal. Fixes W1, W2 and W3.
- **`client_receipts` [RETIRE→ALTER]**: becomes `money_allocations(target_kind=hour_receipt)` plus client_receipt_entries. "Received" on Consulting Home = sum of live payment allocations plus hour receipts, by currency, from one query. Fixes R2.
- **`invoice_adjustments` [NEW]** (or a `kind` on invoice_write_offs): write-off and credit note share one reversible, dated adjustment row. **credit_notes/credit_note_lines [RETIRE]** unless implemented this way.
- **One invoice reader [code]**: retire `invoicesProvider`'s own paid/status logic, the background matcher's writes, `wrapInvoices`' paid logic and `owedTotals`. All of them read `InvoiceAccount` (consulting) for every invoice. Legacy invoices are migrated to it (`legacy_source='legacy'`), with the credit sale as their issue evidence. Fixes L1–L4.
- **Invalidation [code]**: add invoice_write_offs, client_credits, reimbursable_expenses, expense_allocations, client_receipts (or its successor), fx_snapshots, tax_obligations, tax_payment_allocations and tax_obligation_amendments to `ledgerTableUpdates`. Fixes I1–I4.
- **FKs to declare** in the table-rebuild step: everything in the §1 "undeclared" list, with `ON DELETE RESTRICT` for money links.
- **Derive**: `items.stock_milli`/`average_cost_minor` from stock_moves (keep as a cache with a rebuild and a checksum); `sales.total_minor` with a CHECK against lines.

## 7. Shared query rules (business slice)

Every business metric takes `(space, period, currency, accounting basis: accrual|cash, status filter)` and reads only:

- **Accrued revenue / receivable / WHT credit / client credit / bad debt**: journal accounts, filtered by `JournalSource` + account.
- **Cash received from clients**: live payment allocations (`invoice_payments` kind payment, not reversed) plus hour receipts, by `paid_on`. This is intentionally ≠ accrued revenue.
- **Invoice status / outstanding**: `InvoiceAccount` only. An acceptance test asserts sum(outstanding of issued invoices) = journal Owed to you (consulting sources) at every date (doc 18 §12 test 14), per currency.
- **Sell "today's sales"**: the sales table, labelled operational. Sales whose M-Pesa message hasn't arrived appear here but not in the Books. That's a different metric by design.

## 8. Migration and rollback notes

1. Back up the database, then fingerprint journal balances per account/currency and per-invoice outstanding (consulting `account()` and the legacy view) **before** migrating.
2. Additive step (v96): create `money_allocations`; backfill from invoice_payments, client_credits, sale_payments, quick_records, reimbursable_expenses and tax_payment_allocations in a deterministic order (by table, then id). Any transaction whose claims sum above its amount is **not** auto-resolved: it goes to `reconciliation_exceptions` and blocks approval.
3. Backfill `invoice_payments.kind` (null → payment). Mark matcher-written duplicate rows (same invoice, `on_sale = 1`, invoice `request_id` not null, a second live payment) as exceptions. Never delete them.
4. withheld_taxes with null `invoice_payment_id`: link deterministically (same invoice via sale → loan, same amount, same day) or list as exceptions. Keep the `person` text.
5. client_receipts: create hour_receipt allocations; `transaction_id` is null for every existing row, so they stay "unmatched receipts" in reconciliation, not invented links.
6. Re-post the journal. Compare against the fingerprint. Allowed differences are exactly the ones listed for R1, L3 and W1, each tied to a transaction or invoice id. Anything else blocks.
7. Rollback: steps are additive until the old readers are switched off. Keep the old columns for one release; the switch is a code flag on the reader, not a schema drop. Retiring tables (credit_notes, client_receipts, legacy columns) only in a later version, after a release with zero reads (telemetry-free check: a test that greps lib/ for reads).

## 9. Acceptance tests to add (beyond the 15 here)

- For one synthetic consulting month, these all agree per currency: Consulting Home owed, Today's Home owed, invoice list, Books Owed to you, Your year. Repeat after payment, reversal, write-off, credit apply/refund, discard draft, legacy merge.
- Cash received: Consulting Home "received" = sum of live payment allocations in the month = Books cash debits from those allocations.
- WHT: tax screen withheld = Books WHT credit movement in the period, for both legacy and consulting rows.
- Exclusivity: any second claim on a transaction across any table is refused once the remaining amount is zero.
- Invalidation: every table that is an input of any `JournalSource` or of a Home/Consulting/Tax money provider fires `ledgerTableUpdates`. Generate the list from `ConsultingJournal.dependencies` + `BooksAdjustmentsJournal.dependencies` and assert inclusion.

## 10. Prioritised roadmap (this slice)

1. **P0** (correctness, no schema): stop `invoiceMatcherProvider`/legacy payment paths from touching invoices with `request_id` or status ≠ issued (L1–L4, H4). Make the journal post only the unallocated remainder (R1). Add the missing tables to `ledgerTableUpdates` (I1–I4). Consulting Home "received" from allocations (R2). Tax figures read the WHT credit account (W2).
2. **P1** (additive schema v96): `money_allocations` plus backfill and exceptions (R3). UNIQUE(`reverses_id`) on invoice_payments and client_credits. `invoice_payments.kind` NOT NULL. withheld_taxes becomes evidence-only (W1, W3).
3. **P2**: migrate legacy invoices into one reader. Retire credit_notes or implement them through invoice adjustments. Retire `journal()`/`position()` dead engines. Declare FKs in a table rebuild.
4. **P3**: derive items stock/average; sales.total CHECK; one party id across clients, contacts, lent_loans.person and vendors.
