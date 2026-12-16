# 10 · Spending priority classification

Personal-kind spaces only (brief §9.2).

## 1. Values

`basic` (Basic needs), `secondary` (Secondary needs), `luxury` (Luxuries),
unset = **Unclassified**. No default for any category: the user decides.
An optional "Suggest from my categories" offers a starting map
(Food › Groceries → Basic, Personal and lifestyle › Entertainment → Luxury)
that the user confirms row by row; nothing is applied silently.

## 2. What is classified

The **spending amount** of an entry as `spendingOf` defines it
(`lib/src/domain/ledger/ledger_role.dart:242-247`): spending, the interest
part of a loan repayment, and refunds (negative). Fees (`feeOf`) are a
financial cost (11), not a priority bucket; they are reported as their own
line "Financial costs" inside the priority view so the view reconciles to
total expenditure (brief §13.1, 13.6). Split parts
(`transaction_parts`, `tables.dart:2046-2066`) are classified per part.

Total expenditure (Insights) = Σ spendingOf + Σ feeOf. The priority view
shows Basic + Secondary + Luxury + Unclassified + Financial costs = total.
See Challenge C-3.

## 3. Rule levels and precedence (deterministic)

Highest wins; ties impossible because each level has one row per target.

1. **Transaction part** override (split part)
2. **Transaction** override
3. **Payee** rule
4. **Subcategory** rule
5. **Category** rule
6. Unclassified

Why payee above category: a payee is more specific evidence of intent
("Netflix" is Luxury even though Subscriptions is Secondary). This mirrors
the existing category resolution, where the transaction override beats the
payee default (`tables.dart:504-506`, `category_corrections` comment
`tables.dart:999-1001`).

Conflict example: Category Food = Basic, subcategory Eating out = Luxury,
payee "Java House" = Secondary, transaction 12 Dec = none →
**Secondary** (payee). Override on the 12 Dec row = Basic → Basic.

## 4. Future vs history

- Setting a rule applies to **future** matching entries by default
  (`effectiveFrom = today`).
- "Also apply to past" opens a preview: count, amount, period, changes per
  bucket; confirm writes the rule with `effectiveFrom = null` (all time).
  Transaction overrides are never overwritten by a rule.
- Rules are evaluated at read time, not stamped on rows, so changing a rule
  never rewrites transactions. History is reproducible because the rule
  carries `effectiveFrom` and `updatedAt`.

## 5. Persistence (owner approval)

One table `spending_priorities` in the space DB (15 §2). No column on
`transactions` or `categories` — keeps priority out of the accounting
tables and avoids a second source of truth for category.

## 6. Out of scope

No ratios (50/30/20), no "too much luxury" messages, no default
classification of any category (brief §9, §14).
