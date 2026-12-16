# 18 · Acceptance criteria and regression test plan

Already in place (this package):
`test/domain/intelligence/accounting_invariants_characterisation_test.dart`
— 19 tests, all passing: INV-1..4 (treatment), G-LK-1..2 (current leakage
conflicts), BUD-1..4 (budget variance). They are characterisation tests:
when Phase I-6/I-9 deliberately change G-LK and BUD-3, those expectations
change **with owner approval**, recorded in
`docs/audit/13-test-execution-results.md`.

Existing suites to keep green: `test/money_audit/`, `test/data/`
(migrations, `upgrade_every_version_test.dart`), `test/domain/ledger/`,
`test/domain/insights/`, `test/domain/plan/`.

## S · Settings

| ID | Given / when | Then |
|---|---|---|
| S1 | two Personal spaces, switch in Settings | Space settings show the selected space's values; App settings unchanged |
| S2 | Personal → Consulting → Retail | rows match 02 §3 |
| S3 | upgrade | every key in 03 reads the same value |
| S4 | set Currency in space A | space B unchanged (no cross-space leak) |
| S5 | open `/home/profile/categories`, `/ask/settings`, `/home/profile/backup` | resolve |
| S6 | edit Receipts name, tap switcher | blocked until saved/discarded |

## T · Tax

T1 new Consulting space → off. T2 existing business space → on after
upgrade. T3 disable with 2 open obligations → both visible, unchanged. T4
KRA payments kept and allocatable when off. T5 re-enable → no duplicate
(kind, period). T6 re-enable never computes earlier months without preview
and confirm.

## C · Categories

C1 Default template creates 06 set + system. C2 Custom creates system only;
Activity can record and file Uncategorised. C3 record transaction with no
user categories → role correct (own transfer, Fuliza, fee). C4 create, move
under parent, reorder. C5 rename/merge/archive keep transaction, payee,
budget, split, correction references; archived totals still in history.
C6 import defaults adds only missing by key; user names untouched. C7
existing ids and budgets preserved after upgrade. C8 circular/2-level
parent refused. C9 seeding guard: Custom space after a re-seed step has no
defaults.

## A · Accounting (extend INV tests)

Internal transfer, savings in/out, investment buy (savings type), loan
disbursement, principal, interest, fees, Fuliza draw/repay/charges,
refund, reversal, split with three categories, **custom category named
"Salary" with expense type counts as spending, "Loan" with expense type
counts as spending** (name never wins).

## P · Spending priorities

P1 basic/secondary/luxury per category. P2 unclassified shown and included
in 100 %. P3 category Basic + subcategory Luxury + payee Secondary →
Secondary. P4 transaction override wins. P5 future-only rule leaves past
untouched. P6 history apply with preview counts. P7 space isolation.

## L · Leakage

L1 ordinary fee not leakage. L2 confirmed avoidable penalty (KES 200 of
3,200). L3 potential subscription never auto-confirmed. L4 user-confirmed
unwanted. L5 dismissed not re-raised; re-raised on new evidence hash. L6
two rules on one component count once. L7 partial ≤ component. L8 refund
lowers recognised leakage. L9 confirmed leakage within budget. L10 medical
overspend without leakage. L11 luxury without leakage. L12 multi-currency
totals per currency.

## B · Budgets

Below, equal, above, zero budget (undefined utilisation), unbudgeted,
nested parent/child no double count, revision (D-7), refund, historical
snapshot unchanged, overspend + leakage never summed.

## R · Reconciliation (property tests)

For random synthetic months (seeded generator, 200 cases):

1. Σ priority buckets + financial costs = Σ spendingOf + Σ feeOf.
2. Σ cost types = total financial costs ≤ total expenditure.
3. confirmed + potential ≤ total expenditure; disjoint per component.
4. Changing any priority or leakage state leaves `incomeOf`, `spendingOf`,
   `feeOf`, account balances, journal balances and net worth identical.
5. Brief §13.6: 80,000 total with 1,850 confirmed and 2,400 potential
   still totals 80,000.

## Evidence

Each phase records `flutter analyze`, `flutter test`, `tool/check --fast`,
`tool/accessibility.sh` in `docs/audit/13-test-execution-results.md`.
