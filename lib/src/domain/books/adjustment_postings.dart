import '../../core/money/money.dart';
import '../enums.dart';
import 'book_account.dart';
import 'books.dart';

/// The sources the journal posts from records other than transactions
/// (credit sales, credit purchases, stock, withheld tax and loan interest
/// adjustments). They used to be added to the Books at read time; they
/// are journal entries now, each with a deterministic identity in its
/// memo ([adjustmentIdentity]), posted once through the journal's writes
/// so closed months, the duplicate guard and reversals apply to them as
/// to every other entry.
const adjustmentSources = {
  JournalSource.creditSale,
  JournalSource.creditPurchase,
  JournalSource.stock,
  JournalSource.withheld,
  JournalSource.interestAdjustment,
};

/// An adjustment entry's identity, in the style of the consulting ones:
/// `<kind>/<id>/<event>/<currency>`, for example `creditSale/12/sale/KES`.
String adjustmentIdentity(
  JournalSource source,
  int id,
  String event,
  String currency,
) => '${source.name}/$id/$event/$currency';

/// The journal entries of the given records, in a fixed order: the same
/// lines the Books used to add at read time.
List<JournalEntry> adjustmentEntries({
  required Map<int, BookCategory> categories,
  Iterable<CreditSale> credits = const [],
  Iterable<CreditPurchase> purchases = const [],
  Iterable<StockEntry> stock = const [],
  Iterable<WithheldTax> withheld = const [],
  Iterable<LoanInterestPosting> interestAdjustments = const [],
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
    // Tax a client kept back: tax paid, off what they owe.
    for (final w in withheld)
      entry(
        JournalSource.withheld,
        w.sourceId,
        'withheld',
        w.at,
        w.currency,
        BookAccount.tax,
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
  ];
}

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
