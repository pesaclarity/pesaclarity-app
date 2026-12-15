# 18 — Proposal: consulting invoices in the Books (review item 10)

Status: **architecture approved by the owner (2026-12-14); the §13 schema
and accounting policies approved with corrections (review at f92c20a,
2026-12-14). This revision records those approvals (§14) and makes the
corrections. Not built yet; implementation follows this revision.**
Branch `feat/financial-and-consulting-rehabilitation`. Synthetic figures
only. All amounts are minor units shown as major for reading.

## 1. Problem

The consulting path (schema 71–79) keeps its own read-time journal per
invoice (`ConsultingBillingRepository.journal`, `BillingPosting`): issue,
allocations, withholding, bank charges, write-offs and reversals, balanced
per currency. The space's Books (`Books.of`, `booksProvider`) do not see
any of it. Today:

- revenue for a consulting invoice reaches the Books only when the client's
  payment arrives as a bank or M-Pesa transaction categorised as income, so
  income is recognised on cash, not on issue;
- the receivable, withholding tax credit, bank charges, bad debt and
  realised FX are missing from the Books;
- if both were simply added, a payment categorised as income would count
  the revenue twice (once on issue, once on cash), and the legacy invoices
  feature's credit sale (`JournalSource.creditSale`) could duplicate the
  receivable for an invoice made on the old path.

## 2. Decisions the owner approved (2026-12-14)

1. **Accrual.** Professional revenue is recognised on issue, not on cash.
2. **Fixed accounts** Reimbursements recovered, Realised FX gain and
   Realised FX loss, with the classifications in §4.
3. **Money in transit** for cross-currency settlement, on condition that a
   completed settlement leaves no balance in it (§6, §7).
4. **Scope.** Consulting spaces and business spaces with invoicing on. A
   Personal space never gets a receivable, consulting revenue or a business
   withholding tax credit from these postings (§10).
5. **Read-time journal**, provided it is historically exact, has
   deterministic posting identities, reconciles and can be audited (§9).
   Schema only where needed, and only after approval (§13).

## 3. Principles

- **One recognition per fact.** Revenue is recognised once, on issue. Cash
  clears a receivable; it never earns revenue again. A cost is an expense
  once, or a recoverable once (§8), never both.
- **Two balances, both checked.** Every posting carries its amount in the
  original currency **and** in the space's functional currency (KES for the
  fixtures). The Books must balance per currency and in functional
  currency; the tests check both (§12).
- **Functional amounts are frozen at the event.** A foreign-currency
  receivable is carried at the **accounting recognition rate** of its issue
  (§5). Whatever relieves it (cash, withholding, write-off) relieves it at
  that carrying amount. The difference between what was received in
  functional currency and the carrying amount relieved is realised FX, and
  every realised FX line has an explicit counter-entry in the same posting.
- **Nothing recalculated.** No historical invoice, payment or report is
  recomputed from a current rate, a current client record or a current
  category.

## 4. Accounts

| Account | Kind | Statement | Notes |
|---|---|---|---|
| Owed to you (receivable) | Asset | Balance sheet, current assets | exists |
| Bank / M-Pesa accounts | Asset | Balance sheet, cash | exists |
| Money in transit | Asset (clearing) | Balance sheet; must be zero for completed settlements | exists (own transfers) |
| Payments to match | Asset (clearing) | Balance sheet; a reported payment not yet matched to bank/M-Pesa (§7) | **new fixed account** |
| Withholding tax credit | Asset | Balance sheet, tax recoverable | exists (business) |
| Client credit (unapplied receipts) | Liability | Balance sheet, current liabilities | **new fixed account** |
| Recoverable from clients | Asset | Balance sheet, current assets; on-behalf costs (§8) | **new fixed account** |
| Professional fees | Income | P&L, revenue | exists |
| Reimbursements recovered | Income | P&L, other operating income; principal-basis recoveries only (§8) | approved new account |
| Realised FX gain | Income | P&L, other income / finance income | approved new account |
| Realised FX loss | Expense | P&L, other expenses / finance costs | approved new account |
| Bank charges | Expense | P&L, operating expenses | exists ("Fees") |
| Bad debt | Expense | P&L, operating expenses | exists |

The three accounts marked **new fixed account** beyond the approved three
are proposed here and listed in §13 for approval.

## 5. Rate snapshots

Four rates are kept apart, each traceable to its own `fx_snapshots` row
(purpose, source, who confirmed it, when):

| Rate | Set by | Used for | Stored |
|---|---|---|---|
| **Commercial** | the consultant (client agreed, engagement, last used or typed; online only as a suggestion, only on request) | the invoice's figures in the reference currency | `invoices.fx_snapshot_id` (purpose `fees`), `reimbursement_fx_snapshot_id` (purpose `reimbursement`) — exists |
| **Accounting recognition** | defaults to the consultant-approved commercial rate; the consultant may confirm a separate one before issue (policy 1) | the functional amount the receivable and revenue are booked at | an `fx_snapshots` row with purpose `accounting`, linked from **`invoices.accounting_fx_snapshot_id`** (approved, v80+). Set once at issue — to the separate snapshot, or to a copy of the commercial one — and immutable afterwards: a trigger refuses any change once the invoice is issued |
| **Settlement** | the consultant, from the bank statement or M-Pesa message | the functional value of a payment and realised FX | `invoice_payments.fx_snapshot_id` (purpose `settlement`) — exists |
| **Statutory** | CBK on the receipt or certificate date, marked "verify with KRA" | tax figures only (turnover, the tax estimate). It never values a receivable, revenue or a Books entry. The WHT credit in the Books is the documented, legally recoverable amount on the certificate (§6.5), not a rate conversion | `invoice_payments.statutory_fx_snapshot_id` — exists |

An issued invoice's snapshots are immutable (`confirmRates` refuses after
issue). A new client rate applies from its date to new drafts only.

## 6. Postings by event

Notation: each line shows *currency amount* and, in brackets, its
functional value. Every posting balances in each currency (with Money in
transit pairing the currencies) **and** in functional currency. Dates are
the event's effective date.

### 6.1 Issue (issued on)

Same currency (KES invoice KES 100,000):

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Owed to you | KES 100,000.00 |
| Cr | Professional fees | KES 100,000.00 |

Foreign currency (EUR 1,000.00, accounting rate 147.34):

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Owed to you | EUR 1,000.00 (KES 147,340.00) |
| Cr | Professional fees | EUR 1,000.00 (KES 147,340.00) |

With reimbursement lines, the line amount credits Recoverable from clients
(on-behalf) or Reimbursements recovered (principal) at the reimbursement
snapshot (§8).

### 6.2 Same-currency settlement (KES 100,000 received in full)

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Bank (linked transaction) | KES 100,000.00 |
| Cr | Owed to you | KES 100,000.00 |

The linked transaction's own income credit is replaced by this credit
(§7.3), so revenue is not counted twice.

### 6.3 Cross-currency settlement — the golden scenario

EUR invoice 1,000.00; accounting rate 147.34 → receivable KES 147,340.00.
The bank receives KES 150,000.00 for the whole EUR 1,000.00 (settlement
rate 150.00).

Per-currency legs, through Money in transit:

| # | Dr / Cr | Account | Amount |
|---|---|---|---|
| a | Dr | Bank | KES 150,000.00 (KES 150,000.00) |
| a | Cr | Money in transit | KES 150,000.00 (KES 150,000.00) |
| b | Dr | Money in transit | EUR 1,000.00 (KES 147,340.00) |
| b | Cr | Owed to you | EUR 1,000.00 (KES 147,340.00) |
| c | Dr | Money in transit | KES 147,340.00 (KES 147,340.00) |
| c | Cr | Money in transit | EUR 1,000.00 (KES 147,340.00) |
| d | Dr | Money in transit | KES 2,660.00 (KES 2,660.00) |
| d | Cr | Realised FX gain | KES 2,660.00 (KES 2,660.00) |

Leg c is the conversion: the EUR in transit leaves at its carrying value.
Leg d is the realised FX with its counter-entry in transit.

Result:

| Check | Value |
|---|---|
| Owed to you, EUR | 1,000.00 − 1,000.00 = **0.00** |
| Owed to you, functional | 147,340.00 − 147,340.00 = **0.00** |
| Money in transit, EUR | +1,000.00 − 1,000.00 = **0.00** |
| Money in transit, KES | −150,000.00 + 147,340.00 + 2,660.00 = **0.00** |
| Bank | **KES 150,000.00** |
| Professional fees (from issue) | KES 147,340.00; **additional revenue on settlement 0.00** |
| Realised FX gain | **KES 2,660.00** = `realisedFx` |
| Unexplained clearing balance | **0.00** |

A loss is the same with leg d reversed: Dr Realised FX loss / Cr Money in
transit (KES).

**The exchange bridge, reconciled.** Money in transit is kept as one
sub-account per currency (Money in transit · EUR, Money in transit · KES).
Every cross-currency event posts the same four legs:

1. *Cash leg* (received currency): Dr Bank / Cr bridge · KES, received amount.
2. *Receivable leg* (invoice currency): Dr bridge · EUR / Cr Owed to you, applied amount at carrying value.
3. *Conversion leg*: Dr bridge · KES (carrying value) / Cr bridge · EUR (applied amount), one posting balanced in functional currency.
4. *Difference leg* (functional currency): the received amount minus the carrying value, to Realised FX gain (Cr) or loss (Dr), against bridge · KES.

| Check after one settlement | bridge · EUR | bridge · KES | functional total |
|---|---|---|---|
| leg 1 | — | −150,000.00 | −150,000.00 |
| leg 2 | +1,000.00 (+147,340.00) | — | +147,340.00 |
| leg 3 | −1,000.00 (−147,340.00) | +147,340.00 | 0.00 |
| leg 4 | — | +2,660.00 | +2,660.00 |
| **Balance** | **0.00 (0.00)** | **0.00** | **0.00** |

Each currency balances on its own (EUR: legs 2 and 3; KES: legs 1, 3 and
4), and the functional column balances, so a completed settlement leaves
no clearing balance. A test asserts both bridge sub-accounts are zero
after every completed settlement, partial or full.

### 6.4 Partial payments at different rates

Same invoice. EUR 400.00 arrives as KES 59,200.00 (148.00), later EUR
600.00 as KES 87,600.00 (146.00).

Payment 1 relieves EUR 400.00 at its carrying value 400 × 147.34 = KES
58,936.00 → gain KES 264.00 (legs a–d as in §6.3).

Payment 2 relieves the **rest** of the carrying value, KES 147,340.00 −
58,936.00 = 88,404.00 (not a rate × amount recomputation, so rounding can
never leave a functional residue on a settled receivable) → loss KES
804.00: Dr Realised FX loss 804.00 / Cr Money in transit KES 804.00.

Totals: receivable EUR 0.00 and KES 0.00; bank KES 146,800.00; net
realised FX −540.00 (264.00 gain, 804.00 loss, shown apart); transit 0.00.

Rule: an allocation that brings the outstanding to zero relieves the
remaining carrying value; any earlier allocation relieves applied × the
accounting rate, rounded half away from zero (`ratioRound`).

### 6.5 Withholding tax

KES invoice KES 100,000.00, client withholds 5 %:

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Bank | KES 95,000.00 |
| Dr | Withholding tax credit | KES 5,000.00 |
| Cr | Owed to you | KES 100,000.00 |

Foreign currency (October fixture: WHT EUR 66.00 on fees EUR 1,320.00).
The credit is booked at the **documented, legally recoverable amount**:
the KES figure on the withholding certificate (policy 2). Neither the
statutory rate nor the accounting rate is used to value it. The
receivable is relieved at its carrying value; the difference is
reconciled against that carrying value and posted to realised FX, since
it arises only from the currency in which the tax was settled. Example,
certificate KES 9,695.40:

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Withholding tax credit | KES 9,695.40 |
| Dr | Realised FX loss | KES 29.04 |
| Cr | Owed to you | EUR 66.00 (KES 9,724.44) |

Per currency: EUR −66.00 on the receivable is matched by the exchange
bridge as in §6.3 (EUR leg Dr bridge EUR 66.00 / Cr Owed to you; KES leg
Dr WHT credit 9,695.40, Dr FX loss 29.04 / Cr bridge KES 9,724.44;
conversion Dr bridge KES 9,724.44 / Cr bridge EUR 66.00), so the bridge
nets to 0.00 in both currencies. With no certificate yet, nothing posts:
the amount stays owed. The tax figures in the tax centre may show the
statutory (CBK) value beside it, marked "verify with KRA"; they never
change the Books.

### 6.6 Bank charges

Golden invoice, bank deducts KES 500.00 and credits KES 149,500.00:

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Bank | KES 149,500.00 |
| Dr | Bank charges | KES 500.00 |
| Cr | Money in transit | KES 150,000.00 |

Legs b–d as in §6.3 (gain still KES 2,660.00, measured on the gross
received). Charges recorded in the invoice currency post Dr Bank charges /
Cr Owed to you at carrying value.

### 6.7 Overpayment → client credit

The client sends KES 155,000.00 for the golden invoice. The consultant
confirms the applied amount (EUR 1,000.00) and the settlement rate
(150.00), so KES 150,000.00 settles the invoice and **KES 5,000.00 is a
client credit**, never income:

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Bank | KES 155,000.00 |
| Cr | Money in transit | KES 150,000.00 |
| Cr | Client credit | KES 5,000.00 |

Legs b–d as in §6.3. The credit stays until it is applied to another
invoice (Dr Client credit / Cr Owed to you), refunded (§6.8) or, by an
explicit person's decision with a reason, released (policy item, §13). A
receipt matched to no invoice at all is wholly a client credit.

### 6.8 Refund

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Client credit | KES 5,000.00 |
| Cr | Bank | KES 5,000.00 |

A refund larger than the credit is refused.

### 6.9 Write-off and its reversal

EUR 200.00 still owed, written off on 15 Jan 2027:

| Dr / Cr | Account | Amount |
|---|---|---|
| Dr | Bad debt | KES 29,468.00 |
| Cr | Owed to you | EUR 200.00 (KES 29,468.00) |

Its reversal (dated) posts the opposite lines on the reversal date; as-at
reports before that date still show the write-off.

### 6.10 Reversals of payments, withholding and charges

A reversal posts the exact opposite of the original posting — every leg,
including its realised FX and client credit — on the reversal's own date,
with its own identity (§9). Nothing is deleted or rewritten.

## 7. Payment reconciliation

### 7.1 States

| State | Meaning | Books |
|---|---|---|
| **Reported (unverified)** | the client says they paid; the consultant has no evidence | **Nothing.** Not an asset; the receivable is not settled and the invoice stays unpaid or overdue. Kept as a dated note on the invoice, shown in the reconciliation list as "client says paid" |
| **Confirmed, awaiting match** | the consultant has evidence (remittance advice, bank or M-Pesa statement line not yet imported) and confirms the receipt | Dr Payments to match / Cr Owed to you (with the bridge legs if cross-currency). Payments to match is a real asset: money received but not yet tied to its account transaction |
| **Received (matched)** | a bank/M-Pesa transaction is linked | Dr Bank / Cr Payments to match (or Cr bridge / Owed to you directly when linked at entry) |
| **Unmatched transaction** | a transaction categorised as a customer payment with no allocation | Dr Bank / Cr Client credit until allocated |
| **Reconciled** | every allocation of the payment is linked, amounts agree, and any difference is posted (charges, FX, client credit) | Payments to match and the bridge are zero for it |

Only confirmed or received payments are allocations. Recording a payment
asks which: "I have the money (link a transaction)" or "I have evidence
it was paid (confirm)". A client's word alone goes in as a note.

### 7.2 Workflow

The reconciliation list (mockup 08) shows reported payments with no
transaction and customer-payment transactions with no allocation, side by
side, with suggested matches (amount, date, client). Matching a reported
payment to a transaction posts Dr Bank / Cr Payments to match, so Payments
to match returns to zero. A difference is resolved explicitly (bank
charge, FX, client credit), never absorbed silently.

### 7.3 Rules the code must enforce

- The sum of allocations from one transaction never exceeds the
  transaction's amount (in its currency); refused otherwise.
- A transaction linked to an allocation never also posts as income: its
  income credit is replaced by the settlement posting (one cash posting).
- One payment may settle several invoices; several payments may settle one
  invoice. Each allocation is its own posting with its own identity.
- Invoice status (paid, part paid, overdue) and the receivable in the
  Books come from the same rows and must agree at every date (test §12).
- Editing or reversing a linked transaction never rewrites history: the
  earlier postings stand, and the change posts as a dated reversal and a
  new posting; a linked transaction cannot be deleted while allocated.

## 8. Reimbursements

Each reimbursable expense is on one of two bases, chosen when it is
recorded (policy and schema items, §13):

**On behalf of the client (disbursement).** The supplier invoice is the
client's cost the consultant paid for them.

| Event | Dr | Cr |
|---|---|---|
| Supplier paid (the expense's linked transaction) | Recoverable from clients | Bank |
| Invoice issued with the reimbursement line | Owed to you | Recoverable from clients |
| Genuine foreign-currency settlement difference (the cost was paid in one currency, recovered in another, and the rate moved) | Realised FX loss | Realised FX gain |
| Any other difference (a markup, an agreed fee, rounding) | — | not FX: left on Recoverable from clients and shown to the person to resolve (policy 3) |

The linked transaction's expense category is replaced by Recoverable from
clients, so the cost is never an expense **and** a recoverable. No revenue.

**Principal.** The consultant bought the service for their own work and
charges it on.

| Event | Dr | Cr |
|---|---|---|
| Supplier paid | the expense category | Bank |
| Invoice issued | Owed to you | Reimbursements recovered (income) |

Profitability per client shows fees, recoveries and the costs against them,
each once.

Statutory treatment (whether a recovery is in taxable turnover, and its
VAT) is **not** assumed: it is a per-expense setting, defaulting to
"included, verify", and the tax engine reads it, independently of the
Books basis.

## 9. Historical integrity and identities

- Every posting is dated by its event: issue, payment day, certificate day,
  write-off day, reversal day. As-at reports include only events on or
  before the date and not reversed by then (as `InvoiceAccount.*On` and
  `position(asOf:)` already do).
- Posting identity: `consulting/<invoiceId>/<event>/<rowId>[/leg]`, for
  example `consulting/47/payment/312/fx`. The same rows always give the
  same identities and amounts.
- Issued invoices are read from their stored lines and frozen snapshots
  (`figuresOf`), never from current client details, rates or categories.
- A category change on a linked transaction affects only how the Books
  name the account for that transaction's unallocated part; allocations
  keep their own postings.

## 10. Space isolation

The postings are generated for spaces of kind Consulting, or Business with
invoicing on. A Personal space never receives Owed to you, Professional
fees, the withholding tax credit or these clearing accounts from consulting
invoices; a payment that lands in a personal account is shown there as a
transfer from the business space, as money between spaces already works.

## 11. Legacy invoices

- **Identity.** An invoice on the consulting path has `invoices.request_id`
  set. A legacy credit sale (`JournalSource.creditSale`) is linked to its
  invoice through the sale's invoice link. The posting skips a credit sale
  whose invoice is a consulting invoice.
- **No silent merge or discard.** Where the link is missing or ambiguous
  (same client, number or amount and date on both paths), nothing is
  merged: both stay, and the case goes on the report below.
- **Reconciliation report.** A read-only screen and export listing, per
  affected invoice: legacy sale id, consulting invoice id, client, number,
  dates, amounts, the Books effect of each, and a status (linked and
  de-duplicated, possible duplicate, legacy only). The person resolves each
  possible duplicate explicitly; the resolution is recorded (schema item,
  §13).

## 12. Acceptance tests

A balanced journal is not enough: every test checks the expected balances
of the accounts named, per currency and in functional currency.

1. **October fixture** (fees EUR 1,320.00, reimbursements EUR 249.39 at
   147.34): issue → Owed to you EUR 1,569.39 (KES 231,233.92), Professional
   fees KES 194,488.80, reimbursements per basis; part payment and the rest
   with WHT EUR 66.00 → Owed to you 0.00 both ways; WHT credit at the
   statutory rate; FX as computed.
2. **Golden scenario** (§6.3): receivable 0.00, bank KES 150,000.00,
   realised FX gain KES 2,660.00, additional revenue 0.00, Money in transit
   0.00 in EUR and KES.
3. Same-currency settlement (§6.2) with the transaction categorised as
   income and as a customer payment: revenue counted once.
4. Realised FX loss (rate down) with its counter-entry.
5. Partial payments at different rates (§6.4): +264.00, −804.00, receivable
   0.00 in functional currency, no residue.
6. Overpayment → client credit KES 5,000.00; refund → 0.00; credit applied
   to a second invoice.
7. Withholding and bank charges (§6.5, §6.6).
8. Reimbursement recovery, both bases (§8): no expense counted twice; client
   profitability as expected.
9. A client-reported (unverified) payment posts nothing and leaves the
   invoice unpaid; a confirmed payment → Payments to match → matched →
   0.00; an unmatched customer-payment transaction → client credit →
   allocated.
9a. Exchange bridge: both sub-accounts (EUR, KES) and the functional
   total are 0.00 after every completed settlement (§6.3 table).
9b. WHT credit equals the certificate amount; the difference to the
   carrying value is realised FX; statutory rate absent from the Books.
9c. The accounting-rate snapshot is linked to its invoice at issue and
   cannot be changed afterwards.
10. One transaction across several invoices; an allocation beyond the
    transaction's amount refused.
11. Back-dated events and reversals: as-at reports before and after each,
    identical to the earlier figures for earlier dates.
12. Legacy duplication: an invoice on both paths posts once; an ambiguous
    one is reported, not merged.
13. Personal and Consulting space isolation.
14. Statements reconcile: receivables ageing = Owed to you; invoice status
    agrees with the Books at every date; trial balance = balance sheet +
    P&L, per currency and functional.
15. Migration of existing data: a copy of a production-shaped database
    (synthetic) at schema 79 produces the same results before and after,
    with the report listing every affected invoice.
16. Determinism: generating the journal twice gives identical identities
    and amounts.

## 13. For owner approval before any implementation

**Schema (none of it built):**

1. `client_credits` table (or equivalent) for unapplied receipts:
   client, currency, amount, source transaction or payment, day, applied
   to / refunded by, reverses. Overpayments need a home that is not an
   invoice row.
2. `reimbursable_expenses.basis` (`on_behalf` | `principal`) and
   `reimbursable_expenses.transaction_id` (the supplier payment), so a cost
   is recognised once (§8). Also a per-expense statutory setting
   (`tax_treatment`) for turnover/VAT.
3. A link from a legacy sale to a consulting invoice and a table for the
   recorded resolution of each possible duplicate (§11).
4. Possibly an index on `invoice_payments.transaction_id` for the
   over-allocation check.

Each is additive (new table or nullable column); together they are a
"major schema change" under AGENTS.md and need approval.

**Accounting policy:**

1. The accounting recognition rate: always the commercial rate, or allow a
   separately confirmed `accounting` snapshot (§5).
2. Withholding on a foreign-currency invoice: credit at the statutory rate
   with the difference to realised FX (§6.5), or at the carrying rate.
3. Which events produce realised FX for reimbursements on behalf of the
   client (§8).
4. Whether a client credit may ever be released to income, and on what
   evidence (§6.7).
5. The three extra fixed accounts: Payments to match, Client credit,
   Recoverable from clients (§4).
6. Statement classification of Realised FX (other income/expense or
   finance items).
7. Default statutory treatment of recoveries ("included, verify").

## 14. Owner approvals (2026-12-14, review at f92c20a)

**Schema approved (additive, v80+):** client credits and unapplied
receipts; reimbursement basis, transaction link and statutory treatment;
legacy invoice linkage and duplicate-resolution records; transaction
allocation indexes; and an explicit, immutable link from the invoice to
its accounting-rate snapshot (`invoices.accounting_fx_snapshot_id`).

**Policies:**

1. Separately confirmed accounting recognition rates are allowed,
   defaulting to the consultant-approved commercial rate where the
   applicable accounting policy allows (§5).
2. Withholding tax credits are valued at the documented, legally
   recoverable amount; differences are reconciled against the
   receivable's carrying value; statutory requirements are verified
   independently (§6.5).
3. Reimbursement FX differences are recognised only where a genuine
   foreign-currency settlement difference exists; a reimbursement markup
   is never classified as FX (§8: a markup on an on-behalf cost is a
   recovery difference shown to the person, not FX).
4. Client credits remain liabilities; no automatic release to income; an
   exceptional release needs documented justification and explicit
   approval (§6.7).
5. Payments to match, Client credit and Recoverable from clients are
   approved fixed accounts (§4).
6. Realised FX gains and losses are classified separately from
   professional revenue and operating expenses (§4).
7. Statutory reimbursement treatment defaults to "included, verify";
   unverified tax calculations are never presented as authoritative (§8).

**Corrections made in this revision:** statutory rates no longer value
anything in the Books (§5, §6.5); the exchange bridge legs and their
per-currency and functional reconciliation are explicit (§6.3); unverified
client-reported payments are kept apart from confirmed receipts awaiting a
match and post nothing (§7.1); every completed settlement leaves the bridge
and Payments to match at zero (§6.3, §7.1, tests 9, 9a); the accounting-rate
snapshot has an explicit immutable link (§5, test 9c).

**Still open:** where an unverified client report is stored (a dated note
on the invoice is proposed; no new table).
