// Doc 27 §1.5, HX-61: a business's cash out has what settled supplier
// bills and tax paid as well as spending and charges, all from the shared
// query layer; the owner's own money in and out are their own figures and
// rows, never revenue, costs or cash. Synthetic records; every figure
// worked by hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrapped_cards.dart';

import '../../helpers/wrap_ledger.dart';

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

const _supplier = 10, _tax = 11, _capital = 12, _ownerPay = 13;

const Map<int, BookCategory> _categories = {
  _supplier: (key: supplierPaymentsKey, type: CategoryType.debt),
  _tax: (key: null, type: CategoryType.tax),
  _capital: (key: ownerCapitalCategoryKey, type: CategoryType.transfer),
  _ownerPay: (key: ownerPayCategoryKey, type: CategoryType.transfer),
};

/// A consultant's 2026: 90,000 from a client and desk rent of 15,000 with a
/// 50 fee each month; 20,000 paid to a supplier on 10 Mar, 30,000 tax on
/// 20 Apr; the owner put in 50,000 on 2 Jan and paid themselves 40,000 on
/// 20 Dec.
List<LedgerEntry> _studio() => [
  _e(
    CalendarDate(2026, 1, 2),
    50000,
    inflow: true,
    kind: TransactionKind.received,
    payee: 'Owner',
    categoryId: _capital,
    type: CategoryType.transfer,
  ),
  for (var m = 1; m <= 12; m++) ...[
    _e(
      CalendarDate(2026, m, 3),
      90000,
      inflow: true,
      kind: TransactionKind.received,
      payee: 'Sample Client',
      type: CategoryType.income,
    ),
    _e(CalendarDate(2026, m, 6), 15000, payee: 'Desk rent', fee: 50),
  ],
  _e(
    CalendarDate(2026, 3, 10),
    20000,
    payee: 'Sample Supplier',
    categoryId: _supplier,
    type: CategoryType.debt,
  ),
  _e(
    CalendarDate(2026, 4, 20),
    30000,
    payee: 'Tax office',
    categoryId: _tax,
    type: CategoryType.tax,
  ),
  _e(
    CalendarDate(2026, 12, 20),
    40000,
    kind: TransactionKind.sent,
    payee: 'Owner',
    categoryId: _ownerPay,
    type: CategoryType.transfer,
  ),
];

void main() {
  group('HX-61: a business year\'s cash out and the owner\'s money', () {
    test('supplier payments and tax are cash out; owner money is apart '
        'from revenue, costs and cash', () {
      final r = wrapReview(
        _studio(),
        year: 2026,
        today: CalendarDate(2027, 1, 10),
        space: wrapStudio,
        categories: _categories,
      );
      final b = r.business!;
      // Revenue 12 x 90,000 = 1,080,000. Costs on the books: 12 x 15,050
      // = 180,600 and the 30,000 tax, 210,600. Neither has the owner's
      // 50,000 or 40,000, nor the supplier payment (a bill settled, not a
      // new cost).
      expect(b.revenueMinor, _kes(1080000));
      expect(b.costsMinor, _kes(180600 + 30000));
      // Cash in: the client's 1,080,000; the owner's 50,000 is not.
      expect(b.cashInMinor, _kes(1080000));
      // Cash out: 180,600 + 20,000 to the supplier + 30,000 tax = 230,600.
      expect(b.suppliersPaidMinor, _kes(20000));
      expect(b.taxPaidMinor, _kes(30000));
      expect(b.cashOutMinor, _kes(230600));
      expect(b.netCashFlowMinor, _kes(1080000 - 230600));
      // The owner's own money, each on its own.
      expect(b.ownerMoneyInMinor, _kes(50000));
      expect(b.ownerMoneyOutMinor, _kes(40000));

      final card = cashFlowCard(r).summary;
      expect(card, contains('Net cash flow +KES 849,400'));
      expect(card, contains('Cash in KES 1,080,000'));
      expect(card, contains('Cash out KES 230,600'));
      expect(card, contains('Owner money in KES 50,000'));
      expect(card, contains('Owner money out KES 40,000'));
    });

    test("a supplier paid from the owner's M-Pesa is cash out too", () {
      // The business's money held on the owner's account posts to that
      // account, not to a wallet of its own (decision 0027).
      final owners = AccountOpening(
        id: 2,
        type: AccountType.ownersAccount,
        openingBalanceMinor: 0,
        openingDate: DateTime.utc(2000),
      );
      final paid = LedgerEntry(
        id: ++_id,
        accountId: 2,
        occurredAt: CalendarDate(2026, 5, 4).startInstant,
        amountMinor: _kes(10000),
        direction: TransactionDirection.outflow,
        kind: TransactionKind.paybill,
        categoryId: _supplier,
        categoryType: CategoryType.debt,
      );
      final r = wrapReview(
        [paid],
        year: 2026,
        today: CalendarDate(2027, 1, 10),
        space: wrapStudio,
        categories: _categories,
        accounts: [wrapMpesa, owners],
      );
      expect(r.business!.suppliersPaidMinor, _kes(10000));
    });

    test('a year with only owner money still shows the card; no owner '
        'money, no owner rows', () {
      final only = wrapReview(
        [_studio().first],
        year: 2026,
        today: CalendarDate(2027, 1, 10),
        space: wrapStudio,
        categories: _categories,
      );
      expect(only.business!.cashInMinor, 0);
      expect(only.business!.cashOutMinor, 0);
      expect(only.cards, contains(WrapCard.cashFlow));
      expect(cashFlowCard(only).summary, contains('Owner money in KES 50,000'));

      final none = wrapReview(
        [
          for (final e in _studio())
            if (e.categoryId != _capital && e.categoryId != _ownerPay) e,
        ],
        year: 2026,
        today: CalendarDate(2027, 1, 10),
        space: wrapStudio,
        categories: _categories,
      );
      expect(cashFlowCard(none).summary, isNot(contains('Owner money')));
    });
  });
}
