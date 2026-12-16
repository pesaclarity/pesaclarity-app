# 06 · Proposed default category templates

**Proposal only. Not approved; not implemented** (brief §6.4, §17).

## 1. Principle: two layers

1. **System categories** (accounting): carry a `CategoryType` other than
   income/expense, or a key code depends on. Always present, protected from
   delete and retype, renamable, hidden from the picker unless relevant
   (they are chosen through flows such as Move, Save, Loan, Pay tax).
2. **User categories**: income or expense only. The template is a starting
   point; "Custom categories" starts with none of these.

This satisfies brief §6.1 ("clean structure must not prevent recording
transactions or recognising their correct accounting treatment") because
treatment never depends on a user category.

System set (every space): Own transfer, Savings, Investments (new),
Loan received, Loan repayment, Loan interest, Fuliza repayment, Money lent,
Tax, Interest earned, Fees and charges → renamed **Bank and wallet charges**.
Business adds: Owner pay, Owner capital, Payments from customers,
Payments to suppliers, Cash difference.

## 2. Personal template (12 top-level, ≤ 2 levels)

| Category | Subcategories | Type |
|---|---|---|
| Income: Salary | – | income |
| Income: Business and side income | – | income |
| Income: Gifts and support | Family support, Gifts | income |
| Income: Other income | Allowance and bursary | income |
| Food | Groceries, Eating out, Snacks | expense |
| Housing | Rent, Electricity, Water, Gas | expense |
| Transport | Matatu and boda, Ride hailing, Fuel, Parking | expense |
| Phone and internet | Airtime, Data and Wi-Fi | expense |
| Education | School fees, Books and uniform | expense |
| Health | Medical, Insurance | expense |
| Family and giving | Family support, Church and giving, Fundraisers, Handouts | expense |
| Personal and lifestyle | Clothing, Personal care, Entertainment, Subscriptions, Betting | expense |
| Household | Domestic help, Household items | expense |

Chama contributions are **Savings** (system) with a subcategory "Chama",
not an expense (CT-5).

## 3. Consulting template

| Category | Subcategories | Type |
|---|---|---|
| Professional fees | – | income (BookAccount.professionalFees exists, `domain/books/book_account.dart:148`) |
| Reimbursements | – | income |
| Other income | – | income |
| Subcontractors | – | expense (direct cost) |
| Software and tools | Subscriptions, Hardware | expense |
| Travel | Local transport, Flights, Accommodation | expense |
| Communication | Airtime, Data and Wi-Fi | expense |
| Office | Rent and co-working, Utilities | expense |
| Professional costs | Memberships, Training, Insurance | expense |
| Marketing | – | expense |

## 4. Retail template

| Category | Subcategories | Type |
|---|---|---|
| Sales | – | income |
| Other income | – | income |
| Stock and supplies | – | expense (cost of sales via stock moves) |
| Wages | Casual labour | expense |
| Premises | Rent, Electricity, Water, Licences and permits | expense |
| Transport and delivery | – | expense |
| Equipment | – | expense |
| Packaging | – | expense |
| Communication | Airtime, Data | expense |

Household, Savings group, Rental, Farm keep their current sets
(`domain/spaces/space_categories.dart:127-182`); not in scope.

## 5. Design checks

| Requirement | How |
|---|---|
| Concise | 12 / 10 / 9 top-level vs 28 today |
| Differentiated | each overlap in CT-1 collapsed into one parent with subcategories |
| Kenyan behaviour | Matatu and boda, Chama, Fuliza, M-Shwari/Ziidi as Savings system, Handouts |
| Not country-specific architecture | Kenyan terms are subcategory names only; keys are neutral |
| Extensible | subcategories; import defaults later |
| Not deep | two levels, matches existing one-level `parentId` |

## 6. Categoriser impact (blocking)

Keys are the on-device model's labels (`default_categories.dart:28-31`).
New subcategories need either (a) a mapping from model labels to new
categories (no retrain: label `eating_out` → Food › Eating out), or (b) a
model v4. Recommendation (a): the model keeps predicting v3 labels; a
label→category map in each space resolves them. That map is the old-to-new
mapping in 07 and keeps keys stable.
