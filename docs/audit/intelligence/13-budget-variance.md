# 13 · Budget variance

Budget performance is independent of leakage (brief §12). Proofs: test
group `BUD` in
`test/domain/intelligence/accounting_invariants_characterisation_test.dart`.

## 1. Current model

| Aspect | Today | Source |
|---|---|---|
| Period | calendar month (`month` int) | `tables.dart:826-840` |
| Lines | recurring bills (with parts) + one-off items + carried arrears | `domain/plan/month_plan.dart:56-104` |
| Category budgets | lines carry `categoryId`; actuals per top-level category | `month_plan.dart:187-209`; `ledger_entry.dart:103-107` |
| Nested | subcategory money rolls into parent; lines on a subcategory roll up too | `domain/categories/subcategories.dart:1-4` |
| Actuals | `spendingOf` (refunds negative, interest part only) | `ledger_role.dart:242-247` |
| Utilisation | `used * 100 ~/ planned`, 100 when planned ≤ 0 | `domain/budget/budget_alerts.dart:46-47` |
| Over | `actual > planned`; unplanned spending always over | `month_plan.dart:200-204` |
| Revisions | amount edited in place; no history | `data/repositories/plan_repository.dart:272-290` |
| History | `budget_snapshots` frozen at month end (planned, actual per category) | `tables.dart:842-856`, `plan_repository.dart:145-180` |
| Carryover | arrears of unpaid lines carried as `carriedArrears` items | `enums.dart:123`, `plan_repository.dart:167-176` |
| Multi-currency | entries filtered to base currency in Plan | `domain/plan/plan_inputs.dart` |
| Archived categories | not possible (no archive) | 05 |

Example from brief §12.1 holds today [BUD-1]: planned 10,000, actual
14,000 → 140 %, over 4,000. Exactly on budget is not over [BUD-2].

## 2. Specification

For category c and month m:

- `planned(c,m)` = Σ plan lines in c and its subcategories, using the
  **revision effective** for m (§3).
- `actual(c,m)` = Σ spendingOf for entries in c ∪ children, Nairobi date in
  m (existing). Fees are not in category actuals (they are financial
  costs); unchanged from today.
- `remaining = planned − actual`; `overspend = max(0, actual − planned)`.
- `utilisation = actual / planned` in basis points when planned > 0;
  **undefined** ("No budget") when planned = 0. Today it shows 100 %
  [BUD-3] — defect B-3, fix in Phase 3.
- Unbudgeted spending = Σ actual for categories with planned = 0; shown as
  its own row, never leakage (brief §12.2).
- Overspend counts from the first shilling above plan (brief §12.1).

## 3. Revisions (owner approval)

Need: editing a line mid-month overwrites the original plan, so "planned
vs revised vs actual" cannot be shown and a past variance can be erased
before the month freezes (brief §12.3).

Proposal (minimal): additive table `budget_revisions(item_id, month,
previous_minor, amount_minor, revised_at, reason?)`, append-only, written
when a line's amount changes. `original = first previous_minor or current
if none`. Snapshots keep `plannedMinor` = revised; add nullable
`original_planned_minor` to `budget_snapshots`. Only needed if the owner
wants original-vs-revised in Insights; otherwise snapshots already freeze
history at month end and no schema change is needed. **Decision D-7.**

## 4. Parent and child

A plan line belongs to exactly one category. A parent budget covers parent
+ children's actuals; a child line's amount is part of the parent's
planned total (rolled up, as today). Rule: when both parent and child have
lines, parent planned = parent lines + child lines; child variance shown
inside the parent drill-down. No amount appears in two totals.

## 5. Budget × leakage × priority

- Overspend and leakage are separate columns; never summed.
- Cross views (brief §13.5) are intersections over the same entries, so
  their sums are bounded by actual spending.
- R8 (12 §4) may raise *potential* leakage on overspend only if the user
  flagged the category, capped at the overspend.

## 6. Refunds, splits, currencies

Refunds reduce actual in the month of the refund (today's behaviour; a
cross-month refund lowers the later month). Split parts count in their own
categories. Non-base currency spending is excluded from Plan today;
Insights shows it per currency. Unchanged.
