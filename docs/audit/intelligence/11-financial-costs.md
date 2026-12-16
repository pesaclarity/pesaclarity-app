# 11 · Financial cost recognition

Financial costs are **components of existing expenditure**, never added to
it (brief §10.2). They are recognised from amounts the source states, never
from category names alone.

## 1. Sources today

| Source | Where the cost sits | Evidence |
|---|---|---|
| M-Pesa send / paybill / till / withdraw / airtime / M-Shwari | explicit "Transaction cost, Ksh…" → `feeMinor` on the same row | ujumbe `packs/mpesa/pack.yaml:34-114` (fee group); `features/sms/application/sms_ingestor.dart:65` |
| KCB | explicit fee in message → `feeMinor` | ujumbe `packs/kcb/pack.yaml` |
| Other banks (Equity, Co-op, I&M, SCB, Loop, Airtel, Etica) | no fee group; charges arrive as **separate** messages → `TransactionKind.charge` (role `fee`) or are missing | ujumbe `packs/*/pack.yaml`; `domain/ledger/ledger_role.dart:166-167` |
| Statements | charge lines folded into the first outgoing line's fee, so one cost is not stored twice | ujumbe `lib/src/statements/statement_reader.dart:435-445` |
| Fuliza | access fee on the draw row (`feeMinor`), daily charges and over-repayment derived from journal `fulizaCharges` | `domain/insights/leakage.dart:61-66, 108-114`; `domain/books/book_account.dart:114` |
| Loan interest | `interestPartMinor` when the person enters it; never parsed | `tables.dart:528-532`; `ledger_role.dart:254-261` |
| Exchange cost | `exchangeCostMinor` on cross-currency own transfers | `domain/ledger/ledger_entry.dart:170`; journal `exchangeCost` `book_account.dart:126` |
| Realised FX gain/loss (invoices) | separate journal accounts — **not** a cost | `book_account.dart:166-169` |
| Manual "Fees and charges" category | whole row amount | `domain/categories/default_categories.dart:114` |
| Excise duty | not parsed (M-Pesa folds it into "Transaction cost") | – |

Classification of brief §10.1 states: explicit (M-Pesa, KCB, Fuliza access
fee) · embedded (other banks' debits with charges inside amount: **not
recoverable**, not invented) · separate record (charge messages,
statements) · another component (repayment interest) · missing (Airtel,
most bank SMS).

## 2. Cost types and recognition rules

| Type | Recognised from | Not from |
|---|---|---|
| Transaction fees | `feeMinor` on non-Fuliza rows; `charge` rows outflow | category name |
| Account charges | `charge` rows whose counterparty/description matches the pack's charge rule; manual entries in Bank and wallet charges | name alone |
| Borrowing costs | `interestOf(entry)`; journal `fulizaCharges` | Loan repayment principal |
| Penalties | user tag on a transaction part ("Late fee") or a parser rule that states penalty; never inferred | heuristics |
| Currency costs | `exchangeCostMinor`; explicit commission lines | realised FX gain/loss |
| Investment costs | user-entered part on an investment row | – |

## 3. Double counting

- A cost is identified by `(source row id, component)` where component ∈
  {fee, interest, fuliza_charge, exchange_cost, whole_row, part:n}.
  Each component is counted once.
- A `charge` row that the statement reader already folded into another
  row's fee does not exist separately (§1).
- When both a fee on row A and a separate charge row B exist for the same
  receipt (`receiptNo`/`linkedReceiptNo`), B wins only if A's fee is 0;
  otherwise B is reported as a **possible duplicate charge** (potential
  leakage, 12) rather than silently dropped.
- Fuliza: when the journal is present, draw access fees come from the
  journal, not `feeMinor` (existing rule, `leakage.dart:61-66`).

## 4. Reporting (Insights › Financial costs)

Total = Σ components in period. Breakdown by type, by account
(`accountId` → provider), by month, recurring (same type + provider in ≥ 3
of last 4 months), borrowing costs, and avoidable (components with
confirmed or potential leakage, 12). Shown as "included in your
expenditure of KES …".

## 5. Persistence

No new table for recognition: it is a pure function over ledger entries
and the journal (`domain/insights/financial_costs.dart`, Phase 3). Only
user-entered penalty/investment parts need storage, and
`transaction_parts` already holds split parts (`tables.dart:2046-2066`);
proposed additive column `transaction_parts.cost_type` (nullable) —
**owner approval** (small additive).
