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
| begging | Family and giving › Handouts | rename + subcategory; leakage rule removed (12) | ✓ |
| fees_charges | Bank and wallet charges (system) | rename, protected | ✓ |
| loan_repayment, fuliza_repayment, loan_received, loan_interest, money_lent, savings, tax, own_transfer, interest | system | protected, unchanged | ✓ |
| user-made (key null) | unchanged | never moved | ✓ |

## Mechanics (owner approval required)

1. Restructure = set `parentId` and, where the person agrees, rename. No
   row is deleted, so `transactions.category_override_id`,
   `payees.default_category_id`, `budget_items.category_id`,
   `bill_parts.category_id`, `transaction_parts.category_id`,
   `category_corrections`, `budget_snapshots` stay valid.
2. Making a category a subcategory changes **rollups**: its money now adds
   into the parent in Plan and Insights. Budgets on the child stay; the
   preview lists any parent budget that would now include child money
   (double-plan risk, 13 §3).
3. **Blocker today**: `canHoldSubcategories` refuses a parent that is a
   subcategory and `create` refuses moving a category with subcategories or
   budgets (`data/repositories/categories_repository.dart:20-23`). A
   "move under" operation with budget handling is needed (Phase 2).
4. Merge (friends_social → Entertainment) repoints every reference in one
   transaction and records a `category_merges` row for undo, modelled on
   `payee_merges` / `client_merges` (`tables.dart:182-224, 2178-2205`).
   **New table, owner approval.**
5. `budget_snapshots` are frozen and keyed by category id; merged ids keep
   history readable by resolving the merge record. Snapshots are never
   rewritten.
6. Categoriser: label→category map follows the ids, so suggestions land in
   the new locations.

Preview shows, per change: category, from → to, transactions affected,
budgets affected, this-month totals before/after (must be equal at the
top-level sum).
