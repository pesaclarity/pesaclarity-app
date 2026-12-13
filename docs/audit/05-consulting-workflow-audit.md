# 05 — Consulting workflow audit (CW-xx)

Scope: Client → Engagement → Contract → Deliverables → Billable work → Invoice → Payment → Reconciliation → Profitability → Tax, traced through `lib/src/features/{contracts,hours,invoices,people,documents,sales,stock,books,tax,business_insights,spaces}` on branch `claude/financial-audit` (from `origin/dev`). Evidence is code reading plus existing widget tests; tap counts are counted from widget keys/tests and marked **(est.)** where they are estimates of human timing. Synthetic data only.

## 1. Workflow trace

| Step | Where (screens / files) | Inputs needed | Links that exist | Gaps |
|---|---|---|---|---|
| Client | No client entity. Client is a free-text string on `Contracts.client`, `Engagements.client`, `HourEntries.client`, `Invoices.client` (`data/database/tables.dart:1313-1486`). `Contacts` (`tables.dart:1247`) holds only name/phone. People/"Clients" tab lists customers derived from credit sales (`people/application/people_providers.dart` `customersProvider` → `lendingRepository.lent()`). | Name typed on each record (autocomplete from history). | Case-insensitive string match for unbilled hours (`hours_repository.dart:124-135`); first-word match for payments (`invoice_payment.dart:311,342-343`). | CW-01, CW-02 |
| Engagement | `JobScreen` / `JobFormScreen` (`contracts/presentation/job_screen.dart`), `Engagements`/`Milestones`/`JobChanges` tables (`tables.dart:1381-1424`). Quote, milestones (% or amount), retention, WHT rate. | Client, name, currency, quote, milestones. | Milestone → invoice (`engagement_providers.dart:169-199`), retention invoice auto-made after last milestone. | No start/end, no status (won/lost/closed). |
| Contract | `ContractScreen` (`contract_screen.dart`), `Contract` (`domain/hours/contract.dart:68-150`). Day/hour/retainer pricing, part-day rule, min/max days, projects with own rate/currency, WHT, due days, pay-into account. | ~8-15 fields depending on pricing. | Contract → hours bill (`billContract`, `contract.dart:229-307`); retainer → month invoice (`contract_providers.dart:362-415`). | No contract dates/term/value cap; `InvoiceEvery` has one value (`monthEnd`, `contract.dart:40-47`). |
| Deliverables | Milestones only (engagements). Contract projects are rate buckets, not deliverables. | — | Milestone `doneOn` + `invoiceId`. | No deliverable for hourly/day contracts. |
| Billable work | `HoursScreen` + `LogHoursSheet` (`hours/presentation/`), contract `TimeScreen` ("Log today", "Fill the month", `time_screen.dart:243-275`). | Client, project, what, day, hours (+billable, rate). | Hours carry `invoiceId` lock (`tables.dart:1330`). | CW-05 (no expense → rebill link beyond typed "Cost passed on" lines). |
| Invoice | `MakeInvoiceScreen` (`make_invoice_screen.dart`), `ContractInvoiceScreen`, retainer/job buttons. `InvoicesController.create` (`invoice_providers.dart:214-250`). | Client; hours auto-listed; withholding; due; notes. | Hours/milestone/retainer → invoice; credit sale for KES only. | CW-03, CW-04, CW-06, CW-07 |
| Payment | `InvoicePaymentScreen` (`invoice_payment_screen.dart`), suggestions (`invoice_payments.dart:208-222`), auto-match for exact amount + name (`invoice_providers.dart:262-300`). | Choose money in, amount applied, arrived, rate. | Payment ↔ transaction (`InvoicePayments.transactionId`), FX breakdown, bank-cost tracking. | CW-08, CW-09, CW-10, CW-11 |
| Reconciliation | Invoice status derived (`invoice.dart:139-150`); "Waiting payments" card (`sales/presentation/waiting_payments_card.dart`). | — | `linkedMoneyIn` prevents one transaction paying twice. | No unapply/undo of a payment (CW-10). |
| Profitability | `business_insights` report (`report_content.dart`), Books money screen. | — | Business P&L by period. | CW-12: no per-client / per-contract profitability; hours have no cost rate. |
| Tax | `TaxScreen` (`tax/presentation/tax_screen.dart`), `WithheldTaxes` (`tables.dart:1277-1288`). | Certificate number per withholding row. | WHT credit created on full payment (`invoice_payments.dart:346-372`). | CW-13, CW-14; cash-basis/KES-only issues in doc 03/04 (`tax_providers.dart:222,241-261`). |

### Money states (contracted / earned / invoiced / collected / unbilled / receivable)

| State | Computed? | Where |
|---|---|---|
| Contracted | Engagements only (`quoteMinor` + changes). Contracts have no total value. | `tables.dart:1388` |
| Earned (work done, not yet invoiced) | Partially: unbilled hours exist as minutes; valued only inside the invoice draft (`make_invoice_screen.dart:102-140`) and contract month (`ContractMonth`). No ledger accrual. | — |
| Unbilled | Hours screen shows "not billed" **time**, not money (`hours_screen.dart:215,239`). Done-but-uninvoiced milestones shown on Job screen only. | — |
| Invoiced | `Invoices` totals. | `invoice_providers.dart:65-101` |
| Receivable | `owedTotalsProvider` (`invoice_providers.dart:127-175`) for invoices; Books AR only for KES invoices (credit sale) — see CW-04. | |
| Collected | `InvoicePayments` + credit-sale payments. | `invoice_providers.dart:80-90` |

No screen shows all six side by side for a client. **Product proposal — needs owner mockup approval:** a per-client "Contracted → Earned → Invoiced → Collected" strip on the client page.

## 2. Speed targets (step counts)

Counts are interactions (tap or field entry) from the tab root, from widget keys and the widget tests cited. Seconds are **estimates** (≈2-3 s per tap, 3-6 s per typed field), not measured.

| Task | Target | Path | Interactions | Est. time | Verdict |
|---|---|---|---|---|---|
| New client | <30 s | No "new client" action. A client exists once a contract/job/invoice/hours entry names it. Via contract: Clients tab → add → contract form (client, currency, pricing, rate, + optional) → Save. | ≥6 | 30-60 s (est.) | Misses for contract path; no lightweight client create (CW-01). |
| Routine invoice (contract month) | <30 s | Time tab → contract month → Invoice → (pay-into) → Save/Share. `contract_invoice_screen.dart`. | 3-4 | 10-15 s (est.) | Meets. |
| Routine invoice (free hours) | <30 s | Invoices tab → New → client → (hours auto-selected) → withholding → Save. `test/features/invoices/invoices_test.dart:451-497` taps: client, hours-detail ×2, withholding ×3, save. | 6-8 | 20-30 s (est.) | Borderline. |
| Retainer monthly invoice | <30 s | Reminder notification → Invoices (`reminder_taps_on_start.dart:20`) → retainer → Invoice. Not automatic. | 3-4 | 10-15 s (est.) | Meets, but manual (CW-06). |
| Expense | <10 s | FAB → "Add a transaction" (`home/presentation/add_menu.dart:30`) → amount, category, account → Save. | 5+ | 10-20 s (est.) | Misses; most expenses arrive via SMS parsing instead (0 taps). |
| Time entry | <10 s | Time → `hours-log` → client, project, what, hours → `hours-save` (`test/features/hours/hours_test.dart:157-188`). Contract "Log today" pre-fills client/project. | 6 (free) / 2-3 (contract Log today) | 15-25 s / 5-8 s (est.) | Free entry misses; contract path meets. |
| Payment match | 1 action | Exact amount + payer name: automatic (`invoice_providers.dart:258-300`, 0 taps). Otherwise transaction → suggestion → Payment → Save. | 0 / 3 | — | Meets for exact; 3 taps otherwise. |

## 3. Findings

### CW-01 — No client entity; clients are free-text strings
- Severity: High · Status: Architectural risk
- Refs: `tables.dart:1313-1486` (`client` text on HourEntries, Contracts, Engagements, Invoices); `hours_repository.dart:131-134` (case-insensitive equality); `invoice_payment.dart:311,342-343` (first-word grouping).
- Existing: "Acme Ltd" and "ACME Limited" are two clients; renaming a client leaves history split. Statements, unbilled hours and contract lookup each match strings differently (exact-ci vs first-word).
- Expected: one client record (id, legal name, KRA PIN, currency, default WHT, terms) referenced by id.
- Impact: missed unbilled hours on invoices; statements and "what X owes" understated; payment suggestions over-group (CW-09).
- Repro: log 2 h for "Acme Ltd", create invoice for "Acme Limited" → "Hours not billed yet" is empty.
- Proposed: `Clients` table + `clientId` FKs, migration that groups existing strings by normalised name with a manual merge screen. **Product proposal — needs owner mockup approval** for the merge UI.
- Regression test: repository test that hours, invoices, contracts for a renamed client resolve to one id.
- Migration: schema bump; backfill; share-sync payloads must carry ids.
- Implementation status: Not started.

### CW-02 — Mixed services + products business loses consulting navigation
- Severity: Medium · Status: Verified defect (design)
- Refs: `routing/app_shell.dart:156` (`sells == BusinessSells.services`), `:160-166` `tabsFor`.
- Existing: Clients/Time/Invoices tabs appear only when the business sells *only* services. A consultant who also resells licences gets Money/People/Stock; Time and Invoices become pushed sub-screens.
- Expected: services features available whenever services are sold.
- Proposed: derive tabs from a "bills time" flag rather than exclusive `sells`. **Product proposal — needs owner mockup approval.**
- Test: `tabsFor(SpaceKind.business, services: …)` with mixed setup.
- Status: Not started.

### CW-03 — Invoice creation is not atomic across number, sale and attachments
- Severity: High · Status: Verified defect (code reading)
- Refs: `invoice_providers.dart:216-250` — `repo.create` (own transaction, `invoices_repository.dart:156-209`), then `documentSettings.save(nextInvoice+1)` (:226-228), then `sell(...)` (:231-238), then `setSale` (:239), then attachments.
- Existing: four separate writes. A failure after `repo.create` leaves an invoice with no credit sale (not in receivables/books) or a reused number if the counter save fails (next invoice gets the same `AC-INV-00nn`). Number is read before insert with no uniqueness constraint on `Invoices.number` (`tables.dart:1443`).
- Expected: one DB transaction; unique index on number.
- Repro: throw in `salesController.sell` in a test → invoice row exists with `saleId == null`, KES 100,000 missing from AR.
- Proposed: move counter and sale into the repository transaction; add `UNIQUE(number)`.
- Test: fault-injection test asserting all-or-nothing.
- Migration: unique index needs a duplicate check first.
- Status: Not started.

### CW-04 — Foreign-currency invoices are invisible to books/receivables until paid
- Severity: High · Status: Verified defect
- Refs: `invoice_providers.dart:229-240` (credit sale only when currency is base); `invoice_payments.dart:338-340` (`invoiceFeesPaid` on payment).
- Existing: a USD 5,000 invoice creates no credit sale, so People "owes" list, Books AR and the business report show nothing until money lands; revenue appears on cash date. Invoices tab does show it (`owedTotals`, converted at today's rate, `invoice_providers.dart:160-175`).
- Expected: receivable recognised at issue in invoice currency (with base translation), FX gain/loss on settlement.
- Impact: consultants billing in USD/EUR see understated receivables and lumpy revenue; the two "owed" figures disagree.
- Proposed: multi-currency receivable entries; see doc 02/03 for ledger design.
- Test: create USD invoice → AR and People owed include it.
- Status: Not started. Related to `net_worth.dart:43-52` non-KES drop.

### CW-05 — Billable expenses not linked to spend records
- Severity: Low · Status: Usability observation
- Refs: `make_invoice_screen.dart:600-640` ("Cost passed on" free lines).
- Existing: a cost already recorded as a transaction must be retyped on the invoice; no "rebillable" flag on transactions; no check that a cost is rebilled once.
- Proposed: pick from business transactions tagged rebillable. **Product proposal — needs owner mockup approval.**
- Status: Not started.

### CW-06 — Retainer invoices are reminders, not recurring invoices; duplicate guard is application-only
- Severity: Medium · Status: Verified defect (guard) / Usability observation (recurrence)
- Refs: `contract_providers.dart:146-156` (`retainerInvoiced` = any invoice with matching `billsFor`); `:376-402` (`lines: retainerInvoiced ? const [] : …`); reminder only (`domain/reminders/reminder_schedule.dart:367`).
- Existing: no unique constraint on `Invoices.billsFor`; guard reads `invoicesProvider` (async snapshot). Two devices in a shared space can each make the month's retainer invoice (sync conflict), and a stale provider can allow a second one with the fee line. `InvoiceEvery` has only `monthEnd`.
- Expected: unique `(billsFor)` where not null; optional auto-draft on invoice day.
- Repro: two share peers both tap Invoice for 2026-12 retainer offline → two invoices of the monthly fee after sync.
- Test: repository rejects second insert with same `billsFor`.
- Status: Not started.

### CW-07 — Hour lock can be overwritten (re-billing)
- Severity: Medium · Status: Verified defect (code reading)
- Refs: `invoices_repository.dart:204-207` — `update hourEntries where id IN hourIds` without `invoiceId IS NULL`.
- Existing: if a draft built from a stale unbilled list is saved after the same hours were invoiced (two screens open, or share sync), hours are billed twice and the first invoice loses its link.
- Expected: conditional update; abort if affected rows < hourIds.length.
- Test: create two invoices with the same hourIds → second fails.
- Status: Not started.

### CW-08 — No credit note, void or invoice edit
- Severity: High · Status: Verified defect (missing feature)
- Refs: `invoices_repository.dart:71-98` (interface: create, setSale, all, byId, paidBySale, payments, addPayments, setCertificate — no update/void/delete).
- Existing: a wrong invoice can only be left open forever or "paid"; its hours stay locked; the credit sale stays in AR.
- Expected: credit note (full/partial) that reverses AR, unlocks hours, keeps numbering audit trail (KRA eTIMS also requires credit notes).
- Status: Not started. **Product proposal — needs owner mockup approval** for the UI.

### CW-09 — Multi-invoice payment can mix currencies and clients
- Severity: Medium · Status: Partly confirmed (code reading; no failing test yet)
- Refs: `invoice_payment.dart:308-315` (groups by `_firstWord(client)` regardless of currency); `invoice_payments.dart:171` (`currency` = first invoice's), `:290-293` (`applied` in each invoice's own currency, `arrived` split in proportion across them).
- Existing: "Acme Ltd" (KES) and "Acme Consulting" (USD) group; a KES payment is suggested for both; arrived is split by weights that mix KES and USD minor units.
- Expected: group only same normalised client and same currency.
- Repro: KES 50,000 open for "Acme Ltd", USD 400 open for "Acme Consulting", money in KES 101,600 at 129 → suggested as one set.
- Test: `suggestInvoices` never returns a mixed-currency set.
- Status: Not started.

### CW-10 — Payments cannot be undone; overpayment is dropped
- Severity: Medium · Status: Verified defect
- Refs: `invoices_repository.dart:91-96` (add only); `invoice_payment_screen.dart:236-242` (`maxMinor: plan.leftMinor`).
- Existing: a mis-matched payment can't be unapplied. Money above the invoice balance can't be recorded as client credit/advance; the excess stays an unexplained inflow.
- Expected: unapply with audit; on-account credit applied to the next invoice.
- Status: Not started.

### CW-11 — WHT credit silently skipped without an FX rate; certificate tracked twice
- Severity: Medium · Status: Verified defect
- Refs: `invoice_payments.dart:354-359` (`if (rate == null) return;`), `:375-382` (`setCertificate` touches only `Invoices.certificateOn`); `tax_screen.dart:474-560` edits `WithheldTaxes.certificate`.
- Existing: for a USD invoice paid offline with no cached rate, no withheld-tax row is written, so the tax estimate over-states tax due by the WHT amount, with no message. Marking a certificate received on the invoice does not fill the tax screen's certificate number, and vice versa (duplicate entry).
- Repro: USD 1,000 invoice, WHT 5 %, no rates cached → pay in full → Tax screen "Withheld by clients" unchanged (USD 50 ≈ KES 6,450 missing).
- Proposed: record withheld in invoice currency and convert later / ask for a rate; link `WithheldTaxes` to `invoiceId`.
- Test: payment with null rate still creates a pending withheld row.
- Status: Not started.

### CW-12 — No per-client or per-contract profitability
- Severity: Low · Status: Product proposal — needs owner mockup approval
- Refs: `business_insights/application/report_content.dart` (business-level only); `HourEntries` has `rateMinor` (bill rate) but no cost rate.
- Proposed: client P&L = invoiced − rebilled costs − attributed expenses; effective rate = invoiced / hours.

### CW-13 — Tax ignores non-KES consulting income (cross-ref)
- Severity: High · Status: Fix tracked in doc 04; cross-reference `tax_providers.dart:222` (non-KES sales dropped), `:241-261,320` (cash basis by paid month). Consulting in USD is the main exposure. Not duplicated here.

### CW-14 — Partial payments and WHT
- Severity: Low · Status: Usability observation
- Refs: `invoice_payments.dart:354`.
- Existing: WHT credit is recorded only on the final payment, at that day's rate; part-paid invoices show certificate "waiting" (`invoice_payments.dart:388-402`) although no WHT has been booked. Defensible, but the Tax screen and invoice disagree during the gap.

## 4. Duplicate entry summary

| Data | Entered in | Times |
|---|---|---|
| Client name | contract, job, hours, invoice, contact | up to 5 (CW-01) |
| WHT rate | contract, job, invoice withholding sheet, "remember for client" (`make_invoice_screen.dart:873`) | 3 places |
| Certificate | invoice + tax screen | 2 (CW-11) |
| Rebillable cost | transaction + invoice line | 2 (CW-05) |
