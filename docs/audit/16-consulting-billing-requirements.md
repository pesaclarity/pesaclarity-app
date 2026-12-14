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
- Earned vs invoiced vs collected vs outstanding, side by side.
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
| 3 | FX snapshot at issue date; default source CBK mean; user may change source/rate before issue; frozen after. | `FxSnapshot` (source stored) |
| 4 | KES reference amounts on the client PDF, labelled "reference". | PDF layer (pending) |
| 5 | Timer durations exact; days never rounded. | `TimeEntry.minutes`, `Fraction` |
| 6 | Package document order saved per client as the default. | `invoice_package_items` / client setting (pending) |
| 7 | VAT wording "export of service, 0%" is a placeholder marked "confirm with tax adviser"; not shipped as fact. | Template (pending) |
| 8 | Part payment: every day on the invoice shows Part paid (no per-day allocation). | `InvoiceAccount.entryStatus` |
| 9 | A payment short only by recorded WHT / bank charge counts as Paid. | `AllocationKind.withheldTax` / `bankCharge` |
| 10 | Overdue: no grace period by default; configurable per client. | `InvoiceAccount.graceDays` |
| 11 | Partial forfeit only of the remaining balance; reversible. | `InvoiceAccount.forfeit` / `reverse` |

## 13. Screens

Approved mockups: 04–09 (consulting home, client workspace, engagement,
time-to-invoice, payment reconciliation, tax centre) and 10–16
(timesheet incl. timer, time entry, monthly billing, reimbursable
expense, invoice package, invoice template, payment status). Screens are
built after the schema groups land (doc 15 §F); none are built yet.
