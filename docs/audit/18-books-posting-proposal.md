# 18 — Proposal: consulting invoices in the Books (review item 10)

Status: **proposal, awaiting owner approval. Nothing here is built.**
Branch `feat/financial-and-consulting-rehabilitation`. Synthetic figures
only.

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

## 2. Proposal

Post each consulting invoice **once**, from the canonical rows, as a new
journal source, and make the cash transaction clear the receivable
instead of earning revenue.

### 2.1 New journal sources (read-time, like `creditSale`; nothing stored)

| Event (date) | Debit | Credit | Currency |
|---|---|---|---|
| Issue (issued on) | Owed to you | Professional fees (income) and Reimbursements recovered (not income: a recovery account) | invoice currency |
| Withholding recorded (its date) | Tax (WHT credit) | Owed to you | invoice currency |
| Bank charge recorded (its date) | Fees (expense) | Owed to you | invoice currency |
| Write-off (its date) | Bad debt (expense) | Owed to you | invoice currency |
| Reversal of any of these (reversal date) | the opposite lines | | invoice currency |
| Cash allocation linked to a transaction | — (see 2.2) | | |

Every entry is built by `invoicePostings` (already balanced and dated)
and mapped to `BookAccount`s. Reimbursement recoveries need one new fixed
account (`reimbursementsRecovered`) so they are never income (doc 16 §8).

### 2.2 The cash side: one posting, never two

A payment allocation may name the bank/M-Pesa `transactionId` it came
from. For such a transaction the Books replace its income credit with a
credit to **Owed to you** for the allocated amount (the same rule the
journal already applies to the "customer payments" category). Anything
received beyond the allocation stays income (an overpayment is a separate
credit, doc 16 §9). An allocation with no transaction posts nothing on
the cash side: the receivable stays until the money is matched.

### 2.3 Currencies

The Books balance per currency. A EUR invoice paid in KES therefore
needs an exchange step, as `JournalSource.exchange` already does for own
transfers across currencies:

- EUR side: Dr Money in transit (EUR) / Cr Owed to you (EUR) for the
  applied amount;
- KES side: Dr bank (from the transaction) / Cr Money in transit (KES) for
  the amount received;
- realised FX (the receipt at the settlement rate against the invoice's
  commercial rate, `realisedFx`) posts in the reference currency to FX
  gain / FX loss (new fixed accounts).

### 2.4 No legacy duplication

An invoice on the consulting path (`invoices.request_id` set) is never also
a legacy credit sale. The posting skips any `creditSale` whose sale payment
points at a consulting invoice, and a one-off check lists any old invoice
that has both, for the person to resolve (never auto-merged).

## 3. Tests that would prove it

- October fixture: issue → Owed to you EUR 1,569.39, Professional fees
  EUR 1,320.00, Reimbursements recovered EUR 249.39; part payment and the
  rest with WHT EUR 66.00 → Owed to you 0, Tax EUR 66.00; income counted
  once whether the bank transaction is categorised as income or as a
  customer payment.
- KES receipt for a EUR invoice → both currency sides balance; realised FX
  equals `realisedFx`.
- Write-off and its reversal; payment reversal; all as at their dates.
- An invoice present on both paths posts once; journal balanced
  (`Books.unbalanced` empty) throughout.

## 4. Decisions needed from the owner

1. Recognise consulting revenue on issue (accrual), as above, rather than on
   cash. (Recommended; matches doc 16 §9 and the business books.)
2. Add fixed accounts: Reimbursements recovered, FX gain, FX loss.
3. Use Money in transit for cross-currency settlement (as own transfers do).
4. Whether a personal space with consulting income gets these postings too,
   or only business spaces (the withheld-tax rule today is business only).

No schema change is proposed: everything is derived at read time from rows
that exist (schema 71–79) and the transactions they link to.
