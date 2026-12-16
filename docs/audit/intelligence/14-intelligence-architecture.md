# 14 · Financial intelligence architecture

## 1. Five dimensions, five sources

| Dimension | Source of truth | Type | Writes |
|---|---|---|---|
| Category | `transactions.category_override_id` → payee default → auto (`tables.dart:504-506, 595-608`) | existing | user |
| Accounting treatment | `roleOf` over kind, pairs and **category type** (`domain/ledger/ledger_role.dart:142`) → journal | existing, derived | never by analytics |
| Spending priority | `spending_priorities` rules (new) evaluated at read | new, derived | user rules |
| Budget performance | plan lines vs `spendingOf` (`domain/plan/month_plan.dart`) | existing, derived | user plan |
| Leakage | `leakage_assessments` (new) per component | new, stored state | user + rules (potential only) |
| (Financial cost) | pure function over `feeMinor`, `interestOf`, journal Fuliza/exchange accounts | derived | none |

No single enum; no new column on `transactions` (brief §8). Category and
treatment stay where they are.

## 2. Layering

```
domain/intelligence/          pure Dart, no Flutter, no DB
  expenditure.dart            ExpenditureLine(entryId, component, amount, date,
                              currency, categoryId, subcategoryId, payeeId)
                              from LedgerEntry via spendingOf/feeOf/interestOf
  priority_rules.dart         resolve(line, rules) -> Priority? (10 §3)
  financial_costs.dart        costsOf(lines, journal) (11)
  leakage_rules.dart          detect(lines, history) -> [PotentialFinding] (12)
  budget_variance.dart        variance(plan, lines) (13)
  reconciliation.dart         asserts each view sums to Σ lines
data/repositories/
  spending_priorities_repository.dart
  leakage_assessments_repository.dart
features/insights/application/  providers composing the above per period
```

`ExpenditureLine` is the single join point: every analytical view is a
grouping of the same lines, so totals reconcile by construction (brief
§13.6). Example: 80,000 total = 44,000 basic + 20,000 secondary + 12,000
luxury + 4,000 unclassified; leakage 1,850 confirmed + 2,400 potential is
a *subset* flag on lines, not a fifth bucket.

## 3. Determinism and AI

All figures are integer minor units (`core/money/money.dart`), computed by
pure functions with the space time zone; no floats (the categoriser's
`autoCategoryConfidence` real column is not used for money). Ask may
explain a figure by calling the same providers; it never writes
priorities or assessments (brief §14).

## 4. Performance

Period-scoped: lines built only for the selected month(s) plus the
look-back the rules need (R4/R5: 4 months). Priority resolution is O(n)
with maps keyed by transaction, payee, category. Leakage detection runs
incrementally on new rows (after ingest) and stores only findings;
Insights reads stored assessments plus a cheap recompute for the visible
period. No full-history scan on open. Indexes in 15.

## 5. Reuse

`LeakageBreakdown` becomes `FinancialCostBreakdown` + `LeakageSummary`;
`CategoryBreakdown` (`domain/insights/category_breakdown.dart`) feeds the
priority drill-down; `MonthReview` feeds budget performance; existing
`SectionTitle`, `GroupedSection`, bar charts in
`features/insights/presentation/spending_charts*.dart` render the views.
