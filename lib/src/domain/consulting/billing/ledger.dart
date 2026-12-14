import '../../time/calendar.dart';
import 'invoice_status.dart';

/// The books' accounts a consulting invoice moves (doc 16 §9).
enum BillingAccount {
  receivable,
  professionalFees,

  /// Reimbursements billed: recoveries, kept apart from revenue.
  recoveries,
  cashReceived,
  withholdingTaxCredit,
  bankCharges,
  badDebt,
}

/// One side of a double entry: positive debits, negative credits.
class BillingPosting {
  const BillingPosting(this.on, this.account, this.amountMinor, this.currency);

  final CalendarDate on;
  final BillingAccount account;
  final int amountMinor;
  final String currency;

  @override
  String toString() => '$on ${account.name} $amountMinor $currency';
}

/// The double entries of one invoice: issue (receivable against fees and
/// recoveries), each allocation and its reversal, each write-off and its
/// reversal. Every entry balances; revenue never moves after issue.
List<BillingPosting> invoicePostings({
  required String currency,
  required CalendarDate issuedOn,
  required int feesMinor,
  required int reimbursedMinor,
  required List<
    ({CalendarDate on, int amountMinor, AllocationKind kind, bool reversal})
  >
  allocations,
  required List<({CalendarDate on, int amountMinor, CalendarDate? reversedOn})>
  writeOffs,
}) {
  BillingPosting p(CalendarDate on, BillingAccount a, int m) =>
      BillingPosting(on, a, m, currency);
  final out = <BillingPosting>[
    p(issuedOn, BillingAccount.receivable, feesMinor + reimbursedMinor),
    p(issuedOn, BillingAccount.professionalFees, -feesMinor),
    if (reimbursedMinor != 0)
      p(issuedOn, BillingAccount.recoveries, -reimbursedMinor),
  ];
  for (final a in allocations) {
    final sign = a.reversal ? -1 : 1;
    final debit = switch (a.kind) {
      AllocationKind.payment => BillingAccount.cashReceived,
      AllocationKind.withheldTax => BillingAccount.withholdingTaxCredit,
      AllocationKind.bankCharge => BillingAccount.bankCharges,
    };
    out
      ..add(p(a.on, debit, sign * a.amountMinor))
      ..add(p(a.on, BillingAccount.receivable, -sign * a.amountMinor));
  }
  for (final w in writeOffs) {
    out
      ..add(p(w.on, BillingAccount.badDebt, w.amountMinor))
      ..add(p(w.on, BillingAccount.receivable, -w.amountMinor));
    final back = w.reversedOn;
    if (back != null) {
      out
        ..add(p(back, BillingAccount.badDebt, -w.amountMinor))
        ..add(p(back, BillingAccount.receivable, w.amountMinor));
    }
  }
  return out;
}

/// What [postings] leave on each account.
Map<BillingAccount, int> balances(Iterable<BillingPosting> postings) {
  final out = <BillingAccount, int>{};
  for (final p in postings) {
    out[p.account] = (out[p.account] ?? 0) + p.amountMinor;
  }
  return out;
}
