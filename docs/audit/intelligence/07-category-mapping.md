# 07 · Old-to-new category mapping

Applies **only** to new spaces and to existing users who opt in through a
preview (brief §6.3). Existing users keep every category, id and key by
default. Mapping is by **key**, never by name, so renamed categories map
correctly and user-made (null key) categories are never touched.

| Old key (name) | New Personal location | Action on opt-in | Ids kept |
|---|---|---|---|
| salary | Salary | keep | ✓ |
| business_income | Business and side income | rename only if name unchanged | ✓ |
| money_received | Gifts and support | becomes subcategory "From people" | ✓ (parentId set) |
| support_received | Gifts and support › Family support | subcategory | ✓ |
| gifts_received | Gifts and support › Gifts | subcategory | ✓ |
| allowance_bursary | Other income › Allowance and bursary | subcategory | ✓ |
| groceries | Food › Groceries | subcategory | ✓ |
| eating_out | Food › Eating out | subcategory | ✓ |
| snacks | Food › Snacks | subcategory | ✓ |
| transport | Transport | keep (parent) | ✓ |
| fuel | Transport › Fuel | subcategory | ✓ |
| airtime_data | Phone and internet | keep (parent) | ✓ |
| rent | Housing › Rent | subcategory | ✓ |
| utilities | Housing › Electricity (split optional) | subcategory; split into Electricity/Water is user-driven, never automatic | ✓ |
| school_fees | Education › School fees | subcategory (Plan group reads key, unaffected) | ✓ |
| health | Health | keep (parent) | ✓ |
| family_support | Family and giving › Family support | subcategory | ✓ |
| friends_social | Personal and lifestyle › Entertainment | merge **only if user confirms** | merged id redirected |
| lifestyle | Personal and lifestyle | keep (parent) | ✓ |
| betting | Personal and lifestyle › Betting | subcategory | ✓ |
| shopping | Personal and lifestyle › Clothing | subcategory | ✓ |
| giving | Family and giving › Church and giving | subcategory | ✓ |
| begging | Begging (own category, unchanged) | keep; stays leakage (owner, 2026-12-16; 12 §9) | ✓ |
| fees_charges | Bank and wallet charges (system) | rename, protected | ✓ |
| loan_repayment, fuliza_repayment, loan_received, loan_interest, money_lent, savings, tax, own_transfer, interest | system | protected, unchanged | ✓ |
| user-made (key null) | unchanged | never moved | ✓ |

## Mechanics (approved 2026-12-16)

1. Restructure = set `parentId` and, where the person agrees, rename. No
   row is deleted, so `transactions.category_override_id`,
   `payees.default_category_id`, `budget_items.category_id`,
   `bill_parts.category_id`, `transaction_parts.category_id`,
   `category_corrections`, `budget_snapshots` stay valid.
2. Making a category a subcategory changes **rollups**: its money now adds
   into the parent in Plan and Insights. Budgets on the child stay; the
   preview lists any parent budget that would now include child money
   (double-plan risk, 13 §3).
3. The restructure sets `parent_id` directly: a category that has
   subcategories of its own, or whose type differs from the parent's, is
   left where it is (one level only). Budgets on a moved category stay on
   it; the preview flags a parent that has its own budget.
4. Merge (friends_social → Entertainment) repoints every reference in one
   transaction and records a `category_merges` row for undo (SC-5,
   `CategoryControlsRepository.merge`), including `category_corrections`
   so the person's per-payee choices follow.
5. `budget_snapshots` are frozen and keyed by category id; merged ids keep
   history readable by resolving the merge record. Snapshots are never
   rewritten.
6. Categoriser: label→category map follows the ids, so suggestions land in
   the new locations.

Preview shows, per change: category, from → to, transactions affected,
budgets affected, this-month totals before/after (must be equal at the
top-level sum).

## As implemented (2026-12-16)

`planRestructure` (`domain/categories/category_templates.dart`) builds the
changes by key; `CategoryTemplateRepository` (`data/repositories/`) gives
the preview (transactions and budgets per change, parent-budget flag) and
applies it in one transaction. Settings › Categories shows "New category
structure" while a Personal-style space is not on version 2; the preview
lists Added, Renamed and Moved under a parent, with the Friends and social
merge as an optional switch (off). A seeded category is renamed only while
it still has its seeded name; user-made and archived categories are never
touched; nothing is deleted; running it twice changes nothing more; the
month's total is the same before and after (`test/data/category_template_test.dart`).

