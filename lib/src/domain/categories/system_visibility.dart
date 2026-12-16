import '../enums.dart';
import 'system_categories.dart';

/// What decides whether a system category shows (owner, 2026-12-16).
///
/// Like `FulizaTracking`: a system category that is unused, or whose
/// feature is off, is left out of pickers, the Categories list and
/// Insights. Hidden never changes accounting: a matching message or record
/// is still filed and posted as before, and once it is there the category
/// shows again by itself.
class SystemCategoryUse {
  const SystemCategoryUse({
    this.usedIds = const {},
    this.fulizaShown = false,
    this.hasLoans = false,
    this.taxOn = false,
  });

  /// Categories at least one record is filed under.
  final Set<int> usedIds;

  /// `FulizaTracking.shown`: a Fuliza message read and "Track Fuliza" on.
  final bool fulizaShown;

  /// Any loan or debt record in the space.
  final bool hasLoans;

  /// Tax computation on.
  final bool taxOn;
}

/// The loan and lending categories, shown once there is a loan or debt.
const loanCategoryKeys = {
  'loan_received',
  'loan_repayment',
  'loan_interest',
  'money_lent',
};

/// Whether the category is hidden for now. Only system categories ever
/// are, and only those with a feature or no everyday use: Fuliza repayment
/// (the Fuliza rule exactly), the loan set, Investments, Interest and Tax.
/// Fees, own transfers and savings always show.
bool systemCategoryHidden({
  required int id,
  required String? key,
  required CategoryType type,
  required SystemCategoryUse use,
}) {
  if (!isSystemCategory(key, type) && key != 'investments') return false;
  if (key == 'fuliza_repayment') return !use.fulizaShown;
  if (use.usedIds.contains(id)) return false;
  if (loanCategoryKeys.contains(key)) return !use.hasLoans;
  if (key == 'tax') return !use.taxOn;
  return key == 'investments' || key == 'interest';
}
