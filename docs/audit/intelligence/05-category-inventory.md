# 05 · Existing category taxonomy inventory

## 1. Model

`Categories` (`lib/src/data/database/tables.dart:112-142`): `id`, `key`
(stable seed key, null for user-made), `name` (1–60, **unique per space
DB**), `type` (`CategoryType`: income, expense, debt, savings, tax,
transfer — `domain/enums.dart:100`), `isDailySpending`, `shareUid`,
`parentId` (one level, `:122`), `incomeClass` (v81, `:128`).

- No archived flag, no sort order, no "system" flag.
- Hierarchy: one level only (`domain/categories/subcategories.dart:1-35`);
  a subcategory inherits type and day-to-day flag; totals roll up to the
  parent (`LedgerEntry.categoryId` is always top-level,
  `domain/ledger/ledger_entry.dart:103-107`).
- Operations supported (`data/repositories/categories_repository.dart:24-60`):
  create (top or sub), rename, delete **subcategory only** (moves its
  transactions, payees and budgets to the parent), create-for-transaction,
  set override. Not supported: archive, merge, move between parents,
  change type, delete top-level, search, import defaults later.

Seeding: `seedDefaultCategories` on create and on several historic
migration steps (`data/database/app_database.dart:171, 221, 303, 1459, 1512,
1550-1568`) adds seeds missing **by key or by name** (`missingSeeds`,
`domain/categories/default_categories.dart:203-220`).

## 2. Personal default set (28 + lazy seeds)

Source `domain/categories/default_categories.dart:32-124`. Keys mirror the
categoriser labels v3 in pesaclarity-ml (`:28-31`).

| Key | Name | Type | Daily | Line |
|---|---|---|---|---|
| salary | Salary | income | | 33 |
| business_income | Business and freelance income | income | | 34 |
| money_received | Money received from people | income | | 39 |
| support_received | Support from family | income | | 44 |
| allowance_bursary | Allowance and bursary | income | | 45 |
| gifts_received | Gifts received | income | | 50 |
| groceries | Groceries and household | expense | ✓ | 51 |
| eating_out | Eating out | expense | ✓ | 57 |
| snacks | Snacks | expense | ✓ | 63 |
| transport | Transport | expense | ✓ | 64 |
| fuel | Fuel | expense | | 70 |
| airtime_data | Airtime and data | expense | ✓ | 71 |
| rent | Rent and housing | expense | | 77 |
| utilities | Electricity, water and internet | expense | | 78 |
| school_fees | School fees and education | expense | | 83 |
| health | Health and insurance | expense | | 88 |
| family_support | Family support | expense | | 89 |
| friends_social | Friends and social | expense | ✓ | 90 |
| lifestyle | Lifestyle and entertainment | expense | ✓ | 96 |
| betting | Betting and gaming | expense | ✓ | 102 |
| shopping | Shopping and clothing | expense | | 108 |
| giving | Church, giving and fundraisers | expense | | 109 |
| fees_charges | Fees and charges | expense | | 114 |
| loan_repayment | Loan repayment | debt | | 115 |
| fuliza_repayment | Fuliza repayment | debt | | 116 |
| savings | Savings, SACCO and money market | savings | | 117 |
| tax | Tax | tax | | 122 |
| own_transfer | Own transfer | transfer | | 123 |
| begging (Personal only) | Begging | expense | | 131 |
| interest (lazy) | Interest / Interest earned | income | | 141-149 |
| money_lent (lazy) | Money lent | debt | | 156-160 |
| loan_received (every space) | Loan received | debt | | 166-170 |
| loan_interest (every space) | Loan interest | expense | | 175-179 |

## 3. Other kinds

`domain/spaces/space_categories.dart`: business, household, savings group,
rental, farm keep a common subset (`_common`, `:7-15`: fees_charges,
fuliza_repayment, loan_repayment, tax, own_transfer, airtime_data,
transport) plus kind-specific keys (`_kept`, `:18-34`) and additions
(`_added`, `:127-182`). Business adds sales, other_business_income, stock,
customer_payments, supplier_payments, wages, premises, equipment, owner_pay.
Consulting and Retail share the **business** set — consulting gets Stock
and Payments to suppliers it rarely needs, and no Professional fees,
Subcontractors or Software.

## 4. Dependencies on categories

| Dependent | Reads | Source |
|---|---|---|
| Accounting role | `CategoryType` only, never name | `domain/ledger/ledger_role.dart:142-232`; proved `test/domain/intelligence/accounting_invariants_characterisation_test.dart` INV-1 |
| Journal (books) | `roleOf` | `domain/books/books.dart:476` |
| Payday | key `salary` | `domain/plan/payday.dart:13,96` |
| Plan groups | key `school_fees` | `domain/plan/plan_groups.dart:5,50` |
| Fuliza tracking | key `fuliza_repayment` | `data/repositories/fuliza_tracking.dart:17` |
| Missing-entry sheet | keys `fuliza_repayment`, `fees_charges` | `features/balances/presentation/add_missing_sheet.dart:26,29` |
| Savings, own transfer, loans | keys `savings`, `own_transfer`, `loan_repayment`, `loan_interest` | `default_categories.dart:185-197` |
| Business flows | keys `sales`, `owner_pay`, `owner_capital`, `put_into_business`, `customer_payments`, `supplier_payments` | `space_categories.dart:37-120` |
| Leakage | key `begging` | `default_categories.dart:135` |
| Safe to spend | `isDailySpending` | `domain/budget/safe_to_spend.dart` |
| Budgets / Plan | `categoryId` on `budget_items`, `bill_parts`, `recurring` | `tables.dart:826-840, 2085-2105` |
| Snapshots | `categoryId` on `budget_snapshots` | `tables.dart:842-856` |
| Categoriser | label = key | `features/categoriser/application/auto_categoriser.dart` |
| Payee rules | `payees.default_category_id`, `category_corrections` | `tables.dart:151-153, 1002-1013` |
| Splits | `transaction_parts.category_id` | `tables.dart:2046-2066` |
| Tax (TOT eligibility) | `incomeClass` | `tables.dart:128` |

Rename is safe (keys stay). Deleting or retyping a **keyed** category
breaks the feature that reads the key; these are de facto *system*
categories.

## 5. Findings

| ID | Finding |
|---|---|
| CT-1 | **Overlap**: money_received / support_received / gifts_received; family_support (out) vs giving; friends_social vs lifestyle vs eating_out; snacks vs eating_out vs groceries. |
| CT-2 | **Ambiguous**: "Health and insurance" mixes care with insurance premiums; "Electricity, water and internet" bundles three bills that budget separately; "Rent and housing". |
| CT-3 | **Accounting substitutes**: fees_charges (expense) stands in for the fee component that `feeMinor` already records — a fee filed here *and* present as `feeMinor` on another row would count twice only if both exist; loan_repayment / fuliza_repayment / savings / own_transfer / tax / loan_received / money_lent are accounting treatments wearing category clothes. |
| CT-4 | **Moralised**: Begging always leakage (`:135`); Betting daily-spending. |
| CT-5 | **Missing (Kenya)**: Chama contributions (savings, not expense), Insurance (separate), Personal care, Children, Domestic help, Subscriptions, Investments (MMF/T-bills/shares, distinct from savings), Mobile loans. |
| CT-6 | **Names unique per space**, so a user cannot have "Fuel" under two parents. |
| CT-7 | **Re-seeding on migration** re-adds deleted-by-name seeds for old upgrade paths (`app_database.dart:303,1459`); harmless today because top-level delete is not offered, but blocks "Custom categories" once delete/archive exists. |
| CT-8 | No investment treatment: purchases are filed as savings (asset movement, OK), disposals have no gain/loss recognition (brief §7 row 5). |
