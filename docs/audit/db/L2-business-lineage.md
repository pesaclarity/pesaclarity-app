# L2 — Business-side and cross-space financial data lineage

> Area file for [doc 20](../20-database-architecture-and-lineage.md). The merged finding ID (DB-n) is shown next to each finding. Line numbers are at `be142a4`: commits `482cb84` and `be142a4` landed after this review and moved lines in `transactions_repository.dart` and `message_twins_store.dart`. Tests re-run at `be142a4` give the same results as recorded here.

Date 2026-12-20. Branch `ledger-phase-1`. Reviewer L2 of 5.
Scope: Books (P&L, balance sheet, cash book, sales today), Consulting Home and all
consulting screens, retail (sales, day close, stock, tabs), Tax, space summary /
spaces overview, and every export carrying money (business report PDF/CSV, CSV
export, invoice / statement / receipt PDFs, Firefly, share sync, Your year).

No change was made to `lib/`, `test/`, `docs/` or `tool/`. Only
`test_audit/lin_biz_*` files were added. Synthetic data only (invented client
names; no KRA PIN, eTIMS or certificate identifiers that look real).
Defects already in doc 19 are cited by ID, not re-reported.

## 0. Counts

| | Count |
|---|---|
| Confirmed inconsistencies (new, each with a failing-by-design test) | **12** (L2-1 … L2-12) |
| Failing tests asserting the correct result | **17** |
| Passing control tests | **3** |
| Test files | 7 + helper (`test/helpers/lin_biz_helpers.dart`) |
| Hypotheses / policy gaps (not confirmed by test) | 9 (L2-H1 … L2-H9) |
| `flutter analyze --no-pub --fatal-infos --fatal-warnings test_audit/lin_biz_*` | No issues found |

Run: `flutter test --no-pub test_audit/lin_biz_*_test.dart` → `+3 -17: Some tests failed.`

Severity key: **H** user-visible wrong money figure on a primary page; **M** a
secondary page / export disagrees with the Books, or stale until an unrelated
write; **L** cents or a rarely reached path.

---

## 1. Lineage matrix (page / report / export → metric → source)

Basis: **J** = stored double-entry journal (`JournalRepository.entries(live)` →
`Books`); **JB** = `readJournal` / `JournalBalances` (journal **without
adjustment entries**, `journal_repository.dart:858-871`); **R** = role path over
transactions (`roleOf` / `LedgerTotals` / `categoryEntries`); **O** =
operational table read directly; **C** = consulting read-time Books
(`ConsultingBillingRepository.booksOf` / `InvoiceAccount`). "Refresh" = what makes
the provider recompute.

| # | Screen / widget / export (file) | Metric | Provider(s) | Domain fn | Repo method(s) | Tables read | Basis | Scope filters | Recon. status considered | Refresh |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Home top card, business (`home/presentation/home_screen.dart:729-742`) | Profit this month (in, out) | `businessProfitProvider` (`business_report_providers.dart:70`) over `booksProvider` | `profitAndLoss` (`business_report.dart:209`) | `JournalRepository.entries(live:true)` | journal_entries, postings (+ sync from every source table) | J (accrual) | space=open DB; period=this month; currency=`BaseCurrency.code` only (other currencies dropped, line 220); account=all | none (inferred and verified postings alike) | ledgerChanges |
| 2 | Home top card, farm / rental / household / savings group; Pay yourself sheet in any business (`sales/presentation/records_sheets.dart:963`) | "Profit this month/season", money in / out, top categories | `spaceSummaryProvider` (`spaces_providers.dart:226-261`) | `SpaceSummary.of` (`space_summary.dart:51-129`), `LedgerTotals.of` | `categoryEntries`, `openings()` | transactions, categories, accounts | R (cash) | period=month (farm 6 months); currency=base only; untracked lines dropped from balance | none | ledgerChanges |
| 3 | Same card | Balance ("money across accounts") | `spaceSummaryProvider` | `JournalBalances.totalHeldAt` | `readJournal` | journal (JB) | JB | tracked lines only | none | ledgerChanges (generation key) |
| 4 | Business Home "Hours" card (`home_screen.dart:867-879`) | Clients owe (waiting / overdue) | `owedTotalsProvider` → `invoicesProvider` (`features/invoices/application/invoice_providers.dart:66-105, 159-173`) | `owedTotals`, `invoiceStatus` | `InvoicesRepository.all()`, `.payments()`, `.paidBySale()` (`invoices_repository.dart:228-289`) | invoices (ALL rows incl. consulting), invoice_lines, invoice_payments (ALL rows, reversals as +), sale_payments, loan_payments | O | none: every invoice; other currencies at today's rate | none | ledgerChanges |
| 5 | Older Invoices screen (`features/invoices/presentation/invoices_screen.dart:59-69`), remind sheet, contracts, invoice look | Paid / left / status per invoice, owed totals | `invoicesProvider`, `owedTotalsProvider` | same | same | same | O | same | none | ledgerChanges |
| 6 | Consulting Home Outstanding / aging / late (`consulting/application/home_providers.dart:62-81`) | Owed by currency and age | `consultingHomeProvider` → `invoiceRowsProvider(null)` | `InvoiceAccount.outstandingMinorOn`, `owedAgeOf` | `ConsultingBillingRepository.account` | invoices (requestId not null), invoice_payments, invoice_write_offs | C | per currency, never added; forfeited excluded | none | ledgerChanges + manual invalidate |
| 7 | Consulting Home "This month · Received" (`consulting_home_screen.dart:140-160`) | Received this month per currency | `consultingHomeProvider` (`home_providers.dart:100`) | — | `receivedBetween` (`consulting_billing_repository.dart:1758-1772`) | **client_receipts only** | O | month to date, per currency | none | ledgerChanges (client_receipts not in it) |
| 8 | Consulting Home WHT certificates | Withheld, certificate missing / received | `whtCertificatesProvider` | — | `withholdings()` (`:1183`) | withheld_taxes (invoicePaymentId not null) | O | all time | certificate present | ledgerChanges |
| 9 | Consulting Home "To recharge" | Approved, unbilled expenses | `consultingHomeProvider` | — | `expenses()`, `expenseInvoice()` | reimbursable_expenses, expense_allocations | O | per currency | — | ledgerChanges (neither table in it) |
| 10 | Consulting Home unbilled hours | Billable minutes | `consultingHomeProvider` | — | `entries()` | hour_entries | O | to today | — | ledgerChanges |
| 11 | Client workspace (`client_providers.dart:103-140`), clients list (`:661-700`) | Owed per client, payments activity | `clientWorkspaceProvider`, `clientListProvider` | as #6 | as #6, `paymentsOf` | as #6 | C | per client, per currency | none | ledgerChanges |
| 12 | Consulting reconciliation (`reconciliation_providers.dart:66-135`) | Unmatched money in, reported paid, client credit | `reconciliationProvider` | — | `livePayments`, `receiptCandidates`, `creditsOf` | invoice_payments, transactions, client_credits | O | — | matched / reported | ledgerChanges (client_credits not in it) |
| 13 | Consulting posting gaps cards (`posting_gaps.dart:73,153`) | What Books could not post | `postingGapsProvider` | `booksOf().gaps` | `ConsultingJournal.gaps` | invoices, invoice_payments, fx_snapshots | C | — | gap open | ledgerChanges |
| 14 | Older consulting invoices report (`legacy_providers.dart:9`) | Legacy reconciliation rows | `legacyReportProvider` | `legacy_report.dart` | `legacyReconciliation()` (`:2367`) | invoices, sales, sale_payments, invoice_payments | O | — | duplicate resolved | ledgerChanges |
| 15 | Expenses screen (`expense_providers.dart:68`) | Reimbursable, recovered | `expensesProvider` | — | `expenses`, `recoveryOf` | reimbursable_expenses, expense_allocations, transactions | O | per client | approved | ledgerChanges (tables not in it) |
| 16 | Consulting invoice package / PDF (`package_providers.dart:62`) | Invoice figures, paid, due | `packageProvider` | `figuresOf` (`:1584`) | invoices, invoice_lines, rate snapshots | — | C | one invoice | — | manual |
| 17 | Money screen cash book (`books/presentation/money_screen.dart:58`) | Cash / M-Pesa / bank columns, days in/out | `cashBookProvider` (`cash_book_providers.dart:16-37`) | `CashBook.of` (`cash_book.dart:67`) | `openings(betweenSpaces:true)`, `ledgerEntries` | accounts, transactions, journal (JB) | JB balances + transaction lines | base currency only | none | ledgerChanges |
| 18 | Money screen profit strip (`money_screen.dart:207`) | This month profit | `businessProfitProvider` | as #1 | | | J | as #1 | none | ledgerChanges |
| 19 | Money screen / Sales "today" (`money_screen.dart:261`, `sales_providers.dart:483-500`) | Sales today by method | `salesTodayProvider` | `salesOn` (`sales_summary.dart:24`) | booksProvider | journal | J | business day; base currency | none | ledgerChanges |
| 20 | Business insights screen + Make report → PDF/CSV (`business_insights_screen.dart`, `report_maker.dart:59`, `report_content.dart`, `business_report_pdf.dart`) | P&L, comparison, balance sheet (money, owed to you, owed to suppliers, stock, paid yourself), sold lines | `businessReportProvider` (`business_report_providers.dart:82`) | `profitAndLoss`, `balanceSummary` (`business_report.dart:248-270`) | booksProvider, `soldLines`, `items` | journal, stock_moves, sale_lines, items | J (+ O for item stock table) | period; base currency | none | ledgerChanges |
| 21 | Report cash book section (PDF/CSV) (`report_maker.dart:61`) | Cash book | `reportCashBookProvider` (`business_report_providers.dart:215-233`) | `CashBook.of` | **`openings()` (no between-spaces / owner's accounts)** | as #17 | JB + transactions | base currency | none | ledgerChanges |
| 22 | Report Stock section, Stock screen (`stock_screen.dart:55`, `report_content.dart:328-335`) | Stock value | `itemsProvider` / report | `Item.valueMinor` (`stock.dart:56`) | `items()` | items (persisted stockMilli, averageCostMinor) | O (cache) | non-archived products | — | ledgerChanges |
| 23 | Report / full records balance sheet stock (`business_report.dart:268`) | Stock | `businessReportProvider` | `books.balanceOf(stock)` | journal (stock adjustment entries) | stock_moves via adjustments | J | base currency | none | ledgerChanges |
| 24 | Close day (`close/application/close_day_providers.dart:15-34`) | Drawer should hold | `todayCashProvider` | `dayCash` (`close/day_close.dart:27`) | `ledgerEntries`, `readJournal` | transactions, journal | JB + R | cash accounts, business day | none | ledgerChanges |
| 25 | Close day unmatched | Money in with no sale | `unmatchedTodayProvider` | `unmatchedOn` | sales, transactions | O | business day | matched | ledgerChanges |
| 26 | Tabs (`tabs_repository.dart`) | Open tab totals | tabs providers | `tab.dart` | `open()`, `lines()` | tabs, tab_lines | O | open tabs | — | ledgerChanges |
| 27 | Tax screen: income, costs, profit, sales over 12 months, TOT months, income tax estimate (`tax_providers.dart:276-420`) | Taxable income / turnover / costs | `taxViewProvider` | `taxFigures` (`tax_providers.dart:139-204`), `taxKindFor`, `turnoverMonth`, `incomeTaxEstimate` | booksProvider, `taxKesRates` | journal, transactions.tax KES rate | J (accrual for TOT too) | rolling 365 days / month / calendar year; currency = base; other currency only with statutory rate **and only when not already converted** | none | ledgerChanges |
| 28 | Tax screen: paid to KRA, withheld (offset) | Tax paid / withheld this month & year | `taxViewProvider` | `taxFigures` (`:174-180`) | booksProvider | journal Tax expense lines | J (legacy WHT only) | as #27 | none | ledgerChanges |
| 29 | Tax screen: withheld list, certificates to collect (`tax_screen.dart:94-96, 506`) | Withheld this year | `taxViewProvider` → `TaxRepository.withheld()` (`tax_repository.dart:90-104`) | — | withheld_taxes **where invoicePaymentId is null** | O | calendar year | certificate | ledgerChanges |
| 30 | Tax screen: consulting WHT card (`tax_screen.dart:587`) | Consulting WHT in KES / needs rate | `consultingWhtProvider` (`tax_providers.dart:422-432`) | `whtCreditsInKes` | `withholdings()` | withheld_taxes (consulting) | O | all time | — | none (no ledger watch) |
| 31 | Tax obligations section (`tax_obligations_providers.dart:139-200`) | Obligation, allocated, effective | `obligationsViewProvider` | `tax_obligations.dart` | `TaxObligationsRepository` | tax_obligations, tax_payment_allocations, tax_obligation_amendments, journal via taxViewProvider | O + J | per obligation | allocated | ledgerChanges (3 tables not in it) |
| 32 | Business / invoices: year bank costs note (`year_bank_costs_note.dart`, `invoice_payments.dart:180-198`) | FX bank costs this year | `yearBankCostsProvider` | `YearBankCosts.of` | `InvoicesRepository.payments()` (all, incl. consulting & reversals), `ledgerEntries` | invoice_payments, transactions | O + R | calendar year | none | ledgerChanges |
| 33 | Manage spaces: money held for a space (`manage_spaces_screens.dart:512-527`) | Held for / owed by space | `heldForSpaceProvider` (`space_actions.dart:66-74`) | `heldForSpaceIn` | other space DB | journal of personal DB | J | per space | none | manual |
| 34 | Money between spaces line (`money_between_spaces_providers.dart:17-26`) | Not own money | `moneyBetweenSpacesProvider` | `MoneyBetweenSpaces.of` | `readJournal` | journal (JB) | JB | between-spaces accounts | none | ledgerChanges |
| 35 | Your year (Wrapped) invoices (`wrapped_providers.dart:129`) | Invoices issued, paid on time | `wrapped` providers | `year_review.dart` | `wrapInvoices` (`year_review_queries.dart:11-63`) | invoices (all), sales, sale_payments, loan_payments | O | calendar year | none | manual |
| 36 | CSV/XLSX export (`export/application/export_service.dart:162-270`) | Transactions, spending by category, tag totals | `exportServiceProvider` | `spendingByCategory`, `tagTotals` with `journal:` | `ExportRepository.transactions`, `categoryEntries`, `ledgerEntries` | transactions, tags, categories, accounts, account_rates, journal (JB) | R lines + JB totals | export scope period | none | on demand |
| 37 | Older invoice PDF (`invoices/application/invoice_pdf.dart`) | Invoice totals, withholding, to pay | invoice look | `InvoiceDraft.totals` | invoices, invoice_lines | O (persisted totals columns) | one invoice | — | on demand |
| 38 | People statement PDF (`people/application/statement_pdf.dart`) | Lent / owed statement | statement providers | lending | lent_loans, loan_payments, debts | O register | per person | — | on demand |
| 39 | Receipt PDF (`documents/application/receipt_pdf.dart`) | Sale receipt | — | sale parts | sales, sale_lines, sale_payments | O | one sale | — | on demand |
| 40 | Firefly III export (`firefly_triggers.dart`) | Transactions sent | outbox | — | firefly_outbox | transactions only | R (raw) | — | — | trigger |
| 41 | Share / group sync (`share_triggers.dart`) | Shared ledger | share | — | share_changes | accounts, categories, transactions, budget_items, account_rates only | raw | — | — | trigger |

---

## 2. Same information calculated differently

| Figure | Paths (file:line) | Agree? |
|---|---|---|
| **Revenue / turnover** | (a) Journal Professional fees on issue (consulting, `books_posting.dart` via `consulting_journal.dart:74-90`); (b) journal Sales on credit sale (`adjustment_postings.dart:122-131`) or on cash receipt categorised income (`journal.dart` postJournal); (c) role path `LedgerTotals.incomeMinor` (`space_summary.dart:117-122`); (d) Tax `taxFigures.incomeMinor` = all journal income-class lines incl. Realised FX gain, Reimbursements recovered, Client credit released (`tax_providers.dart:166-170`) used as TOT "sales" (`:298-303`); (e) `salesOn` journal Sales by method. | (a)/(b) vs (c) disagree: L2-6, L2-7. (d) is a different definition used as turnover: L2-H3. |
| **Cash received from clients** | (a) Consulting Home `receivedBetween` = client_receipts (`consulting_billing_repository.dart:1758`); (b) invoice_payments kind payment (InvoiceAccount, consulting); (c) bank/M-Pesa transactions categorised income (role path); (d) linked receipt replaces transaction income in journal (`journal_repository.dart:496-507`, `consulting_journal.dart:234-260`); (e) legacy `InvoicesRepository.payments()` sums all kinds incl. reversals. | (a) never sees (b): L2-1. (e) counts reversals as payments: L2-2. |
| **Receivables (owed to you)** | (a) journal Owed to you (consulting + credit sales + withheld relief) — Books balance sheet; (b) `InvoiceAccount.outstanding` (consulting screens); (c) legacy `InvoiceView.leftMinor`/`owedTotals` (business Home, older Invoices); (d) Lending `owedToYouMinor` = lent_loans remaining (`lending_providers.dart:43`), feeds Goals net worth (`goals_overview_provider.dart:83`); (e) `JournalBalances` (JB) — consulting yes, credit sales no (adjustments excluded, `journal_repository.dart:858-862`). | (c) ≠ (a)/(b): L2-2. (d) excludes consulting receivables (L2-H5). (e) excludes legacy credit sales (L2-H6). |
| **Withholding tax** | (a) consulting: Dr Withholding tax credit **asset** (`books_journal.dart:35`); (b) legacy/sales: Dr **Tax expense** (`adjustment_postings.dart:147-156`) and a `takeOffOwed` on lent_loans (`tax_repository.dart:82`); (c) Tax `withheldMinor` only from (b) (`tax_providers.dart:176`); (d) Tax list only (b) rows (`tax_repository.dart:90-94`); (e) `consultingWhtProvider` only (a) rows; (f) Consulting Home WHT only (a) rows. | All disagree: L2-3, L2-4, L2-5. |
| **Client credits / overpayments** | (a) client_credits + `creditBooks()` → journal Client credit liability; (b) reconciliation screen `creditsOf`; (c) none in Tax / role path (the cash shows as income on the role path unless linked). | journal and screens agree; stale after write: L2-8. |
| **Write-offs** | (a) invoice_write_offs → journal Bad debt; (b) InvoiceAccount forfeited status; (c) legacy view unaware (forfeited consulting invoice still "left" if not paid; status from payments only). | (a) stale on Books: L2-8. (c) L2-H7. |
| **Stock value** | (a) `items.stockMilli × averageCostMinor` per item (`stock.dart:56`); (b) journal Stock = Σ `stock_moves.costMinor` (`adjustment_postings.dart:181-201`). Both printed in the same report. | Drift: L2-11. |
| **Profit** | (a) Books P&L (Home business, Money screen, Insights, report); (b) `SpaceSummary.profitMinor` role path (Pay yourself, other kinds); (c) Tax `profitMinor` = income − costs, Tax expense excluded; (d) P&L costs include Tax expense (legacy WHT, KRA payments). | (a) ≠ (b): L2-6, L2-7. (a) vs (c) differ by tax lines by design but WHT treatment differs: L2-5. |
| **Cash book** | (a) Money screen `openings(betweenSpaces:true)`; (b) report export `openings()`. | L2-10. |

---

## 3. Confirmed inconsistencies (each has a failing test asserting the correct result)

### L2-1 (H, DB-7) Consulting Home "Received this month" ignores every normal invoice payment
- **Where:** `features/consulting/application/home_providers.dart:100` → `ConsultingBillingRepository.receivedBetween` (`data/repositories/consulting_billing_repository.dart:1758-1772`) reads only `client_receipts`. The only writer is `payOutsideInvoice` (`:1282-1333`), which **has no caller in `lib/`**. `recordPayment` / `allocate` / `matchPayment` / `payInvoices` write `invoice_payments` (`:926-1010, 1068-1174`).
- **Example:** KES invoice for 100,000 issued 5 Nov, `recordPayment` 20 Nov. Invoice row: outstanding 0 (paid). Books: Owed to you cleared. Home: "Nothing received yet this month."
- **Expected:** `received['KES'] == 10,000,000` (minor); with WHT 5,000 and charge 500, `9,450,000` (cash only). **Actual:** `null`.
- **Also:** `client_receipts` is not in `ledgerTableUpdates`, so even the dead path would not refresh.
- **Test:** `test_audit/lin_biz_home_received_test.dart` — 2 fail, 1 control passes (reversal nets to 0; passes only because nothing is read).
- **Fix direction:** Received = Σ live `invoice_payments` kind `payment` (reversals netted, by `paidOn`, per `receivedCurrency`) + client credits kind `unapplied` from receipts + `client_receipts` until retired; better, read cash received from the journal (debits to money accounts / Payments to match from consulting sources) — see §5 `cashReceived`.

### L2-2 (H, DB-6) Business Home "clients owe" and the older Invoices list count a reversal as a second payment, and read consulting invoices through legacy rules
- **Where:** `features/invoices/application/invoice_providers.dart:66-105` (`invoicesProvider`) sums `appliedMinor` of every `invoice_payments` row for the invoice where `!onSale`; `InvoicesRepository.payments()` (`data/repositories/invoices_repository.dart:257-289`) returns reversal rows (`reversesId` set) as ordinary positive payments, and `all()` (`:228-237`) returns consulting invoices too. Consumers: `owedTotalsProvider` (`:159-173`) → business Home Hours card (`features/home/presentation/home_screen.dart:867-879`), older Invoices screen, remind sheet, contracts/engagements (`contract_providers.dart:154`, `engagement_providers.dart:88`), `yearBankCostsProvider`.
- **Example:** invoice 100,000 paid in full, then reversed (bounced). Consulting screens and Books: owed 100,000. Business Home / older Invoices: left 0, status paid, waiting 0. Part payment 40,000 then reversed: legacy left 20,000 vs 100,000.
- **Expected:** legacy left = consulting outstanding = Books Owed to you = 10,000,000. **Actual:** 0 and 2,000,000.
- **Test:** `test_audit/lin_biz_owed_paths_test.dart` — 2 fail, control (unpaid invoice) passes.

### L2-3 (M, DB-32) Consulting withholding does not reduce the income tax still to pay
- **Where:** `features/tax/application/tax_providers.dart:174-180` counts `withheldMinor` only for `JournalSource.withheld` lines on the Tax account; consulting WHT posts Dr Withholding tax credit (asset) under `JournalSource.consulting` (`domain/consulting/billing/books_journal.dart:35`). `IncomeTaxEstimate.leftMinor` (`domain/tax/tax_estimate.dart:227-229`) = tax − withheld − paid; month rows add `f.withheldMinor` (`tax_providers.dart:343`).
- **Example:** consulting fee 100,000, client withheld 5,000. Books WHT credit 5,000. Tax figures: income 100,000 (agrees), withheld **0**.
- **Expected:** 500,000 minor. **Actual:** 0.
- **Test:** `lin_biz_wht_paths_test.dart` "Tax: consulting WHT counts against income tax still to pay" — fails; control (Books hold the credit) passes.

### L2-4 (M, DB-32) Tax screen's withheld list and "certificates to collect" omit consulting withholding
- **Where:** `data/repositories/tax_repository.dart:90-104` filters `invoicePaymentId IS NULL` (comment: "joins the tax figures with doc 15 §D"); `TaxView.withheld`, `certificatesToCollect` (`tax_providers.dart:250-257`, `tax_screen.dart:94-96`). Consulting Home lists only the other half (`withholdings()`, `consulting_billing_repository.dart:1183`). A separate card (`consultingWhtProvider`, `tax_screen.dart:587`) shows a KES total with no ledger refresh.
- **Expected:** one list of the year's withholdings (both paths). **Actual:** 0 of 5,000.
- **Test:** `lin_biz_wht_paths_test.dart` "the year's withheld list includes consulting WHT" — fails. (Deliberately deferred in code; reported because two screens now each show half.)

### L2-5 (M, DB-31) The same withholding is a P&L cost on one path and a balance-sheet asset on the other
- **Where:** legacy invoice / sale path `adjustment_postings.dart:147-156` posts Dr **Tax** (expense) / Cr Owed to you; consulting posts Dr **Withholding tax credit** (asset). `profitAndLoss` counts every expense-class line (`business_report.dart:223-229`), so the legacy path lowers reported profit by the WHT; the consulting path doesn't.
- **Example:** legacy withheld 5,000 → P&L costs 5,000, WHT credit 0.
- **Expected:** costs 0; WHT credit 5,000 (as consulting). **Actual:** costs 500,000 minor.
- **Test:** `lin_biz_wht_paths_test.dart` "legacy WHT is a tax credit too, not a P&L cost" — fails.
- **Migration note:** re-posting changes historical P&L for business spaces that used older invoices / waiting sales with withholding; needs a dated, reasoned repost and a before/after report.

### L2-6 (H, DB-8) "Profit this month": Home (Books, accrual) vs Pay yourself sheet (role path) disagree for an unpaid invoice
- **Where:** Home business card `home_screen.dart:729-742` replaces totals with `businessProfitProvider`; the Pay yourself sheet reads `spaceSummaryProvider.figureMinor` directly (`sales/presentation/records_sheets.dart:963`) → `SpaceSummary.of` over `categoryEntries` (`spaces_providers.dart:226-261`, `space_summary.dart:51-129`). Both headed "Profit this month" (`space_summary.dart:152`).
- **Example:** consulting invoice 100,000 issued 5 Nov, unpaid. Home: 100,000. Pay yourself: 0.
- **Expected:** equal (or the sheet labels a defined cash metric). **Actual:** 10,000,000 vs 0.
- **Test:** `lin_biz_profit_paths_test.dart` — fails. Relates to doc 19 E-H5 (space summary role path vs journal).

### L2-7 (H, DB-8) Same pair, opposite direction: October invoice paid in November is November profit on the role path
- **Where:** as L2-6; the journal replaces the linked receipt's income (`journal_repository.dart:496-507`, doc 18 §7.3), the role path does not know about the link.
- **Example:** issued 31 Oct, 100,000 lands in the bank 20 Nov categorised Sales and matched. Books November profit 0; Pay yourself 100,000 (and a farm/rental space's Home would behave the same way for any linked receipt).
- **Expected:** 0 both. **Actual:** 0 vs 10,000,000.
- **Test:** `lin_biz_profit_paths_test.dart` — fails.

### L2-8 (M, DB-11, DB-12) Financially significant business tables are missing from the shared ledger invalidation
- **Mechanism:** every ledger-reading provider watches `ledgerChangesProvider` (`transactions_repository.dart:1581-1589`), which counts `ledgerTableUpdates(db)` (`:1531-1575`); `readJournal`'s shared read is keyed by `JournalRepository.generation`, counted from the same stream (`journal_repository.dart:1374-1382, 1388-1415`). The journal posts from more tables: `ConsultingJournal.dependencies` (`consulting_journal.dart:33-40`) and `BooksAdjustmentsJournal.dependencies` (`books_adjustments_journal.dart:30-43`).
- **Missing from `ledgerTableUpdates` (journal sources, insert never refreshes):** `invoice_write_offs`, `client_credits`, `reimbursable_expenses`, `fx_snapshots`, `debt_interest_adjustments`. (`fx_snapshots` only reaches it on DELETE via drift's ON DELETE propagation to `invoice_payments`.)
- **Missing, read by providers that refresh only on ledgerChanges:** `client_receipts`, `client_receipt_entries`, `credit_notes`, `credit_note_lines`, `expense_allocations`, `tax_obligations`, `tax_payment_allocations`, `tax_obligation_amendments`, `day_closes`, `period_closes`, `reconciliation_exceptions`, `etims_documents`.
- **Consulting actions invalidate only `invoiceRowsProvider`** (`consulting/application/invoice_providers.dart:96`; reconciliation `:138-142` adds `reconciliationProvider`). So after a write-off, keep-as-credit, refund, release-to-income, expense approval or certificate amount, Books, Home profit, Tax, business report and Balances keep the old figures until an unrelated write.
- **Example:** invoice 100,000 owed; forfeit 26 Nov (as `InvoiceActions.forfeit` does). Books still show Owed to you 100,000, Bad debt 0.
- **Tests:** `lin_biz_invalidation_test.dart` — "every table the journal posts from refreshes the ledger" (5 missing), "money-bearing business tables … refresh it" (12 missing), "a write-off reaches the open Books" (100,000 vs 0): all fail.

### L2-9 (M, DB-13) The journal keeper never posts consulting writes; a month close can snapshot a journal without them
- **Where:** `JournalKeeper.start` follows only transactions, payees, categories, accounts, declined_transfers, balance_records (`journal_repository.dart:1322-1335`). Reads sync first (`entries()` `:723-727`), but `JournalRepository.balances(at:)` reads stored postings without a sync (`:877-895`) and is used by **closeMonth** (`features/balances/application/ledger_controls_actions.dart:86-89`) and Balances (`balances_providers.dart:306`, synced there by an earlier read).
- **Example:** keeper running; invoice issued 5 Nov; month snapshot at 1 Dec has no Owed to you.
- **Expected:** 10,000,000. **Actual:** null.
- **Tests:** `lin_biz_invalidation_test.dart` "the journal keeper posts consulting writes as they happen" (all 6 consulting deps missing) and "a month closed after issuing an invoice holds its receivable" — both fail.
- **Fix direction:** keeper follows the union of journal dependencies (one constant shared with `ledgerTableUpdates`), and `closeMonth` calls `sync()` before `balances()`.

### L2-10 (M, DB-34) Business report export's cash book drops the owner's accounts that the Money screen shows
- **Where:** Money screen `cashBookProvider` uses `openings(betweenSpaces: true)` (`books/application/cash_book_providers.dart:23-25`); report export uses `reportCashBookProvider` with `openings()` (`business_insights/application/business_report_providers.dart:221`), which excludes `ownersAccount`, `heldForSpace`, `paidBySpace` (`domain/enums.dart:37-38`). `CashBook.of` includes owner's-account lines only when given those accounts (`domain/books/cash_book.dart:92-99`, decision 0027).
- **Example:** shop M-Pesa +3,000; owner's M-Pesa +2,000 and −500 (business money). Screen in 5,000; exported report in 3,000.
- **Expected:** export = screen. **Actual:** 300,000 vs 500,000 minor.
- **Test:** `lin_biz_export_vs_screen_test.dart` — fails.

### L2-11 (L, DB-35) Stock value on the Stock screen / report Stock section differs from the balance sheet's Stock
- **Where:** `Item.valueMinor` = round(stock × average) per item (`domain/stock/stock.dart:56`), from the persisted `items` cache; journal Stock = Σ per-move rounded `costOf` (`stock_repository.dart:151-158, 344-368`; `adjustment_postings.dart:181-201`). Both printed in one report (`report_content.dart:286/474` vs `:328-335`).
- **Example:** 2 kg at 0.33/kg, ten 0.1 kg spoilage counts → 1 kg left. Screen 0.33; balance sheet 0.36 (each 0.1 kg write-off rounds 3.3 → 3).
- **Expected:** 33. **Actual:** 36. Drift grows with every fractional move.
- **Test:** `lin_biz_stock_value_test.dart` — fails.

### L2-12 (M, DB-6) Your year treats every consulting invoice as never paid
- **Where:** `wrapInvoices` (`data/repositories/year_review_queries.dart:11-63`) reads `InvoicesRepository.all()` (consulting included) and decides paid-on from sales / sale_payments / loan_payments; consulting invoices have no sale, and `invoice_payments` are not read.
- **Example:** consulting invoice paid in full 20 Nov → `paidOn` null.
- **Test:** `lin_biz_owed_paths_test.dart` "Your year: a consulting invoice paid in full has a paid day" — fails.

---

## 4. Hypotheses and policy gaps (not confirmed by test)

- **L2-H1 Tax statutory rate path is mostly dead.** `taxFigures` converts at the statutory KES rate only when an entry is still in its own currency (`tax_providers.dart:155-166`), but `booksProvider` passes a converter, so every convertible foreign entry arrives already in base at the day rate (`journal_repository.dart:836-840`). Tax would then use day rates, not the schema-84 statutory rate, for foreign transaction income. Needs a test with a USD receipt plus a `taxKesRates` row.
- **L2-H2 Consulting foreign income in Tax.** Consulting entries convert at their frozen functional rate (`journal_repository.dart:782-792`), which is the accounting recognition rate, not necessarily the statutory one. Define which rate the tax base uses.
- **L2-H3 Turnover base is accrual journal income incl. non-sales income.** `taxKindFor(yearSalesMinor: year.incomeMinor)` and TOT months use every income-class line: Realised FX gain, Reimbursements recovered, Client credit released, Professional fees on issue (`tax_providers.dart:298-303, 318-327`). TOT is a gross-receipts tax; define the base explicitly (owner/tax adviser decision; doc 04).
- **L2-H4 P&L drops other currencies silently.** `profitAndLoss` and `taxFigures` skip entries whose currency ≠ base (`business_report.dart:220`); a foreign entry the converter could not convert (no rate) vanishes from profit with no "needs rate" note on the P&L (Tax shows one; P&L doesn't).
- **L2-H5 Lending / Goals "owed to you" exclude consulting receivables and credit-sale-free invoices**, while the Books balance sheet includes them (`lending_providers.dart:43`, `goals_overview_provider.dart:83`). Business spaces only; relates to E8.
- **L2-H6 (confirmed by code reading; part of DB-16) `JournalBalances` (readJournal) excludes all adjustment entries** (credit sales, stock, withheld, owed-before, hand interest, interest adjustments) but includes consulting entries (`journal_repository.dart:858-862`). Any reader of owed-to-you / borrowed / stock from `readJournal` gets a partial figure (money accounts are unaffected). Today no screen reads those from JB; the trap is for the shared query layer.
- **L2-H7 Forfeited consulting invoice in legacy readers.** A written-off invoice is outstanding 0 / excluded in consulting, but `invoicesProvider` knows nothing of `invoice_write_offs`; it stays "left" and overdue in business Home's owed card. Likely; one-line test to add with L2-2's fix.
- **L2-H8 Tabs are revenue on payment.** Open tabs (consumed goods) are not receivables in Books (`tabs_repository.dart:10-11`); a period end with open tabs understates revenue and owed-to-you. Probably acceptable as policy; should be stated.
- **L2-H9 Firefly and share sync carry transactions only** (`firefly_triggers.dart`, `share_triggers.dart`): consulting receivables, WHT credit, write-offs, credit sales and stock never reach Firefly or peers. A peer's (or Firefly's) P&L will be cash-basis and disagree with the owner's Books by construction. Needs an explicit decision (export journal entries, or label as cash ledger).

---

## 5. Proposed shared financial query layer (business scope)

Build on `JournalRepository.entries(live:true)` (synced) — **no second engine**.
One immutable snapshot per ledger generation, shared by all readers (extend
`journalAtGenerationProvider` to hold the full journal incl. adjustments, not
only `read()`'s JB subset).

### 5.1 Query parameters (all explicit, all required except where defaulted)

```
FinancialScope(
  space,                 // the open space DB; never merged across spaces
  period: [from, to),    // CalendarDate, business-day aware for retail
  currency: Presentation(base) | Original(code),   // never sum codes
  accounts: All | Set<BookAccount> | Wallets(ids) | ExcludeBetweenSpaces,
  basis: Accrual | Cash,
  evidence: All | VerifiedOnly,   // doc 19 §6.1 evidence status
  asOf: generation,               // the snapshot read
)
```

A filter narrows `accounts`/`period`; it never switches `basis` or drops
journal sources (the L2-6/7/10 pattern).

### 5.2 Authoritative definitions

| Metric | Definition (journal) | Closest existing function | Call sites to switch |
|---|---|---|---|
| `revenue(scope, Accrual)` | −Σ income-class lines excluding `realisedFxGain`, `clientCreditReleased` (other income) — split into `operatingRevenue` and `otherIncome` | `profitAndLoss` income (`business_report.dart:209`) | `SpaceSummary.of` inMinor (`space_summary.dart:117`), records_sheets.dart:963, Tax `taxFigures.incomeMinor` (as accrual base) |
| `cashReceived(scope, from clients)` | Σ debits to money accounts and Payments to match whose counter-line is Owed to you / Client credit / income, per original currency; reversals net | none (new); data in consulting postings + transaction entries | Consulting Home `received` (home_providers.dart:100), retire `receivedBetween` |
| `receivables(scope, asOf)` | balance of Owed to you (all sources: consulting, credit sales, owed-before), by original currency with functional total; aging from the consulting `InvoiceAccount` allocations, reconciled to the balance | `balanceSummary.owedToYouMinor` (`business_report.dart:258`); `InvoiceAccount` for per-invoice detail | `owedTotals` / `invoicesProvider` (business Home, older Invoices, remind, contracts), Lending owed for business spaces, `wrapInvoices` paid-on |
| `payables(scope, asOf)` | balance of Owed to suppliers + Client credit (liability) | `balanceSummary.owedToSuppliersMinor` | report, Money screen |
| `withholding(scope)` | Σ debits to Withholding tax credit (both paths after L2-5 repost); certificate status from `withheld_taxes` keyed by entry identity | none; `whtCreditsInKes` for KES conversion | `taxFigures.withheldMinor`, `TaxRepository.withheld`, `consultingWhtProvider`, Consulting Home WHT |
| `charges(scope)` | Σ Fees (Bank charges) lines incl. consulting bank-charge allocations | P&L cost line | Tax `costsMinor`, report |
| `profit(scope, basis)` | Accrual: revenue + other income − expense-class lines excluding income tax/KRA payments (tax shown below the line); Cash: `cashReceived − cashPaid` explicitly labelled | `profitAndLoss` | Home (all kinds), Money, Insights, Pay yourself, Tax profit |
| `stockValue(scope, asOf)` | balance of Stock account; `items` table becomes a rebuildable quantity cache, value derived from moves (or moves carry exact cost remainder so per-item value sums to the balance) | `books.balanceOf(stock)` | Stock screen (`stock_screen.dart:55`), report Stock section (`report_content.dart:335`) |
| `cashBook(scope)` | money + owner's accounts columns, always the same account set | `CashBook.of` | `reportCashBookProvider` to use `openings(betweenSpaces:true)` (or share `cashBookProvider`) |
| `taxBase(scope, kind)` | `turnover`: defined gross receipts (cash basis, operating revenue only) — owner decision; `incomeTax`: accrual profit before tax; foreign amounts at statutory rate stored on the entry | `taxFigures` | `taxViewProvider` |

### 5.3 Invalidation (one dependency list)

- Single constant `journalSourceTables = transactions… ∪ ConsultingJournal.dependencies ∪ BooksAdjustmentsJournal.dependencies ∪ {client_receipts, credit_notes, credit_note_lines, expense_allocations, tax_*, period_closes, reconciliation_exceptions, etims_documents}`; used by `ledgerTableUpdates`, `JournalKeeper.start`, and asserted by a test (the L2-8 test generalised: every table read by a ledger-watching provider must be in the list).
- `closeMonth` and any `balances()` reader call `sync()` first.
- Remove the per-action `invalidate(invoiceRowsProvider)` workaround once the stream covers the tables.

### 5.4 Schema consolidation notes (business scope; proposals, not approved)

- **Retire** `client_receipts` / `client_receipt_entries` (no writer in the UI; competing cash-received store) after confirming no rows exist on upgrade, or migrate any rows to `invoice_payments`-style allocations with `entryIds` relationship.
- **One invoice identity, two lifecycles:** keep the `invoices` table, but make `InvoicesRepository.all()` / `payments()` exclude consulting rows (`requestId IS NOT NULL`) until the legacy reader is retired; reversal rows must be netted in every reader (or a SQL view `live_invoice_payments`).
- **Withholding:** one posting rule (asset credit) for `withheld_taxes` regardless of origin; `withheld_taxes.invoicePaymentId` stays the link for consulting; legacy rows get a deterministic repost.
- **Stock:** `items.stockMilli/averageCostMinor` becomes a cache rebuildable from `stock_moves`; add a check that Σ item value = Stock balance per currency.
- Constraints: `invoice_payments.reversesId` UNIQUE (one reversal per row — today enforced only in code), FK `withheld_taxes.invoicePaymentId → invoice_payments`, idempotency key (`requestId`) UNIQUE on `invoice_payments` and `client_credits`.

### 5.5 Cross-feature acceptance (business scope; extend the L2 tests)

For one scope (space, month, KES, all accounts, accrual): Home business card =
Money profit = Insights P&L = report PDF/CSV P&L = Pay yourself figure; Consulting
Home owed (per currency, functional) = Books Owed to you (consulting part) =
business Home owed card; Tax withheld = Books WHT credit movement; Stock screen =
balance sheet Stock; Money cash book = exported cash book. Run after: invoice
issue, payment, part payment, reversal, write-off and its reversal, credit kept /
applied / refunded / released, expense approval, certificate amount, stock count,
sale on owner's line, category edit, space switch. Each write must refresh every
listed figure without a manual invalidate.

---

## 6. Test files and results

| File | Tests | Result |
|---|---|---|
| `test_audit/lin_biz_home_received_test.dart` | 3 | 2 fail (L2-1), 1 control pass |
| `test_audit/lin_biz_owed_paths_test.dart` | 4 | 3 fail (L2-2 ×2, L2-12), 1 control pass |
| `test_audit/lin_biz_wht_paths_test.dart` | 4 | 3 fail (L2-3, L2-4, L2-5), 1 control pass |
| `test/data/ledger_invalidation/lin_biz_invalidation_test.dart` | 5 | 5 fail (L2-8 ×3, L2-9 ×2) |
| `test_audit/lin_biz_profit_paths_test.dart` | 2 | 2 fail (L2-6, L2-7) |
| `test_audit/lin_biz_export_vs_screen_test.dart` | 1 | 1 fail (L2-10) |
| `test_audit/lin_biz_stock_value_test.dart` | 1 | 1 fail (L2-11) |
| `test/helpers/lin_biz_helpers.dart` | helper | — |

Command: `flutter test --no-pub test_audit/lin_biz_*_test.dart` → `+3 -17`.
Analyzer: `flutter analyze --no-pub --fatal-infos --fatal-warnings test_audit/lin_biz_*` → No issues found.
