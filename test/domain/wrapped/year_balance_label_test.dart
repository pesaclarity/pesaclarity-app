// Doc 27 §1.5, HX-60: Personal's balance card says what it adds up,
// "Income and spending balance", and what is not in it; a business's card
// says "Operating cash flow" (owner decision 2027-01-02). Synthetic records.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrapped_cards.dart';

import '../../helpers/wrap_ledger.dart';
import '../../helpers/year_review_sample.dart';

var _id = 0;

int _kes(int shillings) => shillings * 100;

LedgerEntry _e(
  CalendarDate day,
  int shillings, {
  TransactionKind kind = TransactionKind.paybill,
  bool inflow = false,
  String? payee,
  int? categoryId,
  CategoryType? type = CategoryType.expense,
  int fee = 0,
}) => LedgerEntry(
  id: ++_id,
  accountId: 1,
  occurredAt: day.startInstant.add(const Duration(hours: 10)),
  amountMinor: _kes(shillings),
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  payeeName: payee,
  payeeId: payee?.hashCode,
  categoryId: categoryId,
  categoryType: type,
  feeMinor: _kes(fee),
);

/// Pay on the 1st and shopping on the 10th of each month in [months].
List<LedgerEntry> _personal(int year, Iterable<int> months, {int day = 1}) => [
  for (final m in months) ...[
    _e(
      CalendarDate(year, m, day),
      50000,
      inflow: true,
      kind: TransactionKind.received,
      payee: 'Employer',
      type: CategoryType.income,
    ),
    _e(CalendarDate(year, m, 10), 20000, kind: TransactionKind.till),
  ],
];

void main() {
  group('HX-60: the balance card is named for what it adds up', () {
    test('Personal: "Income and spending balance", with what is not in '
        'it', () {
      final r = wrapReview(
        _personal(2026, [for (var m = 1; m <= 12; m++) m]),
        year: 2026,
        today: CalendarDate(2026, 12, 31),
      );
      // 12 x 50,000 in, 12 x 20,000 out: 360,000.
      expect(r.now.netCashFlowMinor, _kes(360000));
      final card = cashFlowCard(r).summary;
      expect(
        card,
        startsWith(
          'Income and spending balance +KES 360,000. Money in less '
          'spending and fees. Savings, loan repayments and tax are not in '
          'it.',
        ),
      );
      expect(card, isNot(contains('Net cash flow')));
    });

    // Owner decision 2027-01-02: was 'Business keeps "Net cash flow"'.
    test('Business says "Operating cash flow"', () {
      final r = sampleBusinessReview();
      expect(r.isBusiness, isTrue);
      final card = cashFlowCard(r).summary;
      // Owner decision 2027-01-02: was 'Net cash flow '.
      expect(card, startsWith('Operating cash flow '));
      // Owner decision 2027-01-02: was 'Cash in less cash out, when the
      // money moved.'
      expect(
        card,
        contains(
          'Cash received less spending, fees, interest, tax and supplier '
          'payments. Borrowing, debt repaid and owner money are not in it.',
        ),
      );
      expect(card, isNot(contains('Net cash flow')));
      expect(card, isNot(contains('Income and spending balance')));
    });
  });
}
