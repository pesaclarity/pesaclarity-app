import '../../core/money/money.dart';
import '../debts/added_interest.dart';
import '../enums.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import 'book_account.dart';
import 'books.dart';

/// The sources the journal posts from records other than a transaction's
/// own entry (stock bought to sell, interest paid by hand, what was owed
/// before the records, credit sales, credit purchases, stock, withheld tax,
/// loan interest adjustments and bills paid from outside the app). They used to be added to the Books at read time; they
/// are journal entries now, each with a deterministic identity in its
/// memo ([adjustmentIdentity]), posted once through the journal's writes
/// so closed months, the duplicate guard and reversals apply to them as
/// to every other entry.
const adjustmentSources = {
  JournalSource.restock,
  JournalSource.handPayment,
  JournalSource.owedBefore,
  JournalSource.creditSale,
  JournalSource.creditPurchase,
  JournalSource.stock,
  JournalSource.withheld,
  JournalSource.interestAdjustment,
  JournalSource.outsidePayment,
  JournalSource.loanOpening,
  JournalSource.loanCorrection,
};

/// An adjustment entry's identity, in the style of the consulting ones:
/// `<kind>/<id>/<event>/<currency>`, for example `creditSale/12/sale/KES`.
/// Whether [entry] is an adjustment that posts loan interest: one a lender
/// added (an interest adjustment), or interest paid by hand (HX-35).
bool isLoanInterestAdjustment(JournalEntry entry) => switch (entry.source) {
  JournalSource.interestAdjustment => true,
  JournalSource.handPayment =>
    entry.memo?.startsWith('${JournalSource.handPayment.name}/') == true &&
        entry.memo!.contains('/interest/'),
  _ => false,
};

String adjustmentIdentity(
  JournalSource source,
  int id,
  String event,
  String currency,
) => '${source.name}/$id/$event/$currency';

/// The principal of a loan repayment recorded by hand (no message shows
/// it, so no account the app keeps moved): off what the person owes
/// ([toYou] false) or off what they are owed ([toYou] true).
class HandRepayment {
  const HandRepayment({
    required this.paymentId,
    required this.at,
    required this.currency,
    required this.amountMinor,
    required this.toYou,
  });

  final int paymentId;
  final DateTime at;
  final String currency;
  final int amountMinor;
  final bool toYou;
}

/// What a loan stood at when the books start beyond what its own
/// transactions borrowed or lent (D14): a debt in Debts ([toYou] false)
/// or money lent ([toYou] true), in the loan's currency. Above zero.
class LoanOpening {
  const LoanOpening({
    required this.loanId,
    required this.at,
    required this.currency,
    required this.amountMinor,
    required this.toYou,
  });

  final int loanId;
  final DateTime at;
  final String currency;
  final int amountMinor;
  final bool toYou;

  /// The event name in the entry's identity: `debt` or `lent`.
  String get event => toYou ? 'lent' : 'debt';
}

/// A debt's records brought to its lender's stated balance, once the
/// person said the gap was repaid outside messages: [amountMinor] (above
/// zero) less is owed, paid from outside the app, on [at]. [itemId] is the
/// reconciliation item the person answered.
class LoanCorrection {
  const LoanCorrection({
    required this.itemId,
    required this.at,
    required this.currency,
    required this.amountMinor,
  });

  final int itemId;
  final DateTime at;
  final String currency;
  final int amountMinor;
}

/// The journal entries of the given records, in a fixed order: the same
/// lines the Books used to add at read time.
List<JournalEntry> adjustmentEntries({
  required Map<int, BookCategory> categories,
  Iterable<CreditSale> credits = const [],
  Iterable<CreditPurchase> purchases = const [],
  Iterable<StockEntry> stock = const [],
  Iterable<WithheldTax> withheld = const [],
  Iterable<LoanInterestPosting> interestAdjustments = const [],
  Iterable<AddedInterestCleared> interestCleared = const [],
  Iterable<LedgerEntry> restocks = const [],
  Iterable<LedgerEntry> handInterest = const [],
  Iterable<HandRepayment> handRepayments = const [],
  Iterable<OwedBefore> owedBefore = const [],
  Iterable<LedgerEntry> outsidePayments = const [],
  Iterable<LoanOpening> loanOpenings = const [],
  Iterable<LoanCorrection> loanCorrections = const [],
}) {
  JournalEntry entry(
    JournalSource source,
    int id,
    String event,
    DateTime at,
    String currency,
    BookAccount debit,
    BookAccount credit,
    int minor,
  ) => JournalEntry(
    source: source,
    sourceId: id,
    at: at,
    currency: currency,
    memo: adjustmentIdentity(source, id, event, currency),
    lines: [JournalLine(debit, minor), JournalLine(credit, -minor)],
  );

  return [
    // Stock bought to sell is owned until it sells, not spent: moved from
    // what the transaction spent to stock.
    for (final e in restocks)
      if (roleOf(e) == LedgerRole.spending)
        entry(
          JournalSource.restock,
          e.id,
          'restock',
          e.occurredAt,
          e.currency,
          BookAccount.stock,
          e.categoryId != null && categories.containsKey(e.categoryId)
              ? BookAccount.category(e.categoryId!, income: false)
              : BookAccount.uncategorisedSpending,
          e.isOutflow ? e.amountMinor : -e.amountMinor,
        ),
    // Interest paid by hand: Loan interest, paid from money outside the
    // books, which comes in as the person's own, as an opening does.
    for (final e in handInterest)
      if (e.handPaymentId case final id? when e.amountMinor > 0)
        entry(
          JournalSource.handPayment,
          id,
          'interest',
          e.occurredAt,
          e.currency,
          loanInterestAccount(categories),
          BookAccount.openingBalances,
          e.amountMinor,
        ),
    // Bills paid from outside the app (L1-3): posted as a payment of
    // theirs would be, with money from outside the app in place of an
    // account, so none of the person's accounts moves.
    for (final e in outsidePayments)
      if (e.outsidePaymentId case final id? when e.amountMinor > 0)
        JournalEntry(
          source: JournalSource.outsidePayment,
          sourceId: id,
          at: e.occurredAt,
          currency: e.currency,
          memo: adjustmentIdentity(
            JournalSource.outsidePayment,
            id,
            'paid',
            e.currency,
          ),
          lines: [
            for (final l in postEntry(e, categories: categories).lines)
              l.account == BookAccount.money(e.accountId)
                  ? JournalLine(BookAccount.outsideTheApp, l.amountMinor)
                  : l,
          ],
        ),
    // A repayment by hand, from or into money outside the books, which
    // comes and goes as the person's own, as an opening does: it moves
    // Borrowed or Owed to you as it moves the register (L1, L2).
    for (final r in handRepayments)
      if (r.amountMinor > 0)
        r.toYou
            ? entry(
                JournalSource.handPayment,
                r.paymentId,
                'repaidToYou',
                r.at,
                r.currency,
                BookAccount.openingBalances,
                BookAccount.owedToYou,
                r.amountMinor,
              )
            : entry(
                JournalSource.handPayment,
                r.paymentId,
                'principal',
                r.at,
                r.currency,
                BookAccount.borrowed,
                BookAccount.openingBalances,
                r.amountMinor,
              ),
    // A loan's opening (D14): what it stood at beyond what its own
    // transactions borrowed or lent, from the person's own money outside
    // the books, as an opening does. Each loan's sub-ledger starts here.
    for (final o in loanOpenings)
      if (o.amountMinor > 0)
        o.toYou
            ? entry(
                JournalSource.loanOpening,
                o.loanId,
                o.event,
                o.at,
                o.currency,
                BookAccount.owedToYou,
                BookAccount.openingBalances,
                o.amountMinor,
              )
            : entry(
                JournalSource.loanOpening,
                o.loanId,
                o.event,
                o.at,
                o.currency,
                BookAccount.openingBalances,
                BookAccount.borrowed,
                o.amountMinor,
              ),
    // Repaid outside messages (owner decision, 24 Dec 2026): the debt's
    // sub-ledger falls to the lender's figure, paid from outside the app,
    // as a bill paid outside the app is.
    for (final c in loanCorrections)
      if (c.amountMinor > 0)
        entry(
          JournalSource.loanCorrection,
          c.itemId,
          'repaid',
          c.at,
          c.currency,
          BookAccount.borrowed,
          BookAccount.outsideTheApp,
          c.amountMinor,
        ),
    // Owed from before the records: opens with the books.
    for (final o in owedBefore)
      o.toYou
          ? entry(
              JournalSource.owedBefore,
              o.sourceId,
              'owedToYou',
              o.at,
              o.currency,
              BookAccount.owedToYou,
              BookAccount.openingBalances,
              o.amountMinor,
            )
          : entry(
              JournalSource.owedBefore,
              o.sourceId,
              'owedToSuppliers',
              o.at,
              o.currency,
              BookAccount.openingBalances,
              BookAccount.owedToSuppliers,
              o.amountMinor,
            ),
    // A sale on credit: a sale when made, against what the customer owes.
    for (final c in credits)
      entry(
        JournalSource.creditSale,
        c.paymentId,
        'sale',
        c.at,
        c.currency,
        BookAccount.owedToYou,
        BookAccount.category(c.salesCategoryId, income: true),
        c.amountMinor,
      ),
    // Stock or a cost bought to pay later, owed to the supplier.
    for (final p in purchases)
      entry(
        JournalSource.creditPurchase,
        p.recordId,
        'purchase',
        p.at,
        p.currency,
        p.toStock
            ? BookAccount.stock
            : BookAccount.category(p.categoryId, income: false),
        BookAccount.owedToSuppliers,
        p.amountMinor,
      ),
    for (final m in stock) _stockEntry(m),
    // Tax a client kept back: a Withholding tax credit, off what they
    // owe, as consulting posts it (DB-31). One rule for every withholding:
    // what was posted as tax before it moved to the credit in the open
    // month at version 102 (`moveLegacyWithholdingToCredit`).
    for (final w in withheld)
      entry(
        JournalSource.withheld,
        w.sourceId,
        'withheld',
        w.at,
        w.currency,
        const BookAccount.fixed(BookAccountKind.withholdingTaxCredit),
        BookAccount.owedToYou,
        w.amountMinor,
      ),
    // A loan's dated interest adjustment: Dr Loan interest, Cr Borrowed.
    // Only a higher lender balance is interest.
    for (final a in interestAdjustments)
      if (a.amountMinor > 0)
        entry(
          JournalSource.interestAdjustment,
          a.id,
          'interest',
          a.at,
          a.currency,
          loanInterestAccount(categories),
          BookAccount.borrowed,
          a.amountMinor,
        ),
    // A repayment's interest part that paid interest the lender had added
    // (D-40): it comes off what is owed, not a second cost. The repayment
    // posted it under Loan interest; this moves it to Borrowed, dated with
    // the repayment: Dr Borrowed, Cr Loan interest. One entry per
    // adjustment it cleared, so each loan's sub-ledger finds its debt.
    for (final c in interestCleared)
      if (c.amountMinor > 0)
        entry(
          JournalSource.interestAdjustment,
          c.adjustmentId,
          'paid-${c.transactionId}',
          c.at,
          c.currency,
          BookAccount.borrowed,
          loanInterestAccount(categories),
          c.amountMinor,
        ),
  ];
}

/// Whether [entry], an interest adjustment entry, is interest a
/// repayment paid off interest the lender had added (D-40), rather than
/// interest added.
bool isAddedInterestPaid(JournalEntry entry) =>
    entry.source == JournalSource.interestAdjustment &&
    entry.memo?.contains('/paid-') == true;

/// Posts one stock move.
JournalEntry _stockEntry(StockEntry m) {
  final other = switch (m.kind) {
    StockMoveKind.opening => BookAccount.openingBalances,
    StockMoveKind.sold => BookAccount.costOfSales,
    StockMoveKind.counted when m.reason == CountReason.miscounted =>
      BookAccount.balanceDifferences,
    StockMoveKind.counted || StockMoveKind.restocked => BookAccount.stockLosses,
  };
  final cost = m.up ? m.costMinor : -m.costMinor;
  final currency = BaseCurrency.code;
  return JournalEntry(
    source: JournalSource.stock,
    sourceId: m.moveId,
    at: m.at,
    currency: currency,
    memo: adjustmentIdentity(
      JournalSource.stock,
      m.moveId,
      m.kind.name,
      currency,
    ),
    lines: [JournalLine(BookAccount.stock, cost), JournalLine(other, -cost)],
  );
}
