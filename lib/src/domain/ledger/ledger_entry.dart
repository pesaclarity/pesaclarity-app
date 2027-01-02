import '../../core/money/exact_rate.dart';
import '../../core/money/money.dart';
import '../enums.dart';
import '../money/amount_checks.dart';
import '../time/calendar.dart';

/// Where the ids of hand payment interest entries start, below zero, so
/// they never meet a transaction's id or a balance record's (`-id`).
const handInterestIdBase = 1 << 40;

/// The id of the entry for the interest of hand payment [paymentId].
int handInterestEntryId(int paymentId) => -(handInterestIdBase + paymentId);

/// Where the ids of bills paid outside the app start, below zero, between
/// balance records' (`-id`) and hand payment interest's.
const outsidePaymentIdBase = 1 << 39;

/// The id of the entry for bill [paymentId] marked paid outside the app.
int outsidePaymentEntryId(int paymentId) => -(outsidePaymentIdBase + paymentId);

/// Where, among bills paid outside the app, one-offs and arrears ticked
/// paid start (SB-16), so their ids never meet a plan payment's.
const tickedItemIdBase = 1 << 38;

/// The id of the entry for budget item [itemId] ticked paid outside the
/// app: its [LedgerEntry.outsidePaymentId] is `tickedItemIdBase + itemId`.
int tickedItemEntryId(int itemId) =>
    outsidePaymentEntryId(tickedItemIdBase + itemId);

/// Where the ids of loan interest adjustment entries start, below the hand
/// payment interest ones.
const interestAdjustmentIdBase = 1 << 41;

/// The id of the entry for loan interest adjustment [adjustmentId].
int interestAdjustmentEntryId(int adjustmentId) =>
    -(interestAdjustmentIdBase + adjustmentId);

/// Where the ids of kept balance enquiries start (L-4), below loan
/// interest adjustments'. Such an entry moves nothing: it only closes a
/// balance check's gap.
const enquiryIdBase = 1 << 42;

/// The id of the entry for kept balance enquiry [observationId].
int enquiryEntryId(int observationId) => -(enquiryIdBase + observationId);

/// One transaction as the ledger rules see it: immutable, amounts in integer
/// minor units, with its payee's category already resolved.
class LedgerEntry {
  LedgerEntry({
    required this.id,
    required this.accountId,
    required this.occurredAt,
    required int amountMinor,
    required this.direction,
    required this.kind,
    String? currency,
    int feeMinor = 0,
    this.payeeId,
    this.categoryId,
    this.subcategoryId,
    this.categoryType,
    this.isDailySpending = false,
    this.isLoanInterest = false,
    this.categoryIsAuto = false,
    this.needsPurpose = false,
    this.transferPairId,
    this.guessedPairId,
    this.transferAccountId,
    this.source = TransactionSource.sms,
    this.payeeName,
    this.leakType = LeakType.none,
    this.inLeakageCategory = false,
    this.tagIds = const {},
    this.counterpartyName,
    this.counterpartyKind,
    this.counterpartyValue,
    this.note,
    this.balanceAfterMinor,
    this.claimedBalanceMinor,
    this.availableBalanceMinor,
    this.owedAfterMinor,
    this.owedDueAt,
    this.originalAmountMinor,
    this.originalCurrency,
    this.exchangeCostMinor,
    this.gotRateMicros,
    this.gotRateExact,
    this.gotRateCurrency,
    this.linkedSpaceId,
    this.heldForAccountId,
    this.placeId,
    this.lentLoanId,
    this.repaysFamilyLoan = false,
    this.repaysDebt = false,
    this.borrowedForDebt = false,
    this.reversedPair = false,
    this.unpairedReversal = false,
    this.customerPaidMinor,
    this.lentRepaidMinor,
    this.loanPartMinor,
    this.interestPartMinor,
    this.clearsAddedInterestMinor,
    this.inPersonalSpace = false,
    this.hiddenFromTotals = false,
    this.splitWholeMinor,
    this.splitIndex,
    this.awayHeldForAccountId,
    this.splitParts,
    this.receiptNo,
  }) : currency = currency ?? BaseCurrency.code,
       amountMinor = notNegative(amountMinor, 'amountMinor'),
       feeMinor = notNegative(feeMinor, 'feeMinor');

  final int id;
  final int accountId;

  /// The account balance the institution reported after this entry, such as
  /// M-Pesa's "New M-PESA balance". Null when the message gave none.
  final int? balanceAfterMinor;

  /// A balance the reader found or the person typed while checking the
  /// message: used only when it agrees with the checkpoint before it.
  final int? claimedBalanceMinor;

  /// The code the institution printed for it, such as M-Pesa's receipt.
  /// A Fuliza draw prints the code of the payment it funded.
  final String? receiptNo;

  /// An available balance the message printed: shown and compared with
  /// the running balance ([availableGap]), never a checkpoint.
  final int? availableBalanceMinor;

  /// For a Fuliza draw, what the message said is owed in all after it,
  /// daily charges included, and when it is due.
  final int? owedAfterMinor;
  final DateTime? owedDueAt;
  final DateTime occurredAt;

  /// Always positive; [direction] says which way it moved.
  final int amountMinor;
  final TransactionDirection direction;
  final TransactionKind kind;
  final String currency;

  /// Transaction cost charged on top of [amountMinor], such as an M-Pesa fee.
  final int feeMinor;
  final int? payeeId;

  /// The category override, or else the payee's default category.
  ///
  /// Always a top-level category: a subcategory's money adds up into its
  /// parent here, and [subcategoryId] says which subcategory it was.
  final int? categoryId;

  /// The subcategory of [categoryId] the transaction is in, such as Uber
  /// under Transport; null for the parent itself.
  final int? subcategoryId;

  /// The category the person sees on the transaction: the subcategory when
  /// there is one.
  int? get ownCategoryId => subcategoryId ?? categoryId;

  final CategoryType? categoryType;

  /// Whether [categoryId] counts towards the day-to-day budget.
  final bool isDailySpending;

  /// Whether [categoryId] is Loan interest (or one of its subcategories):
  /// a financial cost, never ordinary spending, however it was recorded
  /// (HX-35). See `LedgerRole.loanInterest`.
  final bool isLoanInterest;

  /// Whether [categoryId] was auto-assigned by ML/rules prediction.
  final bool categoryIsAuto;

  /// Money in from a payee whose money has meant different things, waiting
  /// for the person to say what it was.
  final bool needsPurpose;

  /// The other half of an own-account transfer.
  final int? transferPairId;

  /// The other half of a pair stored before the app kept what proves a
  /// pair, still an unanswered guess (audit C1): the link is kept, and
  /// "Was this a move between your accounts?" still asked, but until the
  /// person says Yes this entry is an ordinary transaction to every
  /// figure, so [transferPairId] is null.
  final int? guessedPairId;

  /// The other account of an own transfer the person named, while (and
  /// after) it waits for its other side.
  final int? transferAccountId;

  /// Where it came from: a message, a statement or typed in.
  final TransactionSource source;

  /// The payee's display name, when the payee is named.
  final String? payeeName;

  /// The payee's leak type; a category override does not change it.
  final LeakType leakType;

  /// Whether it is filed in a leakage category (Begging): the person's
  /// standing choice that such spending is confirmed leakage (12 §8).
  final bool inLeakageCategory;

  /// Tags the user put on this transaction.
  final Set<int> tagIds;

  /// The other party's name as the message printed it, or as typed for a
  /// manual entry.
  final String? counterpartyName;

  /// The other party's normalised identifier (see `PayeeIdentifier`), which
  /// naming a payee links to.
  final PayeeIdentifierKind? counterpartyKind;
  final String? counterpartyValue;

  /// What was bought or a note, when known.
  final String? note;

  /// The amount and currency the money actually moved in, when the entry
  /// was converted into the base currency.
  final int? originalAmountMinor;
  final String? originalCurrency;

  /// On the money in of an own transfer across currencies, read with both
  /// sides in one currency at real rates of their days: what the exchange
  /// cost, the money out less this money in. It counts with fees, on the
  /// day the money arrived; negative when more came in than the money out
  /// was worth, which lowers fees. Null otherwise, also when either side
  /// has no rate for its day or only an approximate one.
  final int? exchangeCostMinor;

  /// The rate the person got (`transactions.fx_rate_micros`): one
  /// [gotRateCurrency] bought this many millionths of this entry's
  /// currency. Null when none was kept.
  final int? gotRateMicros;

  /// The same rate kept exactly (Phase 1, FX-1), when it was; conversions
  /// use it in place of [gotRateMicros].
  final ExactRate? gotRateExact;
  final String? gotRateCurrency;

  /// The space on the other side of money between spaces (decision 0027):
  /// for a switched payment, a side of Pay yourself, or a purchase with
  /// another space's money.
  final String? linkedSpaceId;

  /// For a balance record (what a payment switched to another space leaves
  /// where its account lives), the Held for account it posts against. A
  /// balance record is never a transaction: only the journal and balances
  /// read it, with [id] the record's id made negative so it never meets a
  /// transaction's.
  final int? heldForAccountId;

  /// For a balance record, the id its payment had as a transaction, which
  /// keeps its place among entries at the same time.
  final int? placeId;

  /// The money lent to a friend or relative this entry is: money out that
  /// made the loan, or money in that pays it back. It is then neither
  /// spending nor income ([LedgerRole.lending]).
  final int? lentLoanId;

  /// Whether this is money out paying back a family or friend loan in
  /// Lent and borrowed ("Paid back a loan"): not a bank, SACCO or app
  /// loan, so Plan leaves it out of debt payments.
  final bool repaysFamilyLoan;

  /// Whether this is linked to a debt in Debts as a repayment: the debt
  /// comes down by it, so it is never spending as well.
  final bool repaysDebt;

  /// Whether this is money in that made a debt in Debts, such as a loan
  /// from a relative filed as borrowed: the debt holds what is owed on it.
  final bool borrowedForDebt;

  /// Whether this is a payment and the reversal that took it back, tied by
  /// the code the reversal names, or that reversal: together they changed
  /// nothing, so neither is income, spending, money in or waiting to be
  /// named ([LedgerRole.correction]).
  final bool reversedPair;

  /// Whether this is a reversal that names a payment the ledger does not
  /// hold (A10): money back for something never counted, so it waits to be
  /// named rather than taking spending below what was spent.
  final bool unpairedReversal;

  /// For a customer's payment in a business's books, what of it took off
  /// what that customer owed; anything beyond it is income, as People shows
  /// it. Null when no customer is named on it.
  final int? customerPaidMinor;

  /// For money in linked to a loan the person lent, what of it paid the
  /// loan off, as Lent and borrowed counts it; anything beyond it waits to
  /// be named. Null when all of it did, or it is no such money.
  final int? lentRepaidMinor;

  /// For a payment into a SACCO, the part of it that repaid the SACCO's
  /// loan: it left the SACCO again, so it is not saved
  /// (`savedByTransferOf`). Null for any other entry.
  final int? loanPartMinor;

  /// For a loan repayment, the part of it that paid interest (audit
  /// PF-02): spending, not a payment off the loan (see `interestOf`). Null
  /// when nobody said, which reads as all principal.
  final int? interestPartMinor;

  /// For a loan repayment read for totals by category, what of its
  /// interest part paid interest the lender had added to the loan earlier
  /// (decision D-40, `clearAddedInterest`): it came off what is owed and
  /// is interest paid, never a second cost (see `clearedInterestOf`). Null
  /// when it cleared none, or nobody worked it out: a repayment read whole
  /// counts its interest part as the journal posts it.
  final int? clearsAddedInterestMinor;

  /// Whether the entry is in the Personal space (audit PF-09, LG-11): read
  /// from the space its database holds (`AppDatabase.spaceKind`), never
  /// stored per row, since every row of a space's database is that space's.
  /// Money from people that nobody put in a category is then not income
  /// until it is. False for entries built outside a space's database.
  final bool inPersonalSpace;

  /// Whether the person hid it from totals (decision 0036): it moves its
  /// account as its message says, and counts in no total
  /// ([LedgerRole.leftOut]).
  final bool hiddenFromTotals;

  /// For one part of a split payment (see `splitIntoParts`), the whole
  /// payment's amount; null for an entry that is not a part.
  final int? splitWholeMinor;

  /// Which part of its split payment this is, from 0.
  final int? splitIndex;

  /// For a part of a split payment that belongs to another space, the
  /// Held for account where the payment's account lives: the part is
  /// money between spaces here ([LedgerRole.betweenSpaces]) and counts in
  /// that space, where it is a payment of its own.
  final int? awayHeldForAccountId;

  /// For a split payment read whole, its parts (see `splitIntoParts`): the
  /// journal posts one line per part. Null for any other entry.
  final List<LedgerEntry>? splitParts;

  /// Whether this is one part of a split payment.
  bool get isSplitPart => splitWholeMinor != null;

  /// Where this entry stands among entries at the same time.
  int get order => placeId ?? id;

  /// Whether this is a balance record (see [heldForAccountId]).
  bool get isBalanceRecord => heldForAccountId != null;

  /// The balance record's own id, for a balance record.
  int? get balanceRecordId => isBalanceRecord ? -id : null;

  /// Whether this is the interest part of a loan payment recorded by hand
  /// (see [handInterestEntryId]): spending under Loan interest on no
  /// account, read only where totals are worked out.
  bool get isHandPaymentInterest =>
      id <= -handInterestIdBase && id > -interestAdjustmentIdBase;

  /// The hand payment's own id, for hand payment interest.
  int? get handPaymentId =>
      isHandPaymentInterest ? -id - handInterestIdBase : null;

  /// Whether this is a bill marked paid with no transaction found for it
  /// (see [outsidePaymentEntryId]): spending paid from outside the app, on
  /// no account, read only where totals are worked out.
  bool get isOutsidePayment =>
      id <= -outsidePaymentIdBase && id > -handInterestIdBase;

  /// The plan payment's own id, for a bill paid outside the app.
  int? get outsidePaymentId =>
      isOutsidePayment ? -id - outsidePaymentIdBase : null;

  /// Whether this is a loan's dated interest adjustment (see
  /// [interestAdjustmentEntryId]): interest the lender added that raised
  /// what is owed, spending under Loan interest on no account.
  bool get isInterestAdjustment =>
      id <= -interestAdjustmentIdBase && id > -enquiryIdBase;

  /// Whether it stands for a kept balance enquiry (L-4).
  bool get isEnquiry => id <= -enquiryIdBase;

  /// The kept balance enquiry's own id, for [isEnquiry].
  int? get enquiryObservationId => isEnquiry ? -id - enquiryIdBase : null;

  /// The adjustment's own id, for a loan interest adjustment.
  int? get interestAdjustmentId =>
      isInterestAdjustment ? -id - interestAdjustmentIdBase : null;

  /// Whether this is a cost on no account ([isHandPaymentInterest] or
  /// [isInterestAdjustment]): read only where totals are worked out, never
  /// listed and never moving a balance.
  bool get isOffAccount => id <= -handInterestIdBase;

  bool get isInflow => direction == TransactionDirection.inflow;

  bool get isOutflow => direction == TransactionDirection.outflow;

  /// The calendar day this entry belongs to, in the user's active timezone.
  CalendarDate get date => CalendarDate.of(occurredAt);

  /// Amount with sign: positive in, negative out.
  int get signedMinor => isInflow ? amountMinor : -amountMinor;

  /// Whether this is a balance correction rather than money that moved.
  bool get isCorrection => kind == TransactionKind.correction;

  LedgerEntry copyWith({
    int? transferPairId,
    int? accountId,
    int? exchangeCostMinor,
    bool? hiddenFromTotals,
  }) => _with(
    transferPairId: transferPairId ?? this.transferPairId,
    accountId: accountId ?? this.accountId,
    exchangeCostMinor: exchangeCostMinor ?? this.exchangeCostMinor,
    hiddenFromTotals: hiddenFromTotals ?? this.hiddenFromTotals,
  );

  /// This own transfer as plain money out or in, for a view of some
  /// accounts that leaves out the account at the other end: it reads as
  /// spending going out and income coming in.
  LedgerEntry asMoneyOutOrIn() => _with(
    kind: TransactionKind.bank,
    transferPairId: null,
    transferAccountId: null,
    categoryType:
        categoryType == CategoryType.transfer ||
            categoryType == CategoryType.savings
        ? null
        : categoryType,
  );

  /// Part [index] of this split payment, of [wholeMinor] in all, with its
  /// own amount and category. Only the [last] part keeps the balances the
  /// message reported after the payment, so a balance read part by part
  /// checks against them once the whole payment has moved.
  LedgerEntry asPart({
    required int amountMinor,
    required int feeMinor,
    required int wholeMinor,
    required int index,
    required int? categoryId,
    required int? subcategoryId,
    required CategoryType? categoryType,
    required bool isDailySpending,
    required String? note,
    required bool last,
    bool isLoanInterest = false,
    int? awayHeldForAccountId,
  }) => _with(
    amountMinor: amountMinor,
    balanceAfterMinor: last ? balanceAfterMinor : null,
    claimedBalanceMinor: last ? claimedBalanceMinor : null,
    owedAfterMinor: last ? owedAfterMinor : null,
    feeMinor: feeMinor,
    categoryId: categoryId,
    subcategoryId: subcategoryId,
    categoryType: categoryType,
    isDailySpending: isDailySpending,
    isLoanInterest: isLoanInterest,
    categoryIsAuto: false,
    note: note,
    splitWholeMinor: wholeMinor,
    splitIndex: index,
    awayHeldForAccountId: awayHeldForAccountId,
    splitParts: null,
  );

  /// This loan repayment read as its two parts for totals by category
  /// (audit PF-02): what went off the loan, in its own category, and the
  /// interest under [interestCategoryId], an expense. One part, itself,
  /// when it has no interest part.
  ///
  /// What of the interest [cleared] interest the lender had added earlier
  /// (D-40) went off the loan too, so it stays with the first part, marked
  /// as interest paid ([clearsAddedInterestMinor]); only the rest of the
  /// interest is the expense.
  List<LedgerEntry> asLoanParts({
    required int interest,
    required int? interestCategoryId,
    int cleared = 0,
  }) {
    if (interest <= 0 || isSplitPart) return [this];
    final paidAdded = cleared <= 0
        ? 0
        : cleared > interest
        ? interest
        : cleared;
    final principal = amountMinor - interest + paidAdded;
    final cost = interest - paidAdded;
    return [
      if (principal > 0)
        _with(
          amountMinor: principal,
          splitWholeMinor: amountMinor,
          splitIndex: 0,
          interestPartMinor: paidAdded > 0 ? paidAdded : null,
          clearsAddedInterestMinor: paidAdded > 0 ? paidAdded : null,
          // The last part keeps the balances the message reported.
          balanceAfterMinor: cost > 0 ? null : balanceAfterMinor,
          claimedBalanceMinor: cost > 0 ? null : claimedBalanceMinor,
          owedAfterMinor: cost > 0 ? null : owedAfterMinor,
          splitParts: null,
        ),
      if (cost > 0)
        _with(
          amountMinor: cost,
          feeMinor: principal > 0 ? 0 : feeMinor,
          splitWholeMinor: amountMinor,
          splitIndex: 1,
          categoryId: interestCategoryId,
          subcategoryId: null,
          categoryType: CategoryType.expense,
          isDailySpending: false,
          isLoanInterest: false,
          categoryIsAuto: false,
          interestPartMinor: cost,
          clearsAddedInterestMinor: null,
          splitParts: null,
        ),
    ];
  }

  /// This split payment, read whole, with its [parts] for the journal.
  LedgerEntry withSplitParts(List<LedgerEntry> parts) =>
      _with(splitParts: parts);

  LedgerEntry _with({
    int? amountMinor,
    int? feeMinor,
    TransactionKind? kind,
    Object? accountId = _keep,
    Object? transferPairId = _keep,
    Object? transferAccountId = _keep,
    Object? exchangeCostMinor = _keep,
    Object? categoryId = _keep,
    Object? subcategoryId = _keep,
    Object? categoryType = _keep,
    Object? note = _keep,
    Object? balanceAfterMinor = _keep,
    Object? claimedBalanceMinor = _keep,
    Object? owedAfterMinor = _keep,
    bool? isDailySpending,
    bool? isLoanInterest,
    bool? categoryIsAuto,
    bool? hiddenFromTotals,
    int? splitWholeMinor,
    int? splitIndex,
    Object? awayHeldForAccountId = _keep,
    Object? splitParts = _keep,
    Object? interestPartMinor = _keep,
    Object? clearsAddedInterestMinor = _keep,
  }) {
    T keep<T>(Object? given, T own) =>
        identical(given, _keep) ? own : given as T;
    return LedgerEntry(
      id: id,
      accountId: keep(accountId, this.accountId),
      occurredAt: occurredAt,
      amountMinor: amountMinor ?? this.amountMinor,
      direction: direction,
      kind: kind ?? this.kind,
      currency: currency,
      feeMinor: feeMinor ?? this.feeMinor,
      payeeId: payeeId,
      categoryId: keep(categoryId, this.categoryId),
      subcategoryId: keep(subcategoryId, this.subcategoryId),
      categoryType: keep(categoryType, this.categoryType),
      isDailySpending: isDailySpending ?? this.isDailySpending,
      isLoanInterest: isLoanInterest ?? this.isLoanInterest,
      categoryIsAuto: categoryIsAuto ?? this.categoryIsAuto,
      needsPurpose: needsPurpose,
      transferPairId: keep(transferPairId, this.transferPairId),
      guessedPairId: guessedPairId,
      transferAccountId: keep(transferAccountId, this.transferAccountId),
      source: source,
      payeeName: payeeName,
      leakType: leakType,
      inLeakageCategory: inLeakageCategory,
      tagIds: tagIds,
      counterpartyName: counterpartyName,
      counterpartyKind: counterpartyKind,
      counterpartyValue: counterpartyValue,
      note: keep(note, this.note),
      balanceAfterMinor: keep(balanceAfterMinor, this.balanceAfterMinor),
      claimedBalanceMinor: keep(claimedBalanceMinor, this.claimedBalanceMinor),
      receiptNo: receiptNo,
      availableBalanceMinor: availableBalanceMinor,
      owedAfterMinor: keep(owedAfterMinor, this.owedAfterMinor),
      owedDueAt: owedDueAt,
      originalAmountMinor: originalAmountMinor,
      originalCurrency: originalCurrency,
      exchangeCostMinor: keep(exchangeCostMinor, this.exchangeCostMinor),
      gotRateMicros: gotRateMicros,
      gotRateExact: gotRateExact,
      gotRateCurrency: gotRateCurrency,
      linkedSpaceId: linkedSpaceId,
      heldForAccountId: heldForAccountId,
      placeId: placeId,
      lentLoanId: lentLoanId,
      repaysFamilyLoan: repaysFamilyLoan,
      repaysDebt: repaysDebt,
      borrowedForDebt: borrowedForDebt,
      reversedPair: reversedPair,
      unpairedReversal: unpairedReversal,
      customerPaidMinor: customerPaidMinor,
      lentRepaidMinor: lentRepaidMinor,
      loanPartMinor: loanPartMinor,
      interestPartMinor: keep(interestPartMinor, this.interestPartMinor),
      clearsAddedInterestMinor: keep(
        clearsAddedInterestMinor,
        this.clearsAddedInterestMinor,
      ),
      inPersonalSpace: inPersonalSpace,
      hiddenFromTotals: hiddenFromTotals ?? this.hiddenFromTotals,
      splitWholeMinor: splitWholeMinor ?? this.splitWholeMinor,
      splitIndex: splitIndex ?? this.splitIndex,
      awayHeldForAccountId: keep(
        awayHeldForAccountId,
        this.awayHeldForAccountId,
      ),
      splitParts: keep(splitParts, this.splitParts),
    );
  }

  @override
  String toString() =>
      'LedgerEntry($id, ${kind.name} ${direction.name} $amountMinor $currency)';
}

const Object _keep = Object();
