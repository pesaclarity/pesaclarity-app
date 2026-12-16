/// Default category templates (docs/audit/intelligence/06, approved
/// 2026-12-16 with Begging kept) and the old-to-new restructure (07).
///
/// Keys stay the categoriser's labels: a template keeps every v3 key and
/// only renames it or puts it under a parent, so suggestions land in the
/// new places without a new model. New keys are parents and new
/// subcategories the model never predicts.
library;

import '../enums.dart';
import '../spaces/business_setup.dart';
import '../spaces/space.dart';
import 'default_categories.dart';
import 'subcategories.dart';
import 'system_categories.dart';

/// One category of a template, under [parent] (a key) or top level.
class TemplateCategory {
  const TemplateCategory(
    this.key,
    this.name,
    this.type, {
    this.parent,
    this.isDailySpending = false,
  });

  final String key;
  final String name;
  final CategoryType type;
  final String? parent;

  /// Counts towards day-to-day spending. A subcategory adds into its
  /// parent, whose flag is the one read.
  final bool isDailySpending;
}

const _i = CategoryType.income;
const _e = CategoryType.expense;

/// The Personal template (06 §2): 12 spending and 4 income top-level
/// categories, two levels at most, Begging kept on its own (owner,
/// 2026-12-16), and the system set.
const personalTemplate = <TemplateCategory>[
  TemplateCategory('salary', 'Salary', _i),
  TemplateCategory('business_income', 'Business and side income', _i),
  TemplateCategory('gifts_support', 'Gifts and support', _i),
  TemplateCategory(
    'money_received',
    'From people',
    _i,
    parent: 'gifts_support',
  ),
  TemplateCategory(
    'support_received',
    'Support from family',
    _i,
    parent: 'gifts_support',
  ),
  TemplateCategory('gifts_received', 'Gifts', _i, parent: 'gifts_support'),
  TemplateCategory('other_income', 'Other income', _i),
  TemplateCategory(
    'allowance_bursary',
    'Allowance and bursary',
    _i,
    parent: 'other_income',
  ),
  TemplateCategory('food', 'Food', _e, isDailySpending: true),
  TemplateCategory(
    'groceries',
    'Groceries',
    _e,
    parent: 'food',
    isDailySpending: true,
  ),
  TemplateCategory(
    'eating_out',
    'Eating out',
    _e,
    parent: 'food',
    isDailySpending: true,
  ),
  TemplateCategory(
    'snacks',
    'Snacks',
    _e,
    parent: 'food',
    isDailySpending: true,
  ),
  TemplateCategory('housing', 'Housing', _e),
  TemplateCategory('rent', 'Rent', _e, parent: 'housing'),
  TemplateCategory('utilities', 'Electricity', _e, parent: 'housing'),
  TemplateCategory('water', 'Water', _e, parent: 'housing'),
  TemplateCategory('gas', 'Gas', _e, parent: 'housing'),
  TemplateCategory('transport', 'Transport', _e, isDailySpending: true),
  TemplateCategory(
    'matatu_boda',
    'Matatu and boda',
    _e,
    parent: 'transport',
    isDailySpending: true,
  ),
  TemplateCategory(
    'ride_hailing',
    'Ride hailing',
    _e,
    parent: 'transport',
    isDailySpending: true,
  ),
  TemplateCategory('fuel', 'Fuel', _e, parent: 'transport'),
  TemplateCategory('parking', 'Parking', _e, parent: 'transport'),
  TemplateCategory(
    'airtime_data',
    'Phone and internet',
    _e,
    isDailySpending: true,
  ),
  TemplateCategory(
    'airtime',
    'Airtime',
    _e,
    parent: 'airtime_data',
    isDailySpending: true,
  ),
  TemplateCategory(
    'data_wifi',
    'Data and Wi-Fi',
    _e,
    parent: 'airtime_data',
    isDailySpending: true,
  ),
  TemplateCategory('education', 'Education', _e),
  TemplateCategory('school_fees', 'School fees', _e, parent: 'education'),
  TemplateCategory(
    'books_uniform',
    'Books and uniform',
    _e,
    parent: 'education',
  ),
  TemplateCategory('health', 'Health', _e),
  TemplateCategory('medical', 'Medical', _e, parent: 'health'),
  TemplateCategory('insurance', 'Insurance', _e, parent: 'health'),
  TemplateCategory('family_giving', 'Family and giving', _e),
  TemplateCategory(
    'family_support',
    'Family support',
    _e,
    parent: 'family_giving',
  ),
  TemplateCategory('giving', 'Church and giving', _e, parent: 'family_giving'),
  TemplateCategory('fundraisers', 'Fundraisers', _e, parent: 'family_giving'),
  TemplateCategory(
    'lifestyle',
    'Personal and lifestyle',
    _e,
    isDailySpending: true,
  ),
  TemplateCategory('shopping', 'Clothing', _e, parent: 'lifestyle'),
  TemplateCategory('personal_care', 'Personal care', _e, parent: 'lifestyle'),
  TemplateCategory(
    'entertainment',
    'Entertainment',
    _e,
    parent: 'lifestyle',
    isDailySpending: true,
  ),
  TemplateCategory('subscriptions', 'Subscriptions', _e, parent: 'lifestyle'),
  TemplateCategory(
    'betting',
    'Betting',
    _e,
    parent: 'lifestyle',
    isDailySpending: true,
  ),
  TemplateCategory('household', 'Household', _e),
  TemplateCategory('domestic_help', 'Domestic help', _e, parent: 'household'),
  TemplateCategory(
    'household_items',
    'Household items',
    _e,
    parent: 'household',
  ),
  // Kept on its own and still leakage (owner, 2026-12-16).
  TemplateCategory('begging', 'Begging', _e),
  // System set (06 §1).
  TemplateCategory('fees_charges', 'Bank and wallet charges', _e),
  TemplateCategory('loan_repayment', 'Loan repayment', CategoryType.debt),
  TemplateCategory('fuliza_repayment', 'Fuliza repayment', CategoryType.debt),
  TemplateCategory('savings', 'Savings', CategoryType.savings),
  TemplateCategory('chama', 'Chama', CategoryType.savings, parent: 'savings'),
  TemplateCategory('investments', 'Investments', CategoryType.savings),
  TemplateCategory('tax', 'Tax', CategoryType.tax),
  TemplateCategory('own_transfer', 'Own transfer', CategoryType.transfer),
];

/// The template for a new space of [kind], or null where the kind keeps its
/// current set (06 §4: Household, Savings group, Rental and Farm; a
/// Business gains its template's additions once it says what it sells).
List<TemplateCategory>? templateFor(SpaceKind kind) => switch (kind) {
  SpaceKind.personal || SpaceKind.other => personalTemplate,
  _ => null,
};

/// The v3 key the person may fold into another on confirm (07).
const friendsSocialKey = 'friends_social';

/// What a services business adds (06 §3), beside its kept set.
const consultingAdditions = <TemplateCategory>[
  TemplateCategory('professional_fees', 'Professional fees', _i),
  TemplateCategory('reimbursements', 'Reimbursements', _i),
  TemplateCategory('subcontractors', 'Subcontractors', _e),
  TemplateCategory('software_tools', 'Software and tools', _e),
  TemplateCategory('travel', 'Travel', _e),
  TemplateCategory('office', 'Office', _e),
  TemplateCategory('professional_costs', 'Professional costs', _e),
  TemplateCategory('marketing', 'Marketing', _e),
];

/// What a business that sells products adds (06 §4).
const retailAdditions = <TemplateCategory>[
  TemplateCategory('packaging', 'Packaging', _e),
  TemplateCategory('delivery', 'Transport and delivery', _e),
];

/// What a business that sells [sells] adds to its kept set (06 §3, §4):
/// both lists for a business that sells both, products first.
List<TemplateCategory> businessAdditionsFor(BusinessSells sells) =>
    switch (sells) {
      BusinessSells.services => consultingAdditions,
      BusinessSells.products => retailAdditions,
      BusinessSells.both => const [...retailAdditions, ...consultingAdditions],
    };

/// The [additions] a space lacks, by key or by name, so an import never
/// duplicates or overwrites a category the person has.
List<TemplateCategory> missingAdditions(
  Iterable<ExistingCategory> existing,
  List<TemplateCategory> additions,
) {
  final keys = {for (final c in existing) ?c.key};
  final names = {for (final c in existing) categoryNameKey(c.name)};
  return [
    for (final t in additions)
      if (!keys.contains(t.key) && !names.contains(categoryNameKey(t.name))) t,
  ];
}

/// A category as the restructure sees it.
typedef PlanCategory = ({
  int id,
  String? key,
  String name,
  CategoryType type,
  int? parentId,
  bool archived,
});

/// What one change does.
enum RestructureAction {
  /// A template category the space lacks is added.
  add,

  /// A seeded category whose name the person never changed takes the
  /// template's name.
  rename,

  /// A category goes under a parent. Its id, records and budgets stay; its
  /// money now also adds into the parent.
  moveUnder,

  /// Friends and social joins Entertainment: only when the person confirms.
  merge,
}

/// One line of the preview.
class RestructureChange {
  const RestructureChange({
    required this.action,
    required this.key,
    required this.toName,
    this.categoryId,
    this.fromName,
    this.parentKey,
    this.optional = false,
  });

  final RestructureAction action;
  final String key;

  /// The existing category, or null for [RestructureAction.add].
  final int? categoryId;
  final String? fromName;

  /// The new name, or for a move or merge the place it goes to.
  final String toName;
  final String? parentKey;

  /// Only applied when the person confirms it (the merge).
  final bool optional;

  /// "Fuel → Transport › Fuel" and the like.
  String get label => switch (action) {
    RestructureAction.add => 'Add $toName',
    RestructureAction.rename => '$fromName → $toName',
    RestructureAction.moveUnder => '$fromName → $toName',
    RestructureAction.merge => 'Merge $fromName into $toName',
  };
}

/// Every change taking [existing] to [template], in order: parents first.
/// Mapping is by key, never by name; user-made (keyless) and archived
/// categories are never touched; nothing is deleted. A seeded category is
/// renamed only while it still has its seeded name. A move is left out when
/// the category has subcategories of its own (one level only) or its type
/// differs from the parent's.
List<RestructureChange> planRestructure(
  List<PlanCategory> existing,
  List<TemplateCategory> template,
) {
  final byKey = {
    for (final c in existing)
      if (c.key != null && !c.archived) c.key!: c,
  };
  final names = {for (final c in existing) categoryNameKey(c.name)};
  final hasChildren = {
    for (final c in existing)
      if (c.parentId != null) c.parentId!,
  };
  final seededNames = {
    for (final s in [...defaultCategories, beggingSeed, ...loanSeeds])
      s.key: s.name,
  };
  final templateByKey = {for (final t in template) t.key: t};
  final changes = <RestructureChange>[];
  final added = <String>{};
  for (final t in template) {
    final c = byKey[t.key];
    if (c == null) {
      // A name the person already uses is theirs: no second row.
      if (names.contains(categoryNameKey(t.name))) continue;
      changes.add(
        RestructureChange(
          action: RestructureAction.add,
          key: t.key,
          toName: t.name,
          parentKey: t.parent,
        ),
      );
      added.add(t.key);
      names.add(categoryNameKey(t.name));
      continue;
    }
    if (c.name != t.name &&
        seededNames[t.key] == c.name &&
        !names.contains(categoryNameKey(t.name))) {
      changes.add(
        RestructureChange(
          action: RestructureAction.rename,
          key: t.key,
          categoryId: c.id,
          fromName: c.name,
          toName: t.name,
        ),
      );
      names.add(categoryNameKey(t.name));
    }
    final parentKey = t.parent;
    if (parentKey == null || c.parentId != null || hasChildren.contains(c.id)) {
      continue;
    }
    final parent = byKey[parentKey];
    final parentType = parent?.type ?? templateByKey[parentKey]?.type;
    if ((parent == null && !added.contains(parentKey)) ||
        parentType != c.type ||
        (parent != null && parent.parentId != null)) {
      continue;
    }
    final parentName = parent?.name ?? templateByKey[parentKey]!.name;
    changes.add(
      RestructureChange(
        action: RestructureAction.moveUnder,
        key: t.key,
        categoryId: c.id,
        fromName: c.name,
        toName: categoryPath(t.name, parentName: parentName),
        parentKey: parentKey,
      ),
    );
  }
  final friends = byKey[friendsSocialKey];
  final into = byKey[categoryLabelAliases[friendsSocialKey]];
  if (friends != null &&
      !isSystemCategory(friends.key, friends.type) &&
      (into != null || added.contains('entertainment'))) {
    changes.add(
      RestructureChange(
        action: RestructureAction.merge,
        key: friendsSocialKey,
        categoryId: friends.id,
        fromName: friends.name,
        toName: into?.name ?? templateByKey['entertainment']!.name,
        optional: true,
      ),
    );
  }
  return changes;
}

/// One line of the restructure preview (07): the change and what it
/// touches. No money moves: the month's top-level total is the same before
/// and after.
class RestructureLine {
  const RestructureLine(
    this.change, {
    this.transactions = 0,
    this.budgets = 0,
    this.parentBudgeted = false,
  });

  final RestructureChange change;

  /// Transactions filed under the category.
  final int transactions;

  /// Plan lines on the category; they stay on it.
  final int budgets;

  /// The parent has a plan line of its own that would now also take this
  /// category's money (13 §3, double-plan risk).
  final bool parentBudgeted;
}
