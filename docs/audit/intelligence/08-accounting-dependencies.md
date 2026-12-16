# 08 · Accounting dependency analysis

Brief §7. Every "today" claim below is either proved by
`test/domain/intelligence/accounting_invariants_characterisation_test.dart`
(id in brackets) or cited.

## 1. How treatment is decided today

`roleOf` (`lib/src/domain/ledger/ledger_role.dart:142-232`) decides each
entry's role in this order: balance record / away part → between spaces;
correction; reversed pair; lent loan; own transfer (pair, transfer account
or `CategoryType.transfer`); hidden from totals; then the **message kind**
(`TransactionKind`: Fuliza draw, repayments, charge, reversal, withdrawal,
deposit); then for inflows unfiled Personal money waits; finally the
**category type**.

`LedgerEntry` holds `categoryType` but **no category name**
(`domain/ledger/ledger_entry.dart:15-69`). A custom name cannot change
treatment [INV-1]. The *type* the person picks can: an "expense" called
"Savings" counts as spending; a "savings" called anything does not.

The journal posts from `roleOf` (`domain/books/books.dart:476`) to
`BookAccount`s with asset/liability/equity/income/expense classes
(`domain/books/book_account.dart:7-183`).

## 2. Brief §7 table vs code

| Transaction | Required | Today | Evidence | Status |
|---|---|---|---|---|
| Internal transfer | asset ↔ asset | `ownTransfer`, 0 spending, 0 ledger out | [INV-2a] | ✓ |
| Agent withdrawal | asset ↔ asset (cash) | uncategorised → `ownTransfer` | [INV-2b], `ledger_role.dart:176-180` | ✓ |
| Savings contribution | asset movement | `saving`, 0 spending | [INV-2c] | ✓ (but counted as "saved") |
| Savings withdrawal | asset movement | `ownTransfer`, 0 income | [INV-2d] | ✓ |
| Investment purchase | asset acquisition | only via savings type | `enums.dart:100` | ◐ no investment type |
| Investment disposal | disposal with gain/loss | no gain/loss for personal assets; only realised FX on invoices | `book_account.dart:166-169` | ✗ gap |
| Loan disbursement | asset + liability | `borrowing`, 0 income, 0 money in | [INV-3a] | ✓ |
| Fuliza draw | asset + liability | `borrowing` | [INV-3b] | ✓ |
| Loan principal repayment | liability reduction | `debtRepayment`, principal 0 spending | [INV-3c,d] | ✓ |
| Loan interest | financial expense | `interestPartMinor` → spending (Loan interest) | [INV-3c], `ledger_role.dart:254-261` | ✓ when entered; ✗ never parsed |
| Fuliza charges | financial expense | `fulizaCharges` expense from journal | `book_account.dart:114`, `insights/leakage.dart:108-114` | ✓ |
| Transaction fee | financial expense | `feeMinor` outside spending, inside ledger out | [INV-4a] | ✓ |
| Charge message | financial expense | `fee` role | [INV-4b] | ✓ |
| Refund | reversal of original | inflow under expense type → `reversal`, negative spending | [INV-4c] | ◐ not linked to the original row |
| Client advance | liability until earned | `clientCredit` liability, released to income | `book_account.dart:179-183` | ✓ consulting only |

## 3. Effects matrix (what each analytical change may touch)

| Changes | Balances | Income | Expenses | Cash flow | Assets | Liabilities | Net worth | Profit | Budgets | Tax | Statements |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Category rename | – | – | – | – | – | – | – | – | – | – | labels |
| Category re-parent | – | – | – | – | – | – | – | – | rollup | – | grouping |
| Category type change | – | ✓ | ✓ | – | ✓ | ✓ | – | ✓ | ✓ | ✓ | ✓ |
| Spending priority | – | – | – | – | – | – | – | – | – | – | – |
| Leakage assessment | – | – | – | – | – | – | – | – | – | – | – |
| Financial cost tag | – | – | – | – | – | – | – | – | – | – | – |

Only a type change moves money between roles; it must stay a deliberate,
previewed action (today it is not offered at all — CT model has no
retype). Priorities, leakage and cost tags are **read-only overlays**:
they read `spendingOf`, `feeOf` and `interestOf` and write nothing the
journal reads.

## 4. Gaps and risks

| ID | Gap | Proposal | Phase |
|---|---|---|---|
| A-1 | Category type is user-chosen at create time, so a user can make an "expense" savings category | Restrict new user categories to income/expense; system categories own other types (06 §1) | 2 |
| A-2 | Interest on loans never parsed; repayments read all-principal | Parser audit (11 §2); prompt "Part of this was interest?" exists via `interestPartMinor` | 3 |
| A-3 | Refund not linked to original | optional `refundOfId` (schema, owner approval) — only needed for leakage recovery netting (12 §6); otherwise netting by category is enough | 3, optional |
| A-4 | No investment disposal gain/loss | Out of scope; document as limitation. Brief row 5 cannot be met without a cost-basis model | later |
| A-5 | Every fee counted as leakage [G-LK-1]; payee leak type makes whole amounts leakage [G-LK-2] | 12 | 3 |
| A-6 | `fees_charges` category vs `feeMinor` both exist | Financial cost recognition reads both, de-duplicated by source (11 §3) | 3 |

## 5. Regression guard

Invariant for every analytical feature: for any period,
`Σ balances, incomeOf, spendingOf, feeOf, journal flows` are equal before
and after changing any priority or leakage assessment. Test plan in 18 §R.
