// System categories hide while unused or their feature is off, and show
// again on the first matching record (owner, 2026-12-16).
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/categories/system_visibility.dart';
import 'package:pesaclarity/src/domain/enums.dart';

void main() {
  bool hidden(String key, CategoryType type, SystemCategoryUse use) =>
      systemCategoryHidden(id: 7, key: key, type: type, use: use);

  test('Fuliza follows FulizaTracking', () {
    expect(
      hidden('fuliza_repayment', CategoryType.debt, const SystemCategoryUse()),
      isTrue,
    );
    expect(
      hidden(
        'fuliza_repayment',
        CategoryType.debt,
        const SystemCategoryUse(fulizaShown: true),
      ),
      isFalse,
    );
  });

  test('loans show with a loan or debt, or once used', () {
    const none = SystemCategoryUse();
    expect(hidden('loan_received', CategoryType.debt, none), isTrue);
    expect(hidden('loan_interest', CategoryType.expense, none), isTrue);
    expect(
      hidden(
        'money_lent',
        CategoryType.debt,
        const SystemCategoryUse(hasLoans: true),
      ),
      isFalse,
    );
    expect(
      hidden(
        'loan_received',
        CategoryType.debt,
        const SystemCategoryUse(usedIds: {7}),
      ),
      isFalse,
    );
  });

  test('Tax shows with tax computation on or a tax record', () {
    expect(hidden('tax', CategoryType.tax, const SystemCategoryUse()), isTrue);
    expect(
      hidden('tax', CategoryType.tax, const SystemCategoryUse(taxOn: true)),
      isFalse,
    );
    expect(
      hidden('tax', CategoryType.tax, const SystemCategoryUse(usedIds: {7})),
      isFalse,
    );
  });

  test('Investments shows on first use; fees and user ones always show', () {
    expect(
      hidden('investments', CategoryType.savings, const SystemCategoryUse()),
      isTrue,
    );
    expect(
      hidden(
        'investments',
        CategoryType.savings,
        const SystemCategoryUse(usedIds: {7}),
      ),
      isFalse,
    );
    expect(
      hidden('fees_charges', CategoryType.expense, const SystemCategoryUse()),
      isFalse,
    );
    expect(
      hidden('own_transfer', CategoryType.transfer, const SystemCategoryUse()),
      isFalse,
    );
    expect(
      systemCategoryHidden(
        id: 1,
        key: null,
        type: CategoryType.expense,
        use: const SystemCategoryUse(),
      ),
      isFalse,
    );
  });
}
