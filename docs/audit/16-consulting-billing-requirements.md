# 16 — Consulting billing requirements (real-world workflow)

Owner requirements, December 2026. Schema for them is in doc 15 §B, §C,
§F (approved 2026-12-14). Mockups 10–16 (`docs/audit/mockups/`) approved
2026-12-14. The calculation core exists as pure domain code in
`lib/src/domain/consulting/billing/` with the acceptance fixture in
`test/money_audit/consulting_october_fixture_test.dart`.

## 1. Billing arrangements

- Hourly, daily, monthly retainer, fixed price, milestone, and mixed
  arrangements on one client.
- Configurable working-day length (default 8 h); partial days prorated
  exactly (4 h = ½ day); days are exact fractions, never rounded early.
- Effective-dated rates; a rate change never alters billed work.
- Multiple projects per client; consolidated or per-project invoices.
- Rate snapshot stored on each billable entry and invoice line.

## 2. Timesheets

- Entry: client / engagement / project, task, date, duration, billable
  flag; many entries per day; manual entry and timer.
- Weekly and monthly views; copy recurring entries; bulk edit; approval.
- Billed / unbilled state; an entry can never be billed twice.
- Exact arithmetic in minutes; timer durations exact, no block rounding.

## 3. Monthly billing

- Bill a client for a month or a custom period; a draft is reviewed
  before issue.

## 4. Reimbursable expenses

- Supplier, original date, amount and currency, tax part,
  discounts/credits, receipt, payment status, eligibility, reimbursed
  amount, invoice allocation, status.
- Many expenses can form one invoice line, each traceable; no expense is
  reimbursed twice.
- Recoveries are kept distinct from professional revenue.

## 5. Multi-currency

- Billing, supplier, invoice, statutory, settlement and display
  currencies are distinct.
- Store the original amount, rate, rate source and date; snapshot at
  issue; FX gain/loss on settlement.
- Never substitute a missing rate; never recompute an issued invoice.

### 5.1 Consultant-controlled exchange rates (owner, 2026-12-14; replaces default 3)

- Sources: manual; client agreed rate; engagement rate; previously used
  rate; online only as an optional suggestion the person asks for.
  Online availability never blocks anything; everything works offline.
- Suggestion order: engagement → client → last used for the pair →
  manual entry (`suggestRate`, `fx_choice.dart`).
- Preferred rates per client and engagement, effective-dated
  (`preferred_fx_rates`), added never edited.
- Separate rates for fees, reimbursements, settlement and statutory
  (`fx_snapshots.purpose`); invoice-level override before issue;
  explicit confirmation (`confirmRates`) required before Issue.
- Rates are exact decimals in millionths (never floats); always shown
  as pair, direction, rate, source, date (`RateChoice.label`).
  Missing, zero, negative, NaN or malformed rates are rejected.
- Issued invoices keep their approved snapshot and original amounts;
  nothing is recalculated.
- Mockup 18 approved with defaults: (1) settlement stores the amount
  actually received in the receiving account's currency and derives the
  rate (a typed rate is kept too); (2) realised FX is against the
  invoice (commercial) rate, the statutory rate is for tax only; (3)
  "Save as agreed rate" applies to the row changed; (4) a rate typed
  home→foreign is stored as foreign→home to 6 decimals with the typed
  figure and direction; (5) disabled Issue uses the normal style.
- **No currency is assumed.** Billing, receiving and base currencies
  are generic ISO 4217 with their own minor digits (JPY 0, KWD 3);
  the reference currency is the space's base currency
  (`BaseCurrency.code`), not KES. The October fixture merely uses EUR.
- Receiving currencies: a payment into an account in the invoice's
  currency converts nothing and books no FX; one in a third currency
  records the invoice→received rate (derived) and measures FX in the
  base currency with a rate of its own. FX on a foreign balance is
  realised when it is converted, against its carrying cost.
  **Carrying-rate method (accounting choice): weighted average of the
  balance's base-currency cost** (`ForeignHolding`). Unrealised
  revaluation is display-only, never posted. Mockup 18 panel C is one
  example of these paths.
- Pending: recording the conversion rate on own transfers between
  accounts (domain `ForeignHolding` is built and tested; wiring into
  transfers comes with the ledger checkpoints), and the rate picker
  screen (mockup 18).

## 6. Invoice template

- Supplier and client identity and tax IDs, number, issue date, service
  period, terms, project references, detailed entries, hours, days,
  rates, lines, extra charges, tax breakdown, invoice and reference
  currency with rate, payment instructions, notes.
- Summary and detailed-timesheet variants; paginated with repeated
  headers; branding and saved payment instructions.

## 7. Invoice package PDF

- Invoice + timesheet + supplier receipts (PDF / images) + eTIMS
  documents; preview, reorder, include/exclude; export and share in the
  app; originals preserved.

## 8. eTIMS

- Attach an externally issued eTIMS invoice; capture reference,
  currency, date, amount; reconcile against invoice components.
- Never new revenue. Do not assume reimbursements are excluded from
  statutory invoicing.
- Never fabricate identifiers, QR codes, signatures or KRA claims;
  validate tax treatment before automating anything.

## 9. Accounting and payment status

- Atomic issuance creating the receivable; partial and full payments,
  WHT, reimbursement settlement, bank charges, FX differences,
  overpayments, credit notes, reversals.
- Earned vs invoiced vs cash received vs outstanding, side by side, with
  WHT credited, bank charges, written off and realised FX reported apart
  (cash received never includes them; `BillingPosition`).
- Payment status (draft, unpaid, part paid, paid, forfeited) is kept
  apart from overdue (with days late), and both are read as at a date:
  later events never change an earlier report.
- **Invoice status is derived**, never a manual flag: Draft, Issued,
  Part paid, Paid, Overdue (from the due date), Forfeited (write-off).
- **Forfeit** records a reversible write-off / bad-debt entry with a
  reason and amount; nothing deleted; receivable cleared; overdue
  reminders stop; revenue earned/invoiced unchanged; bad debt expense
  recognised.
- **Time entries inherit** their invoice's status: unbilled, billed, part
  paid, paid, forfeited. Billed entries cannot be marked paid directly.
  Un-invoiced work can be settled "paid outside an invoice" (a receipt
  against the client linked to the entries), which blocks later billing.

## 10. Usability target

A full monthly package in under 2 minutes after setup, with no manual
day calculation, re-entry, spreadsheets, totalling, conversion, layout
recreation, external PDF merging or duplicate entries.

## 11. Acceptance fixture (October)

8 h day; EUR 60 a day; 26 entries, 176 h → 22 days exactly; fees
EUR 1,320.00; supplier invoices USD 116.00 + USD 147.35 = USD 263.35;
approved reimbursement EUR 249.39 **supplied** (no USD/EUR rate derived);
total EUR 1,569.39; EUR/KES 147.34 snapshot; fees KES 194,488.80;
reimbursement KES 36,745.12; total KES 231,233.92; eTIMS KES 194,488.80
reconciles to professional fees and adds no revenue. Also: rate snapshot
unaffected by a later rate change; no double billing; 4 h = ½ day; a
missing FX rate is an error. Status tests: partial then full payment,
overdue at a date, forfeit remaining after a part payment and its
reversal, entry status inheritance. **All pass** (doc 13 run 2).

The owner referred to a real invoice document; none reached this branch,
so only the figures above are used.

## 12. Owner-approved defaults (2026-12-14)

| # | Default | Where |
|---|---|---|
| 1 | eTIMS amount typed by the user; a mismatch against fees warns, never blocks export. | `EtimsDocument.reconcile` returns `none` → warning |
| 2 | Reimbursement entered per expense (explicit amount in invoice currency), summed into the invoice line; originals traceable. | `Reimbursement` + `SupplierCost` (to split per expense with §F `expense_allocations`) |
| 3 | ~~FX snapshot at issue date; default source CBK mean~~ **Replaced by §5.1** (consultant-controlled rates, confirmed before issue, frozen after). | `confirmRates`, `fx_snapshots` |
| 4 | Reference amounts (the space's base currency) on the client PDF, labelled "reference". | `ReferenceFigures` in `invoice_pdf.dart` |
| 5 | Timer durations exact; days never rounded. | `TimeEntry.minutes`, `Fraction` |
| 6 | Package document order saved per client as the default. | `savePackage(forClient:)`, `orderByKinds` |
| 7 | VAT wording "export of service, 0%" is a placeholder marked "confirm with tax adviser"; not shipped as fact. | `vatExportPlaceholder`, shown only when given |
| 8 | Part payment: every day on the invoice shows Part paid (no per-day allocation). | `InvoiceAccount.entryStatus` |
| 9 | A payment short only by recorded WHT / bank charge counts as Paid. | `AllocationKind.withheldTax` / `bankCharge` |
| 10 | Overdue: no grace period by default; configurable per client. | `InvoiceAccount.graceDays` |
| 11 | Partial forfeit only of the remaining balance; reversible. | `InvoiceAccount.forfeit` / `reverse` |

## 13. Screens

Approved mockups: 04–09 (consulting home, client workspace, engagement,
time-to-invoice, payment reconciliation, tax centre) and 10–16
(timesheet incl. timer, time entry, monthly billing, reimbursable
expense, invoice package, invoice template, payment status). Schema groups
landed (schema 71–79, doc 15 §F.1) and the repository runs the October
fixture end to end (`test/money_audit/consulting_october_repository_test.dart`).
PDF and package are built (checkpoint 3): the invoice PDF renders
documents in the package's order (`PackagePart`), skips those left out,
copies kept documents as page pictures (originals untouched), shows the
reference-currency figures at the approved rate labelled "Reference
only, not the amount to pay" (default 4), formats amounts by the
invoice currency's own digits, keeps the existing page X of Y, repeated
table headers, branding, logo and saved payment details, and still says
"This is not an eTIMS tax invoice". The package order is saved per
invoice and, on request, per client by kind (default 6,
`client_package_defaults`). VAT wording is only the placeholder
`vatExportPlaceholder` ("confirm with tax adviser") and is shown only
when passed (default 7); nothing about eTIMS or KRA is generated.
`InvoiceSender.packageFile/sharePackage` export and share in the app.
Screens are not built yet. Status of the independent review of PR #618
(2026-12-14): items 1–7 done at domain/repository level (see doc 12);
item 8 (rate picker UI) comes with the screens; items 9 (realistic
multi-project fixture; a real redacted owner invoice is still wanted)
and 10 (posting the new path once into the Books) are pending.
Second owner review (2026-12-14, at 4857b15): exact typed rates,
write-offs as at their date with later-history checks, write-off date
order, overflow-safe arithmetic throughout, atomic payment outside an
invoice, repository position as at a date and run-time validation of
the remaining money inputs are done at domain/repository level (doc 12).
A typed rate's decimal mark is kept on `RateChoice`; the snapshot row
stores the text as typed and the canonical rate, and nothing re-parses
it. Storing the mark itself would need a new column (not proposed yet).

**Books adjustments and the invoice PDF (2026-12-15).** The legacy credit
sale, credit purchases, stock, withheld tax and interest adjustments now
post once into the space journal with deterministic identities, beside
the consulting entries and under the same guard and post-forward rule, so
a consulting invoice and its legacy credit sale are reconciled in one
journal (the §11 skip still applies). The invoice PDF prints every amount
with the currency's minor digits ("1,320.00", JPY 0, KWD 3), including
the reference-currency line. Stock bought to sell, interest paid by
hand and what was owed before the records followed (run 53), so the Books
read only the journal; withheld tax and owed-before still post by the
open space's kind on older, unmarked databases.
