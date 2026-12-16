import '../enums.dart';

/// A category the app ships with.
class CategorySeed {
  const CategorySeed(
    this.key,
    this.name,
    this.type, {
    this.isDailySpending = false,
  });

  /// Stable id shared with the on-device categoriser's labels.
  final String key;
  final String name;
  final CategoryType type;
  final bool isDailySpending;
}

/// The categoriser's fallback label. It maps to no category: the app shows
/// such transactions as Uncategorised and still counts them in totals.
const uncategorisedKey = 'uncategorised';

/// Shown wherever a transaction has no category.
const uncategorisedName = 'Uncategorised';

/// The default Kenyan category set, seeded on first run.
///
/// Keys mirror `src/akili/resources/categories.yaml`
/// (version 3) in pesaclarity/pesaclarity-ml so the categoriser's outputs map
/// one to one.
/// Change both together.
const defaultCategories = <CategorySeed>[
  CategorySeed('salary', 'Salary', CategoryType.income),
  CategorySeed(
    'business_income',
    'Business and freelance income',
    CategoryType.income,
  ),
  CategorySeed(
    'money_received',
    'Money received from people',
    CategoryType.income,
  ),
  CategorySeed('support_received', 'Support from family', CategoryType.income),
  CategorySeed(
    'allowance_bursary',
    'Allowance and bursary',
    CategoryType.income,
  ),
  CategorySeed('gifts_received', 'Gifts received', CategoryType.income),
  CategorySeed(
    'groceries',
    'Groceries and household',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed(
    'eating_out',
    'Eating out',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed('snacks', 'Snacks', CategoryType.expense, isDailySpending: true),
  CategorySeed(
    'transport',
    'Transport',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed('fuel', 'Fuel', CategoryType.expense),
  CategorySeed(
    'airtime_data',
    'Airtime and data',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed('rent', 'Rent and housing', CategoryType.expense),
  CategorySeed(
    'utilities',
    'Electricity, water and internet',
    CategoryType.expense,
  ),
  CategorySeed(
    'school_fees',
    'School fees and education',
    CategoryType.expense,
  ),
  CategorySeed('health', 'Health and insurance', CategoryType.expense),
  CategorySeed('family_support', 'Family support', CategoryType.expense),
  CategorySeed(
    'friends_social',
    'Friends and social',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed(
    'lifestyle',
    'Lifestyle and entertainment',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed(
    'betting',
    'Betting and gaming',
    CategoryType.expense,
    isDailySpending: true,
  ),
  CategorySeed('shopping', 'Shopping and clothing', CategoryType.expense),
  CategorySeed(
    'giving',
    'Church, giving and fundraisers',
    CategoryType.expense,
  ),
  CategorySeed('fees_charges', 'Fees and charges', CategoryType.expense),
  CategorySeed('loan_repayment', 'Loan repayment', CategoryType.debt),
  CategorySeed('fuliza_repayment', 'Fuliza repayment', CategoryType.debt),
  CategorySeed(
    'savings',
    'Savings, SACCO and money market',
    CategoryType.savings,
  ),
  CategorySeed('tax', 'Tax', CategoryType.tax),
  CategorySeed('own_transfer', 'Own transfer', CategoryType.transfer),
];

/// Model labels whose category the default template (06) folds into
/// another, so a suggestion still lands (06 §6): Friends and social joins
/// Entertainment.
const categoryLabelAliases = {'friends_social': 'entertainment'};

/// Money given to someone who asked for it: begging, handouts and "can you
/// send me something" requests. A spending category that always counts as
/// a leakage ([leakageCategoryKeys]) and is never a plan item on its own.
/// Seeded beside, not in, [defaultCategories] for Personal spaces, so the
/// categoriser's labels stay as the model was trained.
const beggingSeed = CategorySeed('begging', 'Begging', CategoryType.expense);

/// Spending categories whose money is always a leakage, whatever the
/// payee's leak type says. See `LeakageBreakdown`.
const leakageCategoryKeys = {'begging'};

/// Interest a savings account earned: income, but never money arriving in a
/// day-to-day account. Made the first time a savings account's typed balance
/// shows interest, so it stays out of [defaultCategories] and the
/// categoriser's labels.
const interestSeed = CategorySeed('interest', 'Interest', CategoryType.income);

/// [interestSeed] under another name, for when the person already has a
/// category called Interest that is not income.
const interestEarnedSeed = CategorySeed(
  'interest',
  'Interest earned',
  CategoryType.income,
);

/// Money lent to a friend or relative, and their paying it back, as "I lent
/// this" and "Paying me back" file it in Personal-style spaces. Made the
/// first time it is used, so it stays out of [defaultCategories] and the
/// categoriser's labels. A transaction in it is linked to its loan in Lent
/// and borrowed and counts as neither spending nor income.
const moneyLentSeed = CategorySeed(
  'money_lent',
  'Money lent',
  CategoryType.debt,
);

/// A loan arriving, such as a bank or app loan paid into an account: money
/// borrowed, never income (audit PF-03). Seeded beside, not in,
/// [defaultCategories], so the categoriser's labels stay as the model was
/// trained (the model never suggests it; the person picks it).
const loanReceivedSeed = CategorySeed(
  'loan_received',
  'Loan received',
  CategoryType.debt,
);

/// Interest paid on a loan: an expense, never a payment off the loan
/// (audit PF-02). The interest part of a repayment counts here. Seeded
/// beside [defaultCategories] for the same reason as [loanReceivedSeed].
const loanInterestSeed = CategorySeed(
  'loan_interest',
  'Loan interest',
  CategoryType.expense,
);

/// The loan categories every space is seeded with.
const loanSeeds = [loanReceivedSeed, loanInterestSeed];

/// The key of [loanInterestSeed].
const loanInterestCategoryKey = 'loan_interest';

/// The seeded category money borrowed from friends and family, and paying
/// it back, is filed under.
const loanCategoryKey = 'loan_repayment';

/// The key of the seeded category money moved into savings counts under.
const savingsCategoryKey = 'savings';

/// The seeded category of money moved between the person's own accounts:
/// what an M-Pesa family member's moves wait under until its question is
/// answered (decision 0026 item 5).
const ownTransferCategoryKey = 'own_transfer';

/// An existing category as seeding sees it.
typedef ExistingCategory = ({String? key, String name});

/// The seeds not yet present in [existing], by key or by name (ignoring
/// case), so seeding twice adds nothing and never clashes with a category
/// the user made.
List<CategorySeed> missingSeeds(
  Iterable<ExistingCategory> existing, [
  List<CategorySeed> seeds = defaultCategories,
]) {
  final keys = <String>{};
  final names = <String>{};
  for (final c in existing) {
    if (c.key != null) keys.add(c.key!);
    names.add(categoryNameKey(c.name));
  }
  return [
    for (final seed in seeds)
      if (!keys.contains(seed.key) &&
          !names.contains(categoryNameKey(seed.name)))
        seed,
  ];
}

/// A category name tidied for storing: trimmed with single spaces. Null when
/// empty or longer than 60 characters.
String? cleanCategoryName(String raw) {
  final name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name.isEmpty || name.length > 60) return null;
  return name;
}

/// Compares category names regardless of case and spacing.
String categoryNameKey(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
