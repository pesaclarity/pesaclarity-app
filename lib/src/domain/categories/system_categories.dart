import '../enums.dart';

/// Keys of categories the app's accounting or features read
/// (05-category-inventory.md §4, SC-3): they cannot be deleted, merged away
/// or retyped. Renaming stays allowed; the key is what is read.
const systemCategoryKeys = {
  'fees_charges',
  'loan_repayment',
  'fuliza_repayment',
  'loan_interest',
  'loan_received',
  'money_lent',
  'savings',
  'tax',
  'own_transfer',
  'interest',
  'sales',
  'owner_pay',
  'owner_capital',
  'put_into_business',
  'customer_payments',
  'supplier_payments',
};

/// Types only system categories hold: new user categories are income or
/// expense (08 A-1).
const systemCategoryTypes = {
  CategoryType.debt,
  CategoryType.savings,
  CategoryType.tax,
  CategoryType.transfer,
};

/// Whether a seeded category with [key] and [type] is a system one.
bool isSystemCategory(String? key, CategoryType type) =>
    key != null &&
    (systemCategoryKeys.contains(key) || systemCategoryTypes.contains(type));

/// The `app_settings` key recording how a space's categories started:
/// `default` or `custom` (16 §2). With `custom`, seeding adds system
/// categories only, so no upgrade re-seeds defaults over a custom start.
const categoriesTemplateKey = 'categories.template';
