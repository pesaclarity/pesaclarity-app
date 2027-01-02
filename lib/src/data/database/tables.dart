import 'package:drift/drift.dart';

import '../../domain/books/books.dart';
import '../../domain/enums.dart';
import '../../domain/people/reminder_text.dart';

// Money columns are integer minor units (cents) and end in `Minor`.
// Enums are stored by name so reordering them never corrupts data.

@TableIndex(name: 'accounts_institution', columns: {#institutionId})
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get type => textEnum<AccountType>()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();

  /// What it held at [openingDate]. Null when nobody knows (see
  /// [openingBalanceSource]), never 0 for unknown: a bank account made
  /// from its first message opens null. Accounts the app or the person
  /// open otherwise start at 0.
  IntColumn get openingBalanceMinor =>
      integer().nullable().withDefault(const Constant(0))();

  /// Where the opening balance came from; null for accounts made before
  /// it was kept and for ones the app opens itself, such as M-Pesa and
  /// Cash in hand, whose balance their messages or the person give.
  TextColumn get openingBalanceSource => textEnum<BalanceSource>().nullable()();
  DateTimeColumn get openingDate => dateTime()();

  /// The institution whose messages feed this account, such as `mpesa`.
  /// Null for accounts added by hand.
  TextColumn get institutionId => text().nullable()();

  /// The account number its messages print, usually masked with a few
  /// digits at each end (`0170*****4321`). Tells two accounts at the same
  /// institution apart; null until a message shows one.
  TextColumn get reference => text().withLength(max: 40).nullable()();

  /// The savings product this account is, by its id in the app's list of
  /// savings products, such as `chumz`. The app keeps such an account
  /// itself, from the payments into it (see [SavingsPockets]). Null for
  /// every other account.
  TextColumn get product => text().withLength(min: 1, max: 40).nullable()();

  /// For a member of the M-Pesa family of accounts (decision 0026), such as
  /// M-Shwari, Ziidi or Pochi la Biashara: the M-Pesa wallet it belongs
  /// to, so two lines keep two families. Null for every other account.
  IntColumn get familyOf => integer().nullable()();

  /// For an account kept for money between spaces (decision 0027, see
  /// `AccountType.isBetweenSpaces`): the other space's id.
  TextColumn get linkedSpaceId => text().nullable()();

  /// For an account kept for money between spaces: the real account the
  /// money is on, by its id in the space where that account lives. In
  /// Personal, "Held for Vegetable stall" names Personal's own M-Pesa; in
  /// the business, "On your M-Pesa" names Personal's M-Pesa. Null for a
  /// purchase paid by another space.
  IntColumn get linkedAccountId => integer().nullable()();

  /// Its stable id in a shared space (decision 0031): a UUID, the same on
  /// every member's phone. Given to every row, shared or not.
  TextColumn get shareUid => text().nullable()();

  /// Left out of account lists (My accounts shows it under Hidden
  /// accounts). It still counts in totals and keeps its history.
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();

  /// Whether it counts in On hand and Safe to spend, as the person set it;
  /// null follows its type (savings accounts do not).
  BoolColumn get countsOnHand => boolean().nullable()();
}

/// A SACCO account's own details: one account holds its deposits and
/// shares (saved) and, through [loanDebtId], its loan (owed).
@DataClassName('SaccoDetailsRow')
class SaccoDetails extends Table {
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();

  /// Its M-Pesa paybill, digits only. Payments to it, or to the SACCO's
  /// name, are moves to the SACCO.
  TextColumn get paybill => text().withLength(max: 20).nullable()();

  /// Shares: counted in the account's balance and in Saved, but they
  /// cannot be withdrawn. Deposits are the balance less these.
  IntColumn get sharesMinor => integer().withDefault(const Constant(0))();
  IntColumn get contributionMinor => integer().nullable()();

  /// "You can borrow up to" this many tenths of deposits; null hides it.
  IntColumn get borrowTimesTenths => integer().nullable()();

  IntColumn get loanDebtId => integer().nullable().references(
    Debts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The loan is taken off by check-off from salary, on [checkOffDay].
  BoolColumn get checkOff => boolean().withDefault(const Constant(false))();
  IntColumn get checkOffDay => integer().nullable()();

  /// Check-offs are taken from paydays after this instant.
  DateTimeColumn get checkOffFrom => dateTime().nullable()();

  /// When [sharesMinor] was last set from the SACCO's own figure; null
  /// means when the account opened. Payments in since then may already be
  /// inside a new shares figure (added in version 96).
  DateTimeColumn get sharesSetAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {accountId};
}

@TableIndex(name: 'categories_key', columns: {#key}, unique: true)
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Stable key of a seeded category, shared with the categoriser's labels.
  /// Null for categories the user made.
  TextColumn get key => text().nullable()();
  TextColumn get name => text().withLength(min: 1, max: 60).unique()();
  TextColumn get type => textEnum<CategoryType>()();

  /// Counts towards the day-to-day budget behind safe-to-spend.
  BoolColumn get isDailySpending =>
      boolean().withDefault(const Constant(false))();

  /// Its stable id in a shared space (decision 0031): a UUID, the same on
  /// every member's phone. Given to every row, shared or not.
  TextColumn get shareUid => text().nullable()();

  /// The category this is a subcategory of, such as Transport for Uber.
  /// One level only: a parent never has a parent of its own. A
  /// subcategory takes its parent's type and day-to-day setting, and its
  /// money adds up into the parent everywhere totals are shown.
  IntColumn get parentId => integer().nullable().references(Categories, #id)();

  /// Version 81 (doc 15 §D.2.3): what kind of income this category holds,
  /// for TOT eligibility: `professional`, `rent`, `goods` or `other`. Null
  /// until the person answers; never defaulted.
  TextColumn get incomeClass => text().nullable().check(
    // ignore: recursive_getters
    incomeClass.isIn(const ['professional', 'rent', 'goods', 'other']),
  )();

  /// Version 91 (SC-1): when the person archived it; null while in use.
  /// Archived categories keep their records and history; they are not
  /// offered for new records.
  DateTimeColumn get archivedAt => dateTime().nullable()();

  /// Version 91 (SC-2): the person's order among its siblings; null sorts
  /// by name after those with a place.
  IntColumn get position => integer().nullable()();

  /// Version 91 (SC-3): an accounting or feature category (savings, debt,
  /// tax, own transfer, fees, business flows) that cannot be deleted,
  /// merged away or retyped. Backfilled for keyed system seeds.
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
}

/// Version 92 (SC-5): one category merged into another, kept so it can be
/// undone. Modelled on [PayeeMerges].
class CategoryMerges extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The category that went away; its row is archived, not deleted.
  IntColumn get fromId => integer()();
  IntColumn get intoId => integer().references(Categories, #id)();
  TextColumn get fromName => text()();
  DateTimeColumn get mergedAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();
}

/// What a [CategoryMerges] row moved: each record re-pointed from the
/// merged category, so an undo moves exactly those back.
class CategoryMergeMoves extends Table {
  IntColumn get mergeId =>
      integer().references(CategoryMerges, #id, onDelete: KeyAction.cascade)();

  /// The table the row is in, such as `transactions`.
  TextColumn get tableName_ => text().named('table_name')();
  IntColumn get rowId => integer()();

  @override
  Set<Column> get primaryKey => {mergeId, tableName_, rowId};
}

/// Version 92 (SC-6): how essential spending is: basic, secondary or luxury,
/// for a category, payee, transaction or one part of a transaction. An
/// analytical label only: never posts to the journal or changes a balance.
@DataClassName('SpendingPriorityRow')
class SpendingPriorities extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get targetKind => text()();
  IntColumn get targetId => integer()();
  IntColumn get partPosition => integer().nullable()();
  TextColumn get priority => text()();

  /// From when it applies; null for all time.
  DateTimeColumn get effectiveFrom => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get shareUid => text().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {targetKind, targetId, partPosition},
  ];

  @override
  List<String> get customConstraints => [
    "CHECK (target_kind IN ('category', 'payee', 'transaction', 'part'))",
    "CHECK (priority IN ('basic', 'secondary', 'luxury'))",
  ];
}

/// Version 92 (SC-7): a leakage assessment of one component of one
/// transaction (12-leakage-rules.md). Analytical only: never posts to the
/// journal or changes a balance.
@DataClassName('LeakageAssessmentRow')
class LeakageAssessments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  TextColumn get component => text()();
  IntColumn get partPosition => integer().nullable()();
  IntColumn get amountMinor => integer()();
  TextColumn get state => text()();

  /// The rules that raised it, comma separated, such as `R1,R4`.
  TextColumn get rules => text()();
  TextColumn get evidenceHash => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get shareUid => text().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {transactionId, component, partPosition},
  ];

  @override
  List<String> get customConstraints => [
    "CHECK (component IN ('whole', 'fee', 'interest', 'fuliza_charge', "
        "'exchange_cost', 'part'))",
    'CHECK (amount_minor > 0)',
    "CHECK (state IN ('potential', 'confirmed', 'dismissed'))",
  ];
}

/// Every change of a [LeakageAssessments] row's state: who, when, why.
@DataClassName('LeakageEventRow')
class LeakageEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get assessmentId => integer().references(
    LeakageAssessments,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get fromState => text().nullable()();
  TextColumn get toState => text()();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get at => dateTime()();
  TextColumn get by => text()();
}

/// Version 92 (SC-9): a plan line's amount changed, append-only, so a
/// month's original budget can be shown beside the revised one.
class BudgetRevisions extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `item` (budget_items), `recurring` or `bill_part`.
  TextColumn get itemKind => text()();
  IntColumn get itemId => integer()();

  /// The month (`yyyymm`) the line is for; null for a recurring line.
  IntColumn get month => integer().nullable()();
  IntColumn get categoryId => integer().nullable()();
  IntColumn get previousMinor => integer()();
  IntColumn get amountMinor => integer()();
  DateTimeColumn get revisedAt => dateTime()();
  TextColumn get reason => text().nullable()();

  @override
  List<String> get customConstraints => [
    "CHECK (item_kind IN ('item', 'recurring', 'bill_part'))",
  ];
}

class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 40).unique()();
}

class Payees extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get displayName => text().withLength(min: 1, max: 80)();
  IntColumn get defaultCategoryId =>
      integer().nullable().references(Categories, #id)();
  TextColumn get leakType =>
      textEnum<LeakType>().withDefault(Constant(LeakType.none.name))();

  /// Their money has meant different things, so money from them asks
  /// "What was this?" instead of taking [defaultCategoryId].
  BoolColumn get askPurpose => boolean().withDefault(const Constant(false))();
}

/// Raw identifiers that resolve to a payee, normalised by `PayeeIdentifier`.
/// Phone numbers are stored masked.
@DataClassName('PayeeIdentifierRow')
class PayeeIdentifiers extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get payeeId =>
      integer().references(Payees, #id, onDelete: KeyAction.cascade)();
  TextColumn get kind => textEnum<PayeeIdentifierKind>()();
  TextColumn get value => text()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {kind, value},
  ];
}

/// Two payees the person said are one person ("Same person?"): [payeeId]
/// took in another payee, kept here as it was, or a number no payee
/// named. Splitting them puts back what it had (`PayeeMergesRepository`).
@DataClassName('PayeeMergeRow')
class PayeeMerges extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The payee both are now.
  IntColumn get payeeId =>
      integer().references(Payees, #id, onDelete: KeyAction.cascade)();

  /// The payee that joined it, whose row comes back with this id on a
  /// split. Null when what joined was a number no payee named.
  IntColumn get formerPayeeId => integer().nullable()();

  /// The payee's name, or the one the number's messages printed.
  TextColumn get formerName => text()();

  /// The category it had: the payee's own, or the one the person chose for
  /// the number. Not a reference: one removed since is left out on a split.
  IntColumn get formerCategoryId => integer().nullable()();
  TextColumn get formerLeakType => textEnum<LeakType>().nullable()();
  BoolColumn get formerAskPurpose =>
      boolean().withDefault(const Constant(false))();

  /// [payeeId]'s category before, and the one the merge gave it: a split
  /// puts it back unless the person has changed it since.
  IntColumn get categoryBefore => integer().nullable()();
  IntColumn get categoryAfter => integer().nullable()();
  DateTimeColumn get mergedAt => dateTime()();
}

/// What one merge moved to the payee that stayed ([PayeeMergeMoveKind]), by
/// row id, so a split moves exactly that back.
@DataClassName('PayeeMergeMoveRow')
class PayeeMergeMoves extends Table {
  IntColumn get mergeId =>
      integer().references(PayeeMerges, #id, onDelete: KeyAction.cascade)();
  TextColumn get kind => textEnum<PayeeMergeMoveKind>()();
  IntColumn get rowId => integer()();

  @override
  Set<Column> get primaryKey => {mergeId, kind, rowId};
}

/// Two numbers the person said are not one person ("Someone else"), so
/// they are not asked about again. Each is `kind:value`; [a] sorts first.
@DataClassName('PayeesApartRow')
class PayeesApart extends Table {
  TextColumn get a => text()();
  TextColumn get b => text()();
  DateTimeColumn get saidAt => dateTime()();

  @override
  Set<Column> get primaryKey => {a, b};
}

@DataClassName('DebtRecord')
class Debts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get lender => text().withLength(min: 1, max: 80)();
  TextColumn get type => textEnum<DebtType>()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();
  IntColumn get startingBalanceMinor => integer()();

  /// Annual interest rate in basis points (1,250 = 12.5%). Null for no interest.
  IntColumn get annualRateBasisPoints => integer().nullable()();
  IntColumn get minimumPaymentMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get plannedPaymentMinor => integer().nullable()();

  /// How the rate is charged; null for reducing balance, as for every
  /// loan kept before it was asked.
  TextColumn get interestMethod => textEnum<InterestMethod>().nullable()();

  /// False for family and friend loans, which get no interest maths.
  BoolColumn get isFormal => boolean().withDefault(const Constant(true))();

  /// A balance the user confirmed, such as from a lender statement, and
  /// when. Repayments after [balanceAsOf] come off it; without it they come
  /// off the starting balance.
  IntColumn get balanceMinor => integer().nullable()();
  DateTimeColumn get balanceAsOf => dateTime().nullable()();

  /// The payee repayments go to, for suggesting which debt a payment repays.
  IntColumn get payeeId => integer().nullable().references(Payees, #id)();

  /// Version 108 (Phase 1, NW-2/NW-3): the account this debt is owed on,
  /// when it is that account's own borrowing: an overdraft on its bank
  /// account, or Fuliza on its M-Pesa account. The account's balance
  /// already counts it, so it is counted once, by this link, never by
  /// matching amounts. Null for every other debt.
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// Position in the user's own payoff order; null when not placed.
  IntColumn get customOrder => integer().nullable()();

  /// When the next instalment is due, as `yyyymmdd`: from the lender's
  /// latest repayment message, or typed by the person. Null when not known.
  IntColumn get nextDueDay => integer().nullable()();

  /// When [nextDueDay] was set: the message's time, or when the person typed
  /// it. An older message does not replace it.
  DateTimeColumn get nextDueSetAt => dateTime().nullable()();

  /// The repayment whose message gave [nextDueDay]; null when typed.
  IntColumn get nextDueTransactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// Instalments agreed on a family or friend loan.
@DataClassName('DebtInstalmentRecord')
class DebtInstalments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get debtId =>
      integer().references(Debts, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get dueDate => dateTime()();
  IntColumn get amountMinor => integer()();
}

@TableIndex(
  name: 'goals_saved_in_pocket',
  columns: {#savedInPocketId},
  unique: true,
)
class Goals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  IntColumn get targetMinor => integer()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();
  DateTimeColumn get targetDate => dateTime().nullable()();
  IntColumn get priority => integer().withDefault(const Constant(0))();
  TextColumn get status =>
      textEnum<GoalStatus>().withDefault(Constant(GoalStatus.active.name))();

  /// What has been put aside so far, as the user last recorded it.
  IntColumn get savedMinor => integer().withDefault(const Constant(0))();

  /// The savings pocket the goal's money is kept in. What is saved is then
  /// what that pocket holds, not [savedMinor]. A pocket backs one goal.
  IntColumn get savedInPocketId => integer().nullable().references(
    SavingsPockets,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// One part of a savings account the app keeps (an [Accounts] row with a
/// `product`): the money paid in under one paybill account code, which the
/// savings app shows as one goal. An account with no codes has one pocket
/// with an empty [code].
@DataClassName('SavingsPocketRow')
class SavingsPockets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();

  /// The account code payments carry, such as `CH12345`; empty for money
  /// that carries none.
  TextColumn get code => text().withLength(max: 40)();
  TextColumn get name => text().withLength(min: 1, max: 80)();

  /// The start of the day the savings app unlocks it; null when it is open.
  DateTimeColumn get lockedUntil => dateTime().nullable()();

  /// The person said this code is not theirs: payments to it stay as they
  /// were counted and it holds nothing.
  BoolColumn get ignored => boolean().withDefault(const Constant(false))();

  @override
  List<Set<Column>> get uniqueKeys => [
    {accountId, code},
  ];
}

/// The transactions on a savings account that the app keeps or the person
/// typed there, and the pocket each belongs to.
@DataClassName('SavingsEntryRow')
@TableIndex(name: 'savings_entries_pocket', columns: {#pocketId})
class SavingsEntries extends Table {
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();

  /// Null while money in or out is in no pocket yet, and for interest and
  /// corrections, which cover every pocket updated at their time.
  IntColumn get pocketId => integer().nullable().references(
    SavingsPockets,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get kind => textEnum<SavingsEntryKind>()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

/// A balance the person typed for a pocket, as the savings app showed it.
/// Interest and corrections are worked out from these and the money paid in
/// and taken out, and worked out again whenever those change.
@DataClassName('SavingsReadingRow')
@TableIndex(
  name: 'savings_readings_pocket',
  columns: {#pocketId, #at},
  unique: true,
)
class SavingsReadings extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get pocketId =>
      integer().references(SavingsPockets, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get at => dateTime()();
  IntColumn get balanceMinor => integer()();

  /// Whether what the balance shows beyond the records is interest: true
  /// once the person says so (or a message states interest), false once
  /// they say it is not, and null while nobody has said (version 101,
  /// audits E1, E2, DB-25). Only true makes interest; an unanswered rise is
  /// a change nothing explains, never income. Readings stored before
  /// version 101 keep the value they had. A pocket's first balance, and a
  /// balance read from a message, are never interest whatever this says
  /// (see `settlePocket`).
  BoolColumn get gapIsInterest => boolean().nullable()();

  /// Printed by a message, such as M-Shwari's balance in M-Pesa's message
  /// (decision 0026), rather than typed. It follows its message.
  BoolColumn get fromMessage => boolean().withDefault(const Constant(false))();
}

/// Money the user lent to a friend or relative. Money borrowed from them is
/// a family debt in [Debts].
@DataClassName('LentLoanRecord')
class LentLoans extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get person => text().withLength(min: 1, max: 80)();
  IntColumn get amountMinor => integer()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();
  DateTimeColumn get lentOn => dateTime()();

  /// When they agreed to pay it back; null when no date was agreed.
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get note => text().nullable()();
}

/// Part payments recorded by hand on a family or friend loan: either money
/// lent ([lentLoanId]) or a family debt ([debtId]), never both.
@DataClassName('LoanPaymentRecord')
class LoanPayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get lentLoanId => integer().nullable().references(
    LentLoans,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get debtId => integer().nullable().references(
    Debts,
    #id,
    onDelete: KeyAction.cascade,
  )();
  DateTimeColumn get paidOn => dateTime()();
  IntColumn get amountMinor => integer()();

  /// For a payment on a debt: how much of it paid interest, as on the
  /// loan statement. Only the rest comes off what is owed. Null means all
  /// principal, as payments kept before it was asked.
  IntColumn get interestPartMinor => integer().nullable()();

  /// Version 101 (audits DB-1, DB-2, D9): the transaction that carried this
  /// same payment, once the two are linked. A linked row is the person's
  /// note on that transaction, never a second payment: every reader counts
  /// the transaction and skips the row. Kept to a transaction that exists
  /// and names the same loan by triggers (`integrity_triggers.dart`), and
  /// set back to null when that stops being so.
  IntColumn get transactionId => integer().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK ((lent_loan_id IS NULL) != (debt_id IS NULL))',
  ];
}

@DataClassName('TransactionRecord')
@TableIndex(name: 'transactions_receipt_no', columns: {#receiptNo})
@TableIndex(
  name: 'transactions_account_time',
  columns: {#accountId, #occurredAt},
)
@TableIndex(
  name: 'transactions_counterparty',
  columns: {#counterpartyKind, #counterpartyValue},
)
@TableIndex(
  name: 'transactions_dedupe',
  columns: {#accountId, #dedupeKey},
  unique: true,
)
@TableIndex(name: 'transactions_message', columns: {#messageHash})
// Home, Activity, Plan and Insights read transactions by date alone.
@TableIndex(name: 'transactions_occurred_at', columns: {#occurredAt})
// Version 100: who points at a row as its other side (one only).
@TableIndex(name: 'transactions_transfer_pair', columns: {#transferPairId})
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId => integer().references(Accounts, #id)();
  DateTimeColumn get occurredAt => dateTime()();

  /// Always positive; [direction] says which way it moved.
  IntColumn get amountMinor => integer()();
  TextColumn get direction => textEnum<TransactionDirection>()();

  /// The parser's message type. Null for older rows and manual entries, which
  /// the ledger treats as [TransactionKind.bank].
  TextColumn get kind => textEnum<TransactionKind>().nullable()();
  IntColumn get feeMinor => integer().withDefault(const Constant(0))();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();

  /// The rate the person got for this transaction, in millionths: one
  /// [fxRateCurrency] bought this much of [currency]. Null uses the rates of
  /// the transaction's day.
  IntColumn get fxRateMicros => integer().nullable()();
  TextColumn get fxRateCurrency =>
      text().withLength(min: 3, max: 3).nullable()();

  /// Version 105 (Phase 1, FX-1; decision D-4): the same rate as
  /// [fxRateMicros], exactly, as [fxRateNum] over [fxRateDen], from the two
  /// amounts when both are known (a card payment and the account's debit
  /// for it) or the rate as typed. Read only while [fxRateMicros] still
  /// agrees with it, so a writer that changes the micros alone never meets
  /// a stale ratio. Null on rows kept before 105: they read as before.
  IntColumn get fxRateNum => integer().nullable()();
  IntColumn get fxRateDen => integer().nullable()();

  /// Version 84 (doc 15 §A.6, approved 2026-12-15): this money in KES for
  /// tax, at [taxKesRateMicros] (one unit of [currency] in millionths of
  /// KES), with where the rate came from in [taxKesRateSource]. Null means
  /// "needs rate": never guessed, never backfilled, and apart from
  /// [fxRateMicros], the person's own rate, which it never rewrites.
  IntColumn get taxKesAmountMinor => integer().nullable()();
  IntColumn get taxKesRateMicros => integer().nullable()();
  TextColumn get taxKesRateSource => text().nullable()();
  IntColumn get payeeId => integer().nullable().references(Payees, #id)();

  /// The other party's raw identifier, normalised by `PayeeIdentifier`, so
  /// naming a payee later reaches this transaction too.
  TextColumn get counterpartyKind =>
      textEnum<PayeeIdentifierKind>().nullable()();
  TextColumn get counterpartyValue => text().nullable()();

  /// The other party's name as the message printed it.
  TextColumn get counterpartyName => text().nullable()();
  TextColumn get item => text().nullable()();
  IntColumn get categoryOverrideId =>
      integer().nullable().references(Categories, #id)();

  /// Retiring (D8, DB-43): no goal or figure reads it, and the app no
  /// longer writes it. Kept, and copied back as it was when a deletion is
  /// put back; read only as a mark of the person's hand by the space-leak
  /// repair.
  IntColumn get goalId => integer().nullable().references(Goals, #id)();
  IntColumn get debtId => integer().nullable().references(Debts, #id)();

  /// For a loan repayment, the part of [amountMinor] that paid interest
  /// rather than the loan itself (audit PF-02): an expense, filed under
  /// Loan interest, that never takes off what is owed. Null when nobody
  /// said, which reads as all principal, as every repayment did before.
  IntColumn get interestPartMinor => integer().nullable()();

  /// Money lent to a friend or relative that this transaction is: money out
  /// that made the loan ("I lent this"), or money in that pays it back
  /// ("Paying me back"). Never spending or income. Removing the loan
  /// clears it (`LendingRepository.remove`).
  IntColumn get lentLoanId => integer().nullable()();
  TextColumn get receiptNo => text().nullable()();

  /// The other side's code as this message prints it, when it prints one
  /// besides its own receipt: Airtel Money's "Sender TID", the M-Pesa ref
  /// in a bank's send to a mobile wallet. The other side's message prints
  /// it as its receipt, so the two pair as one own transfer (decision 0030).
  TextColumn get linkedReceiptNo => text().nullable()();

  /// Its stable id in a shared space (decision 0031): a UUID, the same on
  /// every member's phone. Given to every row, shared or not.
  TextColumn get shareUid => text().nullable()();

  /// In a shared space: the member who added it, and who typed it in for
  /// them when that was someone else. Null outside shared spaces.
  TextColumn get addedBy => text().nullable()();
  TextColumn get recordedBy => text().nullable()();
  TextColumn get source => textEnum<TransactionSource>()();

  /// Hash of the source SMS for dedupe; the message text itself is never kept.
  TextColumn get messageHash => text().nullable()();

  /// Hash of a second message about the same money, merged into this one:
  /// a bank's plain debit alert and its transfer confirmation, say. A row
  /// takes at most one such twin without a shared receipt.
  TextColumn get twinMessageHash => text().nullable()();

  /// Receipt, amount and minute (ujumbe's `dedupeKey`), shared with statement
  /// imports so the same transaction is stored once per account.
  TextColumn get dedupeKey => text().nullable()();

  /// The account balance the message reported after this transaction.
  /// Only a parser rule or a statement sets it: it is a checkpoint.
  IntColumn get balanceAfterMinor => integer().nullable()();

  /// The balance of the person's other account that the message printed
  /// besides this one's: M-Shwari's, in M-Pesa's message moving money to
  /// or from it (decision 0026). It sets that account's balance.
  IntColumn get otherBalanceMinor => integer().nullable()();

  /// A balance read by the on-phone reader or typed while checking a
  /// message. Used only when it agrees with the checkpoint before it and
  /// the entries since; otherwise the balance check flags it.
  IntColumn get claimedBalanceMinor => integer().nullable()();

  /// An available balance the message printed ("Avail bal"): what can be
  /// spent, holds and uncleared funds already off. Shown and compared, but
  /// never a checkpoint, so [balanceAfterMinor] stays null for it.
  IntColumn get availableBalanceMinor => integer().nullable()();

  /// What a Fuliza message said is owed in all after it ("Total Fuliza
  /// M-PESA outstanding amount"), and when it is due. A checkpoint on the
  /// Fuliza debt, as a reported balance is on the wallet.
  IntColumn get owedAfterMinor => integer().nullable()();
  DateTimeColumn get owedDueAt => dateTime().nullable()();

  /// The other half of an own-account transfer, which never counts as spending.
  IntColumn get transferPairId =>
      integer().nullable().references(Transactions, #id)();

  /// The person said this moved money to or from this other account of
  /// theirs. Until its other side is paired it waits, counted as an own
  /// transfer, never spending or income.
  IntColumn get transferAccountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The category predicted automatically by the on-device ML model or rules.
  IntColumn get autoCategoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Whether the prediction came from rules, model, or user correction.
  TextColumn get autoCategorySource =>
      textEnum<SuggestionSource>().nullable()();

  /// Prediction confidence score between 0.0 and 1.0.
  RealColumn get autoCategoryConfidence => real().nullable()();

  /// The readers that read this from its message: the engine and pack
  /// versions, such as `0.3.0 mpesa@0.3.1`. Null for rows from before it
  /// was kept, and for rows not read by the bundled readers.
  TextColumn get readBy => text().nullable()();

  /// The link both sides of money between spaces share (decision 0027): a
  /// switched payment and its balance record, the two sides of Pay
  /// yourself, or a purchase with the business's money and its Paid
  /// yourself. Written so that doing it twice changes nothing.
  TextColumn get linkId => text().nullable()();

  /// The space on the other side of [linkId].
  TextColumn get linkedSpaceId => text().nullable()();

  /// The person said this money is not theirs to count (decision 0036),
  /// such as a dinner the office paid back: it stays in its account's
  /// balance and the balance check, as its message says, and leaves every
  /// total. Only a row read from a message or a statement is hidden.
  BoolColumn get hiddenFromTotals =>
      boolean().withDefault(const Constant(false))();

  /// Version 113 (Phase 3, D-22): why this row is in its space. `user`
  /// when the person moved or kept it, `rule` for a rule they made,
  /// `account` for the owner of its account, `line` for its line's space.
  /// A bulk reroute moves only rows not set by the person. Null for rows
  /// from before, whose choices stay in the setting that kept them.
  TextColumn get routeSource => text().nullable().check(
    // ignore: recursive_getters
    routeSource.isIn(const ['rule', 'user', 'account', 'line']),
  )();
}

/// What a payment switched to another space leaves on its account where
/// the account lives (decision 0027, section 2): only what the account's
/// balance needs. It is not a transaction: no list, total, report, search
/// or export reads it. The journal posts it against Held for that space,
/// and balances walk it with the account's transactions, so each reported
/// balance is still checked and the message is never read in again.
@DataClassName('BalanceRecord')
@TableIndex(name: 'balance_records_account', columns: {#accountId})
@TableIndex(name: 'balance_records_link', columns: {#linkId}, unique: true)
class BalanceRecords extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get occurredAt => dateTime()();

  /// Always positive; [direction] says which way it moved.
  IntColumn get amountMinor => integer()();
  TextColumn get direction => textEnum<TransactionDirection>()();
  TextColumn get kind => textEnum<TransactionKind>().nullable()();
  IntColumn get feeMinor => integer().withDefault(const Constant(0))();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();

  /// The M-Pesa code or bank reference.
  TextColumn get receiptNo => text().nullable()();
  TextColumn get dedupeKey => text().nullable()();
  TextColumn get messageHash => text().nullable()();
  TextColumn get twinMessageHash => text().nullable()();

  /// The balance the message printed, a checkpoint as on a transaction.
  IntColumn get balanceAfterMinor => integer().nullable()();
  IntColumn get claimedBalanceMinor => integer().nullable()();

  /// The available balance the message printed, shown only, as on a
  /// transaction.
  IntColumn get availableBalanceMinor => integer().nullable()();
  IntColumn get owedAfterMinor => integer().nullable()();
  DateTimeColumn get owedDueAt => dateTime().nullable()();

  /// The id the payment had as a transaction here, which keeps its place
  /// among payments made at the same minute.
  IntColumn get transactionId => integer().nullable()();

  /// The link shared with the transaction in [spaceId].
  TextColumn get linkId => text()();

  /// The space the payment went to.
  TextColumn get spaceId => text()();
}

/// Transactions typed in by hand that the person deleted (decision 0036),
/// kept for 30 days so Recently deleted can put each back as it was: the
/// row with its id, its tags and its links, as [snapshot] holds them.
@DataClassName('DeletedTransactionRow')
class DeletedTransactions extends Table {
  /// The id it had, and gets back.
  IntColumn get transactionId => integer()();

  /// When the money moved, so clearing a range of records takes these too.
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime()();

  /// What it was and what pointed at it, as JSON.
  TextColumn get snapshot => text()();

  /// Version 110 (Phase 1, S4): who deleted it (`person`, or the app step
  /// that did, such as `balance_check`) and from where (`transaction`,
  /// `balance_check`, `space_clear`). Null for deletions before 110.
  TextColumn get deletedBy => text().nullable()();
  TextColumn get source => text().nullable()();

  /// Version 110: when it was put back. The row stays as history; Recently
  /// deleted lists only those not put back.
  DateTimeColumn get restoredAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

/// Version 99: what was done to a balance correction, and when (audits
/// B7, B9, B11). One row per act, never edited and never let go of, unlike
/// Recently deleted: adding a correction, undoing one, putting one back,
/// and a repair removing a stored copy. [transactionId] has no reference,
/// so the row outlives what it names.
@DataClassName('CorrectionTrailRow')
@TableIndex(name: 'correction_trail_transaction', columns: {#transactionId})
class CorrectionTrail extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId => integer()();
  IntColumn get accountId => integer()();

  /// `set_balance`, `gap_correction`, `fuliza_paid`, `undone`, `restored`,
  /// `repair_removed` or `copy_removed`.
  TextColumn get action => text()();

  /// When the person (or the repair) did it.
  DateTimeColumn get at => dateTime()();

  /// When the money moved, as the transaction says.
  DateTimeColumn get occurredAt => dateTime()();

  /// The reason the person gave, or the repair's own (see `RepairWhy`);
  /// null when none was given. Never made up for the person.
  TextColumn get reason => text().nullable()();

  /// The gap's item it answers: the transaction whose reported balance the
  /// gap is in (as [ReconciliationExceptions.checkpointId]).
  IntColumn get checkpointId => integer().nullable()();

  /// For a repair: the transaction kept in place of the one removed, and
  /// the repair's version.
  IntColumn get keptId => integer().nullable()();
  IntColumn get repairVersion => integer().nullable()();

  /// The transaction as it was, as JSON, when it was removed.
  TextColumn get snapshot => text().nullable()();
}

/// Own-transfer pairs the person unmatched, so pairing never makes them
/// again.
@DataClassName('DeclinedTransferRow')
class DeclinedTransfers extends Table {
  IntColumn get outflowId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get inflowId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {outflowId, inflowId};
}

/// Version 100: how each own-transfer pair was proven (audits C1, C8), by
/// its two sides. Only a code both sides print, a number a side prints or
/// the person makes a pair; a guess from amount and time stays two
/// ordinary transactions. Pairs from before the app kept this are
/// [PairEvidence.legacy]: kept as they were, a guess among them still asked
/// about. A row whose two sides no longer point at each other says
/// nothing.
@DataClassName('TransferEvidenceRow')
class TransferEvidence extends Table {
  IntColumn get outflowId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get inflowId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  TextColumn get evidence => textEnum<PairEvidence>()();
  DateTimeColumn get recordedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {outflowId, inflowId};
}

/// Version 100: what the person deleted, by the identity of the message or
/// statement line behind it (audit A13), so reading messages again, a
/// rescan or another import never brings it back. Kept beyond Recently
/// deleted, and let go of only when the transaction is put back.
@DataClassName('TombstoneRow')
@TableIndex(name: 'tombstones_message', columns: {#messageHash})
@TableIndex(name: 'tombstones_twin', columns: {#twinMessageHash})
@TableIndex(name: 'tombstones_receipt', columns: {#accountId, #receiptNo})
class Tombstones extends Table {
  /// The id it had (see [DeletedTransactions.transactionId]).
  IntColumn get transactionId => integer()();
  IntColumn get accountId => integer()();

  /// The messages behind it, as on the transaction.
  TextColumn get messageHash => text().nullable()();
  TextColumn get twinMessageHash => text().nullable()();

  /// The code it printed, its amount, way and kind: with the account, what
  /// a statement line of the same money also prints.
  ///
  /// Version 110 (Phase 1, D-12): once purged, 30 days after the deletion,
  /// the code is kept only as `h:` and its SHA-256, and the amount, way and
  /// kind are cleared: the message hashes, the account and the day are
  /// enough to stop it coming back.
  TextColumn get receiptNo => text().nullable()();
  IntColumn get amountMinor => integer().nullable()();
  TextColumn get direction => textEnum<TransactionDirection>().nullable()();
  TextColumn get kind => textEnum<TransactionKind>().nullable()();

  /// When the money moved, as the transaction said: a message that prints
  /// no code or time is told apart from the next like it by this. Once
  /// purged, the start of that day only.
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime()();

  /// Version 110: when it was cut down to what stops reimport (D-12).
  DateTimeColumn get purgedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

/// One entry of the space's double-entry journal (decision 0018): one money
/// event, from one source document. Entries are never edited or deleted: a
/// change posts an entry that [reverses] the old one, then a new entry.
@TableIndex(name: 'journal_entries_source', columns: {#sourceKind, #sourceId})
@TableIndex(name: 'journal_entries_reverses', columns: {#reverses})
@TableIndex(name: 'journal_entries_account', columns: {#accountId})
@DataClassName('JournalEntryRow')
class JournalEntries extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// When the money moved. A reversal carries the date of the entry it
  /// reverses, so the two cancel out in every period.
  DateTimeColumn get occurredAt => dateTime()();

  /// What the entry was made from, and its id: a transaction, an account's
  /// opening, or the transaction whose reported balance it follows.
  TextColumn get sourceKind => textEnum<JournalSource>()();
  IntColumn get sourceId => integer()();
  TextColumn get memo => text().nullable()();

  /// Version 81 (doc 15 §A.2.3): why the entry was made, for a correction
  /// or reversal the person asked for. Null for automatic postings.
  TextColumn get reason => text().nullable()();

  /// The entry this one cancels, for a reversal.
  IntColumn get reverses =>
      integer().nullable().references(JournalEntries, #id)();

  /// When the entry was posted.
  DateTimeColumn get recordedAt => dateTime()();

  /// The money account the entry belongs to: its transaction's account, or
  /// the account it opens. Syncing reposts one account at a time by it.
  IntColumn get accountId => integer().nullable()();
}

/// Money accounts whose journal entries may be out of date: database
/// triggers add one whenever its transactions, the account itself, or a
/// payee or category its transactions use changes. Syncing reposts these
/// accounts only, then empties it.
@DataClassName('JournalDirtyRow')
class JournalDirty extends Table {
  IntColumn get accountId => integer()();

  @override
  Set<Column> get primaryKey => {accountId};
}

/// One line of a journal entry. An entry's postings sum to zero in each
/// currency.
@TableIndex(name: 'postings_entry', columns: {#entryId})
@TableIndex(name: 'postings_account', columns: {#account})
class Postings extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get entryId => integer().references(JournalEntries, #id)();

  /// The account, by its key (see `BookAccount.key`), such as `money:3` or
  /// `notYetSorted`.
  TextColumn get account => text()();

  /// Signed: a debit is positive, a credit negative.
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// The rate the person got for the transaction behind it, in millionths,
  /// as on the transaction. Null uses the rates of its day.
  IntColumn get rateMicros => integer().nullable()();

  /// What the line was worth in the functional currency when posted, kept
  /// exactly rather than rebuilt from [rateMicros] (Phase 1, FX-3). Null
  /// for lines posted before version 106, which still read [rateMicros].
  IntColumn get functionalMinor => integer().nullable()();
}

class TransactionTags extends Table {
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get tagId =>
      integer().references(Tags, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {transactionId, tagId};
}

class Recurring extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get frequency => textEnum<RecurrenceFrequency>()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime().nullable()();
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// The debt this bill repays, such as a loan's monthly instalment; null
  /// for any other bill. The bill goes when its debt is deleted.
  IntColumn get debtId => integer().nullable().references(
    Debts,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Version 101: the colour the person gave the bill on Plan's bills
  /// calendar, as a palette key (such as `teal`), never a colour value;
  /// null for the default.
  TextColumn get colour => text().nullable()();
}

/// Subscriptions the person tracks, and suggested ones they marked as
/// one-offs. A payee is tracked at most once.
@DataClassName('SubscriptionRow')
@TableIndex(name: 'subscriptions_payee', columns: {#payeeId}, unique: true)
class Subscriptions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();

  /// The payee whose charges this follows; null for one added by hand.
  IntColumn get payeeId => integer().nullable().references(Payees, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();
  TextColumn get frequency => textEnum<RecurrenceFrequency>()();

  /// When the next charge is expected, as last saved.
  DateTimeColumn get nextDate => dateTime()();
  TextColumn get status => textEnum<SubscriptionStatus>()();
}

/// One-offs and carried-forward arrears for a month (`yyyymm`, e.g. 202611).
class BudgetItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get month => integer()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get kind => textEnum<BudgetItemKind>()();
  BoolColumn get isPaid => boolean().withDefault(const Constant(false))();

  /// Version 112 (Phase 2, SB-16, D-15): the day it was ticked paid, kept
  /// inside its month. Null while not paid, and for one ticked before
  /// version 112, which counts on its month's last day.
  DateTimeColumn get paidOn => dateTime().nullable()();

  /// Its stable id in a shared space (decision 0031): a UUID, the same on
  /// every member's phone. Given to every row, shared or not.
  TextColumn get shareUid => text().nullable()();
}

/// Version 93: money moved from one day-to-day budget to another for one
/// month only (`yyyymm`), so the repeating budgets stay as they were.
/// Append-only: undoing a move stamps [undoneAt] and keeps the row.
class BudgetMoves extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get month => integer()();
  IntColumn get fromCategoryId => integer().references(Categories, #id)();
  IntColumn get toCategoryId => integer().references(Categories, #id)();
  IntColumn get amountMinor => integer()();
  DateTimeColumn get movedAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'CHECK (from_category_id <> to_category_id)',
  ];
}

/// Version 94: a part of a day-to-day budget, a monthly amount for one of
/// its subcategories, from [fromMonth] up to [toMonth] (`yyyymm`, null for
/// no end). Parts only split what the budget already plans: they never add
/// to it. A change from a later month ends the row and starts another, so
/// earlier months keep theirs.
class BudgetParts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get categoryId => integer().references(Categories, #id)();
  IntColumn get amountMinor => integer()();
  IntColumn get fromMonth => integer()();
  IntColumn get toMonth => integer().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'CHECK (to_month IS NULL OR to_month >= from_month)',
  ];
}

/// Version 94: a day-to-day budget put away from [fromMonth] (`yyyymm`) on.
/// Its lines stay as they were and come back on restore, which stamps
/// [restoredAt] and keeps the row.
class BudgetArchives extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get categoryId => integer().references(Categories, #id)();
  IntColumn get fromMonth => integer()();
  DateTimeColumn get archivedAt => dateTime()();
  DateTimeColumn get restoredAt => dateTime().nullable()();
}

/// Version 95: a day-to-day budget shows what was left of it the month
/// before, from [fromMonth] up to [toMonth] (`yyyymm`, null for no end).
/// It is only shown and adds to no plan. Turning it off from a later month
/// ends the row, so earlier months keep theirs.
class BudgetRollovers extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get categoryId => integer().references(Categories, #id)();
  IntColumn get fromMonth => integer()();
  IntColumn get toMonth => integer().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (to_month IS NULL OR to_month >= from_month)',
  ];
}

/// Frozen month-end results per category; a null category is Uncategorised.
class BudgetSnapshots extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get month => integer()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get plannedMinor => integer()();

  /// Version 91 (SC-9): the month's original planned amount before any
  /// revision; null when never revised (or frozen before version 91).
  IntColumn get originalPlannedMinor => integer().nullable()();
  IntColumn get actualMinor => integer()();
  DateTimeColumn get frozenAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {month, categoryId},
  ];
}

/// Imported statements and how they reconciled to the closing balance.
class Imports extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId => integer().references(Accounts, #id)();
  TextColumn get fileHash => text().unique()();
  DateTimeColumn get periodStart => dateTime()();
  DateTimeColumn get periodEnd => dateTime()();
  IntColumn get closingBalanceMinor => integer().nullable()();

  /// Statement closing balance minus the ledger balance; zero when it
  /// reconciles. As at import (DB-39): the statement's own lines, which
  /// gave it, are not kept, so it is not worked out again.
  IntColumn get reconciliationGapMinor => integer().nullable()();
  DateTimeColumn get importedAt => dateTime()();

  /// The institution whose statement this was, such as `mpesa`.
  TextColumn get institutionId => text().nullable()();
  IntColumn get openingBalanceMinor => integer().nullable()();

  /// Transactions read from the statement.
  IntColumn get transactionCount => integer().withDefault(const Constant(0))();

  /// Of [transactionCount], those new to the ledger.
  IntColumn get addedCount => integer().withDefault(const Constant(0))();

  /// Of [transactionCount], those already captured from SMS.
  IntColumn get duplicateCount => integer().withDefault(const Constant(0))();

  /// Table lines that could not be read, plus balances that did not follow.
  IntColumn get unreadCount => integer().withDefault(const Constant(0))();
  TextColumn get result => textEnum<StatementImportResult>().nullable()();
}

/// Installed SMS parser packs from the ujumbe package.
///
/// Retiring (DB-40, doc 20 §6): nothing in the app writes or reads it.
/// It stays, unread, and is kept in the restore path; it may be dropped
/// after two releases with no reads, never before.
class ParserPacks extends Table {
  TextColumn get packId => text()();
  TextColumn get version => text()();
  TextColumn get testStatus => textEnum<ParserPackTestStatus>().withDefault(
    Constant(ParserPackTestStatus.unknown.name),
  )();
  BoolColumn get isEnabled => boolean().withDefault(const Constant(false))();
  DateTimeColumn get installedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {packId};
}

/// Messages from a selected sender that no parser rule matched, waiting for
/// the person to tag their fields once.
///
/// This is the only place message text is kept: inside the encrypted
/// database, and only until the item is resolved, when [body] is cleared.
/// The hash stays so a later scan does not bring the message back.
@DataClassName('ReviewItem')
class ReviewItems extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The parser pack (and institution) that owns the sender.
  TextColumn get institutionId => text()();
  TextColumn get sender => text()();
  DateTimeColumn get receivedAt => dateTime()();
  TextColumn get messageHash => text().unique()();
  TextColumn get body => text().nullable()();

  /// Why the parser produced no transaction, for debugging packs.
  TextColumn get reason => text()();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  /// Version 111 (Phase 1, S5): the message rule that set it aside. Set
  /// aside, it waits with its text, out of Messages to check; undoing the
  /// rule clears this and it waits to be checked again.
  IntColumn get ruleId => integer().nullable().references(
    MessageRules,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Version 112 (Phase 2, L-8, D-17): the account the message came in on,
  /// when its line is known. Null for one waiting from before, which only
  /// a rule for the whole institution fits.
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// Version 111 (Phase 1, S5; D-10, D-14): "Ignore similar messages". Messages
/// no reader read that fit [pattern] (or, for a format remembered before
/// version 111, [fingerprint]) from [institutionId], and [sender] when
/// set, are set aside: those waiting when it is made, and later ones.
/// [action] `keep_balance` also keeps a balance enquiry's balance as
/// evidence. Kept on the phone only.
@DataClassName('MessageRuleRow')
@TableIndex(name: 'message_rules_institution', columns: {#institutionId})
class MessageRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get institutionId => text()();

  /// Narrower scope, when set: one sender, or one account.
  TextColumn get sender => text().nullable()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// `balance_enquiry`, `promotion`, `loan_offer`, `failure`, `otp`,
  /// `reminder` or `other`.
  TextColumn get kind => text()();

  /// `MessagePattern.toJson`: the words of the message, with its amounts,
  /// dates, times and codes as fields that take any value.
  TextColumn get pattern => text().nullable()();

  /// A notice format remembered before version 111 (`noticeFormat`): a
  /// fingerprint only, never text.
  TextColumn get fingerprint => text().nullable()();

  /// `set_aside` or `keep_balance`.
  TextColumn get action => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get disabledAt => dateTime().nullable()();

  /// How many messages it has set aside.
  IntColumn get matchCount => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => [
    "CHECK (kind IN ('balance_enquiry', 'promotion', 'loan_offer', "
        "'failure', 'otp', 'reminder', 'other'))",
    "CHECK (action IN ('set_aside', 'keep_balance'))",
    'CHECK ((pattern IS NULL) != (fingerprint IS NULL))',
    'CHECK (pattern IS NULL OR json_valid(pattern))',
  ];
}

/// "Read messages like this the same way": the layout of a message the
/// person checked once, so later ones from the same institution are read
/// without asking. Holds the words around the fields, numbers only as their
/// layout, and the fields as empty slots: no amounts, names or dates.
@DataClassName('ReaderTemplateRow')
class ReaderTemplates extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get institutionId => text()();

  /// `ReadingTemplate.toJson`.
  TextColumn get template => text()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Institutions the person ticked in My accounts. A row means it is switched
/// on; its sender IDs join the SMS watch list.
class SelectedInstitutions extends Table {
  /// Matches the ujumbe parser pack id, such as `mpesa`.
  TextColumn get institutionId => text().withLength(min: 1, max: 40)();
  DateTimeColumn get selectedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {institutionId};
}

/// Small app-level settings, such as onboarding completion.
/// Transactions moved to another space, by account and dedupe key, so
/// reading the same message again does not bring them back here.
@DataClassName('MovedTransaction')
class MovedTransactions extends Table {
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();
  TextColumn get dedupeKey => text()();
  TextColumn get spaceId => text()();

  @override
  Set<Column> get primaryKey => {accountId, dedupeKey};
}

/// Messages whose transaction the person removed (a copy, or records they
/// cleared) or moved to another space, by message hash, so reading the
/// messages again never brings them back here: every message behind the
/// transaction, not only the first. A message merged into a transaction
/// that already keeps two is noted here at once, since the row has no place
/// for its hash (see `mergeTwin`).
@DataClassName('SetAsideMessage')
class SetAsideMessages extends Table {
  TextColumn get messageHash => text()();

  @override
  Set<Column> get primaryKey => {messageHash};
}

/// Exchange rates as first fetched each day, so each transaction converts at
/// the rates of its day.
@DataClassName('RateSnapshotRecord')
class RateSnapshots extends Table {
  /// The local date, as `2026-11-03`.
  TextColumn get day => text().withLength(min: 10, max: 10)();

  /// The rates as `ExchangeRates.toJson` writes them.
  TextColumn get rates => text()();

  @override
  Set<Column> get primaryKey => {day};
}

class AppSettings extends Table {
  TextColumn get key => text().withLength(min: 1, max: 80)();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// The category the person chose for a payee. The suggester reads this
/// before the categoriser, so their choice always wins for that payee.
@DataClassName('CategoryCorrection')
class CategoryCorrections extends Table {
  /// From `payeeKeys`: the named payee, raw identifier or tokenised name.
  TextColumn get payeeKey => text()();
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {payeeKey};
}

/// Each time the person accepts or changes a suggested category. Kept on the
/// phone as training examples: the encoded features, never the payee text.
@DataClassName('CategoryConfirmation')
class CategoryConfirmations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.cascade)();

  /// What was suggested, if anything, and how sure and from where.
  IntColumn get suggestedCategoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();
  RealColumn get suggestedConfidence => real().nullable()();
  TextColumn get suggestionSource => textEnum<SuggestionSource>().nullable()();

  /// True when the person took the suggestion as it was.
  BoolColumn get accepted => boolean()();

  /// The model input as comma-separated integers.
  TextColumn get features => text()();
  IntColumn get featureSchemaVersion => integer()();
  DateTimeColumn get confirmedAt => dateTime()();
}

/// A sale made with Sell. How it was paid is in [SalePayments].
@DataClassName('SaleRecord')
class Sales extends Table {
  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get soldAt => dateTime()();
  IntColumn get totalMinor => integer()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();

  /// What was sold, as the owner typed it; null for a plain amount.
  TextColumn get note => text().nullable()();

  /// The receipt's number, such as `VS-000245`, once a receipt is made.
  TextColumn get receiptNo => text().nullable()();
}

/// One way a sale was paid: cash in hand, an M-Pesa or bank payment matched
/// to its message, or what a customer owes.
@DataClassName('SalePaymentRecord')
@TableIndex(name: 'sale_payments_transaction', columns: {#transactionId})
class SalePayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get saleId =>
      integer().references(Sales, #id, onDelete: KeyAction.cascade)();
  TextColumn get method => textEnum<SalePaymentMethod>()();
  IntColumn get amountMinor => integer()();

  /// The cash entry made for it, or the payment message it matched. Null
  /// while an M-Pesa or bank payment waits for its message.
  IntColumn get transactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// What the customer owes, for a credit part.
  IntColumn get lentLoanId => integer().nullable().references(
    LentLoans,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// Bought, Got paid and Paid from a business's Today: how much, how the
/// money moved, and the cash entry made or the payment message matched.
@DataClassName('QuickRecord')
@TableIndex(name: 'quick_records_transaction', columns: {#transactionId})
class QuickRecords extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => textEnum<QuickRecordKind>()();
  DateTimeColumn get at => dateTime()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency =>
      text().withLength(min: 3, max: 3).withDefault(const Constant('KES'))();

  /// Cash, M-Pesa or bank; credit for stock or a cost bought to pay later.
  TextColumn get method => textEnum<SalePaymentMethod>()();

  /// What was bought, for [QuickRecordKind.bought].
  IntColumn get categoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The supplier or customer, as named.
  TextColumn get party => text().nullable()();
  TextColumn get note => text().nullable()();

  /// The supplier owed: made by a purchase on credit, or paid by Paid.
  IntColumn get debtId => integer().nullable().references(
    Debts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The item restocked, for stock bought; its quantity is in
  /// [StockMoves].
  IntColumn get itemId => integer().nullable()();

  /// The cash entry made, or the payment message matched. Null while an
  /// M-Pesa or bank record waits for its message, and for credit.
  IntColumn get transactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The one money-owed-to-you loan a Got paid relieves (DB-33), so a
  /// payment can settle a chosen credit sale rather than the oldest one in
  /// the customer's name. Null for every record kept before version 101
  /// (nothing is guessed) and until a reader sets it. A [LentLoans] id,
  /// kept by trigger (version 101) so no table is rebuilt: it must exist,
  /// and it goes back to null when the loan is deleted.
  IntColumn get lentLoanId => integer().nullable()();
}

/// What a business sells: products with stock, and services. Quantities
/// are in thousandths of the unit, so 0.5 kg is 500.
@DataClassName('ItemRecord')
class Items extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => textEnum<ItemKind>()();
  TextColumn get name => text().withLength(min: 1, max: 80)();

  /// Such as kg, bunch or piece; null sells each.
  TextColumn get unit => text().nullable()();

  /// The selling price per unit; null when the price varies.
  IntColumn get priceMinor => integer().nullable()();

  /// Stock on hand in thousandths of [unit]; products only.
  IntColumn get stockMilli => integer().withDefault(const Constant(0))();

  /// The average cost of one unit, recalculated at each restock.
  IntColumn get averageCostMinor => integer().withDefault(const Constant(0))();

  /// "Warn me below", in thousandths of [unit].
  IntColumn get warnBelowMilli => integer().nullable()();

  /// A group for the Sell chips, such as Vegetables.
  TextColumn get grouping => text().nullable()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

/// Every change to an item's stock: opening, sold, restocked or counted.
@DataClassName('StockMoveRecord')
class StockMoves extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get itemId =>
      integer().references(Items, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get at => dateTime()();
  TextColumn get kind => textEnum<StockMoveKind>()();

  /// Thousandths of the unit: up for opening and restock, down when sold.
  IntColumn get quantityMilli => integer()();

  /// What the move is worth at cost: what was paid for a restock, the
  /// average cost for a sale or count.
  IntColumn get costMinor => integer()();

  /// The sale it was part of.
  IntColumn get saleId => integer().nullable().references(
    Sales,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// The Bought record it came from.
  IntColumn get recordId => integer().nullable().references(
    QuickRecords,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get reason => textEnum<CountReason>().nullable()();
}

/// Another way an item is sold or bought besides the unit it is counted
/// in: a tot of a bottle, or a crate of bottles.
@DataClassName('MeasureRecord')
class ItemMeasures extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get itemId =>
      integer().references(Items, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text().withLength(min: 1, max: 40)();

  /// [units] of this make [bases] of the item's unit: 30 tots make 1
  /// bottle, 1 crate makes 24 bottles.
  IntColumn get units => integer()();
  IntColumn get bases => integer()();

  /// What one sells for; null when it is only bought this way.
  IntColumn get priceMinor => integer().nullable()();

  /// What is left over of a thousandth of the item's unit after the last
  /// sale this way, so many small sales take stock out exactly.
  IntColumn get carry => integer().withDefault(const Constant(0))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

/// What a sale was made of: items, or an amount typed in.
@DataClassName('SaleLineRecord')
class SaleLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get saleId =>
      integer().references(Sales, #id, onDelete: KeyAction.cascade)();

  /// Null for an "Other sale" amount.
  IntColumn get itemId => integer().nullable().references(
    Items,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get name => text()();

  /// Thousandths of the item's unit, or of [measureId] when sold that way.
  IntColumn get quantityMilli => integer()();
  IntColumn get totalMinor => integer()();

  /// The way it was sold, such as a tot; null for the item's own unit.
  IntColumn get measureId => integer().nullable().references(
    ItemMeasures,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// A tab: rounds added for a table or a person, paid together at the end.
@DataClassName('TabRecord')
class Tabs extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Such as Table 4 or a name.
  TextColumn get name => text().withLength(min: 1, max: 40)();
  DateTimeColumn get openedAt => dateTime()();

  /// When it was paid and closed; null while open.
  DateTimeColumn get closedAt => dateTime().nullable()();
}

/// One line of a round on a tab. Stock leaves when the tab is paid.
@DataClassName('TabLineRecord')
class TabLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get tabId =>
      integer().references(Tabs, #id, onDelete: KeyAction.cascade)();

  /// When the round was added.
  DateTimeColumn get at => dateTime()();
  IntColumn get itemId => integer().nullable().references(
    Items,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get measureId => integer().nullable().references(
    ItemMeasures,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get name => text()();
  IntColumn get quantityMilli => integer()();
  IntColumn get totalMinor => integer()();
}

/// A customer's or supplier's phone and how to remind them, by name, as
/// the People tab groups them.
@DataClassName('ContactRecord')
class Contacts extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Lowercased and trimmed, to find them by name.
  TextColumn get nameKey => text().unique()();
  TextColumn get name => text()();

  /// In full international form, such as +254712345678.
  TextColumn get phone => text().nullable()();
  TextColumn get sendWith => textEnum<SendWith>().nullable()();
}

/// A business's day closes: what the drawer should hold, what was counted,
/// and a note on any difference.
@DataClassName('DayCloseRecord')
class DayCloses extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The day closed, at UTC midnight whatever the time zone, one close per
  /// day.
  DateTimeColumn get day => dateTime().unique()();
  IntColumn get expectedMinor => integer()();
  IntColumn get countedMinor => integer()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get closedAt => dateTime()();
}

/// Tax a client kept back from a payment, such as 5% of consultancy fees,
/// and paid to KRA for the business. It counts as tax paid.
@DataClassName('WithheldTaxRecord')
class WithheldTaxes extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The client, as named on their credit.
  TextColumn get person => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withDefault(const Constant('KES'))();
  DateTimeColumn get at => dateTime()();

  /// The withholding certificate's number, once the client sends it.
  TextColumn get certificate => text().nullable()();

  /// The client (doc 15 §B); the text above is kept as it was written.
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The invoice payment it was withheld from (§C.3); null for older
  /// credits.
  IntColumn get invoicePaymentId => integer().nullable().references(
    InvoicePayments,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// A picture or document kept with the business for its receipts and
/// invoices: its logo, its M-PESA QR code, or an invoice's attachment. Kept
/// in the space's encrypted database, so it goes into its backup and is
/// never uploaded on its own.
@DataClassName('DocumentFileRecord')
class DocumentFiles extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `logo`, `mpesaQr` or `attachment`.
  TextColumn get kind => text()();
  TextColumn get name => text()();
  TextColumn get mimeType => text()();
  BlobColumn get bytes => blob()();
  DateTimeColumn get addedAt => dateTime()();

  /// The invoice an attachment goes with, in [position] order.
  IntColumn get invoiceId => integer().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
}

/// Time logged for a client: what was done, on which day, for how long,
/// and whether it is billed.
@DataClassName('HourEntryRecord')
class HourEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get client => text()();
  TextColumn get project => text().nullable()();

  /// What was done, such as a meeting or a task.
  TextColumn get what => text()();

  /// The start of the day the work was done.
  DateTimeColumn get day => dateTime()();
  IntColumn get minutes => integer()();
  BoolColumn get billable => boolean().withDefault(const Constant(true))();

  /// The rate an hour when logged, for billing.
  IntColumn get rateMinor => integer().nullable()();

  /// The invoice that billed it; null until billed.
  IntColumn get invoiceId => integer().nullable()();

  /// The contract project it was logged on ([ContractProjects]); null for
  /// hours logged freely.
  IntColumn get projectId => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// The client (doc 15 §B); the text above is kept as it was written.
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get contractId => integer().nullable().references(
    Contracts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get engagementId => integer().nullable().references(
    Engagements,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The task; null for older entries, which keep it in [what].
  TextColumn get task => text().nullable()();

  /// When a running timer started; null when none runs.
  DateTimeColumn get timerStartedAt => dateTime().nullable()();

  /// Version 101: the colour the person gave the entry on the Work
  /// calendar, as a palette key (such as `teal`), never a colour value;
  /// null for the default.
  TextColumn get colour => text().nullable()();

  /// Version 90 (doc 07 V3): when the work started and ended, optional
  /// context only; [minutes] stays what is billed. The app keeps
  /// `ended_at > started_at` (SQLite cannot add a CHECK by ALTER).
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  DateTimeColumn get approvedAt => dateTime().nullable()();

  /// The rate it was priced with, as a snapshot: later rate changes never
  /// alter it.
  IntColumn get rateId => integer().nullable().references(
    BillingRates,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get rateSnapshotMinor => integer().nullable()();
  TextColumn get rateCurrency => text().nullable()();
  TextColumn get rateUnit => text().nullable()();
  IntColumn get minutesPerDaySnapshot => integer().nullable()();

  /// Version 87: the engagement project it was logged against, whose rate
  /// (else the engagement's) priced the snapshot above; null for the rest.
  IntColumn get engagementProjectId => integer().nullable()();
}

/// What a client agreed to pay for time (`Contract`): a rate by the day or
/// the hour, in any currency.
@DataClassName('ContractRecord')
class Contracts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get client => text()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// `ContractPricing`'s name.
  TextColumn get pricing => text()();
  IntColumn get rateMinor => integer()();
  IntColumn get hoursPerDay => integer().withDefault(const Constant(8))();

  /// `PartDay`'s name.
  TextColumn get partDay => text()();
  IntColumn get minDays => integer().nullable()();
  IntColumn get maxDays => integer().nullable()();

  /// In basis points; null when the client withholds nothing.
  IntColumn get withholdingRate => integer().nullable()();

  /// `InvoiceEvery`'s name.
  TextColumn get invoiceEvery => text()();
  IntColumn get dueDays => integer().withDefault(const Constant(15))();
  IntColumn get payIntoAccountId => integer().nullable()();

  /// A retainer's fee a month; 0 for other contracts.
  IntColumn get feeMinor => integer().withDefault(const Constant(0))();

  /// The minutes a retainer's fee covers a month.
  IntColumn get includedMinutes => integer().withDefault(const Constant(0))();

  /// `Rollover`'s name.
  TextColumn get rollover => text().withDefault(const Constant('none'))();

  /// The day of the month a retainer's invoice is made.
  IntColumn get invoiceDay => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime()();

  /// The client (doc 15 §B); the text above is kept as it was written.
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// A job priced as a whole (`Engagement`): a quote, changes and the
/// milestones it is invoiced by.
@DataClassName('EngagementRecord')
class Engagements extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get client => text()();
  TextColumn get name => text()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get quoteMinor => integer()();

  /// In basis points; null when nothing is held back.
  IntColumn get retention => integer().nullable()();
  IntColumn get retentionDays => integer().withDefault(const Constant(60))();
  IntColumn get dueDays => integer().withDefault(const Constant(15))();
  IntColumn get withholdingRate => integer().nullable()();

  /// The invoice for what was held back; null until made.
  IntColumn get retentionInvoiceId => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// The client (doc 15 §B); the text above is kept as it was written.
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// One milestone of an [Engagements] job, in order.
@DataClassName('MilestoneRecord')
class Milestones extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get engagementId =>
      integer().references(Engagements, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();

  /// Its share in basis points, or its own amount: one is set.
  IntColumn get percent => integer().nullable()();
  IntColumn get amountMinor => integer().nullable()();
  DateTimeColumn get doneOn => dateTime().nullable()();
  IntColumn get invoiceId => integer().nullable()();
}

/// A change to an [Engagements] job that adds to its price.
@DataClassName('JobChangeRecord')
class JobChanges extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get engagementId =>
      integer().references(Engagements, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  IntColumn get amountMinor => integer()();
}

/// Version 87 (doc 15 §A.7): one piece of work under an engagement, with
/// its own rate when it has one; null means the engagement's rate. Kept
/// apart from [ContractProjects], whose contract is required.
@DataClassName('EngagementProjectRecord')
class EngagementProjects extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get engagementId =>
      integer().references(Engagements, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();

  /// In the engagement's currency and billing unit; null for its rate.
  IntColumn get rateMinor => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => [
    'CHECK (rate_minor IS NULL OR rate_minor > 0)',
  ];
}

/// One piece of work under a contract, with its own rate when it has one.
@DataClassName('ContractProjectRecord')
class ContractProjects extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get contractId =>
      integer().references(Contracts, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  IntColumn get rateMinor => integer().nullable()();
  TextColumn get currency => text().nullable()();

  /// The client (doc 15 §B); the text above is kept as it was written.
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// An invoice made on the phone. What it bills is in [InvoiceLines]; what
/// the client owes is a credit sale, so payments and the books follow it.
@DataClassName('InvoiceRecord')
@TableIndex.sql(
  'CREATE UNIQUE INDEX IF NOT EXISTS invoices_request ON invoices '
  '(request_id) WHERE request_id IS NOT NULL',
)
@TableIndex.sql(
  'CREATE UNIQUE INDEX IF NOT EXISTS invoices_series ON invoices '
  '(series_year, series_number) WHERE series_year IS NOT NULL',
)
@TableIndex.sql(
  'CREATE UNIQUE INDEX IF NOT EXISTS invoices_series_number ON invoices '
  '(number) WHERE series_year IS NOT NULL',
)
class Invoices extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Such as `AC-INV-0018`.
  TextColumn get number => text()();
  TextColumn get client => text()();
  DateTimeColumn get issuedOn => dateTime()();
  DateTimeColumn get dueOn => dateTime().nullable()();
  TextColumn get billBy => text()();
  TextColumn get hoursDetail => text()();
  BoolColumn get timesheet => boolean().withDefault(const Constant(false))();
  TextColumn get withholding => text()();
  IntColumn get feesMinor => integer()();
  IntColumn get feesShownMinor => integer()();
  IntColumn get costsMinor => integer().withDefault(const Constant(0))();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();
  IntColumn get vatMinor => integer().withDefault(const Constant(0))();
  IntColumn get withheldMinor => integer().withDefault(const Constant(0))();
  TextColumn get currency => text().withDefault(const Constant('KES'))();
  TextColumn get notes => text().nullable()();

  /// The account to pay into, as printed in full on the PDF; null for the
  /// business's usual way to pay.
  TextColumn get payTo => text().nullable()();

  /// The withholding rate in basis points it was made with, such as a
  /// contract's; null for the tax pack's.
  IntColumn get withholdingRate => integer().nullable()();

  /// What it bills apart from hours, such as `retainer:3:202612` for a
  /// retainer's month; null for the rest.
  TextColumn get billsFor => text().nullable()();

  /// The credit sale that holds what the client owes.
  IntColumn get saleId => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// The account [payTo] names, so money into it can be matched; null for
  /// the usual way to pay.
  IntColumn get payToAccountId => integer().nullable()();

  /// When the client's withholding certificate came; null while waiting.
  DateTimeColumn get certificateOn => dateTime().nullable()();

  /// The client (doc 15 §B); the text above is kept as it was written.
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// `draft`, `issued` or `void`; paid, part paid, overdue and forfeited
  /// are derived. Every invoice made before drafts is issued.
  // Drift reads the column in its own check.
  TextColumn get status => text()
      .withDefault(const Constant('issued'))
      // ignore: recursive_getters
      .check(status.isIn(const ['draft', 'issued', 'void']))();

  /// The caller's key: creating again with it returns this invoice.
  TextColumn get requestId => text().nullable()();

  /// The service period, `yyyymmdd`.
  IntColumn get serviceFrom => integer().nullable()();
  IntColumn get serviceTo => integer().nullable()();

  /// The statutory reference currency and its rate snapshot at issue.
  TextColumn get referenceCurrency => text().nullable()();
  IntColumn get fxRateMicros => integer().nullable()();
  TextColumn get fxSource => text().nullable()();
  IntColumn get fxDate => integer().nullable()();
  IntColumn get fxSnapshotId => integer().nullable().references(
    FxSnapshots,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The confirmed rate for reimbursements, kept apart from fees'.
  IntColumn get reimbursementFxSnapshotId => integer().nullable()();

  /// Its place in the year's series (`INV-2026-047`); null for numbers
  /// made before the series, which are kept as issued.
  IntColumn get seriesYear => integer().nullable()();
  IntColumn get seriesNumber => integer().nullable()();

  /// Version 80 (doc 18 §5): the accounting-recognition rate snapshot,
  /// set once at issue and never changed afterwards (a trigger refuses).
  IntColumn get accountingFxSnapshotId => integer().nullable()();

  /// Version 80 (doc 18 §11): an invoice made before consulting billing,
  /// linked to its client and engagement by the person, never by guess.
  /// `legacy` for such invoices; null for invoices made here.
  TextColumn get legacySource => text().nullable()();

  /// Version 80: this invoice duplicates [duplicateOfId]; how the person
  /// resolved it (`kept_both`, `void_this`, `merged`). Nothing is deleted.
  IntColumn get duplicateOfId => integer().nullable()();
  TextColumn get duplicateResolution => text().nullable()();

  /// Version 80 (doc 18 §7.1): the client said they paid, unverified. A
  /// dated note only; it is not a payment and settles nothing.
  IntColumn get clientReportedPaidOn => integer().nullable()();
  TextColumn get clientReportedNote => text().nullable()();
}

/// A payment on an invoice: how much of it is paid, and, for one in a
/// foreign currency, what arrived, what landed and at what rates.
@TableIndex(name: 'invoice_payments_transaction', columns: {#transactionId})
@TableIndex(name: 'invoice_payments_reverses', columns: {#reversesId})
@TableIndex(
  name: 'invoice_payments_request',
  columns: {#requestId},
  unique: true,
)
@DataClassName('InvoicePaymentRecord')
class InvoicePayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get invoiceId =>
      integer().references(Invoices, #id, onDelete: KeyAction.cascade)();

  /// The money in it came with; null when it is not in an account.
  IntColumn get transactionId => integer().nullable()();
  DateTimeColumn get paidOn => dateTime()();

  /// How much of the invoice it pays, in the invoice's currency.
  IntColumn get appliedMinor => integer()();

  /// What was invoiced (after withholding) and what arrived, in the
  /// invoice's currency.
  IntColumn get invoicedMinor => integer()();
  IntColumn get arrivedMinor => integer()();

  /// What landed, in [receivedCurrency].
  IntColumn get receivedMinor => integer()();
  TextColumn get receivedCurrency => text()();

  /// The bank's rate and the reference rate, in millionths.
  IntColumn get bankRateMicros => integer()();
  IntColumn get referenceRateMicros => integer()();

  /// Paid against the invoice's credit sale, which counts it.
  ///
  /// Retiring (D3, DB-5): still written, never read. Whether a payment
  /// counts through the sale is read from its claim: the transaction a
  /// Customer paid took (`InvoicesRepository.paidThroughSales`).
  BoolColumn get onSale => boolean().withDefault(const Constant(false))();

  /// The person counts the bank costs as a bank charge for tax.
  BoolColumn get bankCharge => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  /// `payment`, `withheldTax` or `bankCharge`. Never empty since version
  /// 103 (D3): older rows were set to `payment`, a row written without
  /// one becomes a payment, and none is emptied (triggers; the column
  /// keeps its declaration, as nothing is rebuilt).
  TextColumn get kind => text().nullable()();

  /// The payment this row reverses (an explicit reversal; nothing is
  /// deleted), with its reason.
  IntColumn get reversesId =>
      integer().nullable().references(InvoicePayments, #id)();
  TextColumn get reason => text().nullable()();

  /// The settlement rate, and the statutory rate (CBK on receipt),
  /// traced apart.
  IntColumn get fxSnapshotId => integer().nullable().references(
    FxSnapshots,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get statutoryFxSnapshotId => integer().nullable()();

  /// Version 80: the caller's key; saving again with it changes nothing.
  TextColumn get requestId => text().nullable()();

  /// Version 87: for withheld tax, the functional-currency (KES) amount on
  /// the KRA certificate, as documented (owner policy: the credit is
  /// valued at it); null until the certificate is entered.
  IntColumn get certificateBaseMinor => integer().nullable()();
}

/// One line of an invoice: fees (hours or items) or a cost passed on.
@DataClassName('InvoiceLineRecord')
class InvoiceLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get invoiceId =>
      integer().references(Invoices, #id, onDelete: KeyAction.cascade)();
  TextColumn get kind => text()();
  TextColumn get name => text()();
  TextColumn get detail => text().nullable()();
  IntColumn get amountMinor => integer()();
  IntColumn get quantityMilli => integer().nullable()();
  IntColumn get unitMinor => integer().nullable()();

  /// The rate snapshot of a fee line: exact minutes over a day of
  /// [minutesPerDay] at [rateMinor] in [rateCurrency].
  IntColumn get minutes => integer().nullable()();
  IntColumn get minutesPerDay => integer().nullable()();
  IntColumn get rateMinor => integer().nullable()();
  TextColumn get rateCurrency => text().nullable()();
}

/// A business cost the owner has an eTIMS invoice for.
@DataClassName('EtimsCostRecord')
class EtimsCosts extends Table {
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column<Object>> get primaryKey => {transactionId};
}

/// Ask: one conversation in this space. Kept on this phone only, never in
/// backups (see `exportDatabase`).
@DataClassName('AskConversationRecord')
class AskConversations extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// From the first understood question until the person renames it.
  TextColumn get title => text().withLength(min: 1, max: 80)();

  /// What the conversation is about now, as `AskContext` JSON.
  TextColumn get contextJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Ask: a question or a reply.
@DataClassName('AskMessageRecord')
@TableIndex(name: 'ask_messages_conversation', columns: {#conversationId})
class AskMessages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get conversationId => integer().references(
    AskConversations,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// `person` or `reply`.
  TextColumn get role => text()();
  TextColumn get body => text()();

  /// What the reader made of a question, as `Understanding` JSON.
  TextColumn get understandingJson => text().nullable()();

  /// A reply's numbers, facts and "as of" time, as `AskAnswer` JSON.
  TextColumn get answerJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Ask: a word the person taught it, such as "john" for one payee.
@DataClassName('AskShortcutRecord')
class AskShortcuts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get word => text().withLength(min: 1, max: 60).unique()();

  /// A `SlotKind` name.
  TextColumn get entityKind => text()();

  /// The entity's Ask key, such as `p:12`.
  TextColumn get entityKey => text()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Transactions waiting to be sent to the person's own Firefly III
/// (decision 0029): one row per transaction, the latest change kept. The
/// database's triggers write it in the same write as the change, while the
/// space is being sent (see `createFireflyTriggers`).
@DataClassName('FireflyOutboxRow')
class FireflyOutbox extends Table {
  IntColumn get transactionId => integer()();

  /// `send` (make or change it there) or `delete`.
  TextColumn get action => text()();
  DateTimeColumn get queuedAt => dateTime()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Why Firefly III refused it, or why the last try failed.
  TextColumn get lastError => text().nullable()();

  /// Firefly III refused it: it waits for the next change to it.
  BoolColumn get refused => boolean().withDefault(const Constant(false))();
  DateTimeColumn get nextTryAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

/// What was sent to Firefly III for each transaction: its external id, the
/// Firefly III transaction group of each part, and a hash of what was sent.
/// In backups, so a restored phone sends nothing twice.
@DataClassName('FireflySentRow')
class FireflySent extends Table {
  IntColumn get transactionId => integer()();

  /// `pesaclarity:<space id>:<transaction id>`; kept when the transaction
  /// moves to another space.
  TextColumn get externalId => text()();

  /// The group id of each part, by its suffix, as JSON.
  TextColumn get groups => text()();
  TextColumn get hash => text()();

  /// The person deleted it in Firefly III: it is not sent again unless
  /// they choose Send everything again.
  BoolColumn get removedThere => boolean().withDefault(const Constant(false))();
  DateTimeColumn get sentAt => dateTime()();

  @override
  Set<Column> get primaryKey => {transactionId};
}

/// The Firefly III account each of the space's accounts, payees and
/// lenders was sent to, by its key (see `FireflyAccountSpec.key`).
@DataClassName('FireflyAccountRow')
class FireflyAccounts extends Table {
  TextColumn get key => text()();
  TextColumn get fireflyId => text()();
  TextColumn get name => text()();

  /// The opening balance and date it was made or last changed with.
  TextColumn get opening => text().nullable()();

  @override
  Set<Column> get primaryKey => {key};
}

/// A shared space's change log (decision 0031): every change from every
/// member, field by field, in hybrid logical clock order.
@DataClassName('ShareChangeRow')
class ShareChanges extends Table {
  /// The order this phone learnt of it, for sending only what is new.
  IntColumn get seq => integer().autoIncrement()();

  /// The change's clock, which is also its id.
  TextColumn get hlc => text().unique()();
  TextColumn get entity => text()();
  TextColumn get record => text()();
  TextColumn get field => text()();

  /// JSON.
  TextColumn get value => text().nullable()();
  TextColumn get previous => text().nullable()();
  TextColumn get base => text().nullable()();
  TextColumn get author => text()();
  TextColumn get recordedBy => text().nullable()();

  /// The update file it came in, or null when made on this phone.
  TextColumn get fromFile => text().nullable()();
  DateTimeColumn get loggedAt => dateTime()();

  /// The change it lost to, when two members changed the same field.
  TextColumn get lostTo => text().nullable()();

  /// The change it won over.
  TextColumn get wonOver => text().nullable()();
}

/// This phone's side of a shared space: its own member id and key pair,
/// and the space keys. One row, in the shared space's own encrypted
/// database.
@DataClassName('ShareStateRow')
class ShareState extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get spaceShareId => text()();
  TextColumn get myMemberId => text()();
  TextColumn get ownerId => text()();
  BlobColumn get seed => blob()();
  IntColumn get epoch => integer()();

  /// Every space key this phone has had, by epoch, as JSON.
  TextColumn get keys => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// What this phone knows of each other member: what was last sent to them,
/// when their last file came, and whether the safety words were checked.
@DataClassName('SharePeerRow')
class SharePeers extends Table {
  TextColumn get memberId => text()();
  IntColumn get sentUpTo => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastSentAt => dateTime().nullable()();
  DateTimeColumn get lastFromAt => dateTime().nullable()();
  BoolColumn get wordsChecked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get joinedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {memberId};
}

/// Records changed on this phone since they were last put in the log;
/// kept by triggers while the space is shared.
@DataClassName('ShareDirtyRow')
class ShareDirty extends Table {
  TextColumn get entity => text()();
  IntColumn get rowId => integer()();

  /// When, in milliseconds.
  IntColumn get at => integer()();

  /// For a removed row, its share id.
  TextColumn get removedUid => text().nullable()();

  @override
  Set<Column> get primaryKey => {entity, rowId};
}

/// Each shared record's fields as last put in the log, to tell what
/// changed.
///
/// Retiring (DB-40, doc 20 §6): nothing in the app writes or reads it.
/// It stays, unread, and is kept in the restore path; it may be dropped
/// after two releases with no reads, never before.
@DataClassName('ShareSeenRow')
class ShareSeen extends Table {
  TextColumn get entity => text()();
  TextColumn get uid => text()();
  TextColumn get fields => text()();

  @override
  Set<Column> get primaryKey => {entity, uid};
}

/// Update files already opened: opening one twice changes nothing.
@DataClassName('ShareFileRow')
class ShareFiles extends Table {
  TextColumn get fileId => text()();
  TextColumn get fromMember => text()();
  DateTimeColumn get appliedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {fileId};
}

/// Each day's daily amount, as Home worked it out: written the first time
/// it is worked out on a day and kept up to date with the day's last value.
/// Days within the daily amount are judged against it. There are no rows
/// from before this table existed: nothing is estimated for those days.
///
/// A snapshot (DB-17, D8): the amount Safe to spend gave that day, from
/// what the app held then. It is not worked out again from today's
/// records, which would change past days' verdicts.
@DataClassName('DailyAmountRecord')
class DailyAmounts extends Table {
  /// The start of the day, one row per day.
  DateTimeColumn get day => dateTime()();
  IntColumn get dailyMinor => integer()();

  @override
  Set<Column> get primaryKey => {day};
}

/// What the person skipped in Review centre, Not yet sorted and Messages
/// to check: it leaves those lists and their counts but stays in totals
/// and Activity, and waits in Profile › Sorting › Skipped to be sorted
/// later. Nothing learns from a skipped item.
@DataClassName('SkippedItemRow')
class SkippedItems extends Table {
  /// `transaction:<id>`, `message:<id>` or `thing:<name>`.
  TextColumn get key => text()();
  DateTimeColumn get skippedAt => dateTime()();

  /// How the Skipped list names it, such as `Naivas Westlands`.
  TextColumn get title => text()();

  /// The line under it, such as `KES 1,240 · no category`.
  TextColumn get detail => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {key};
}

/// The parts of a split payment, such as rent and water paid together. A
/// payment with parts counts in each part's category; they add up to its
/// amount, its fee aside.
@DataClassName('TransactionPartRow')
class TransactionParts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();

  /// The part's place in the split, from 0.
  IntColumn get position => integer()();
  IntColumn get amountMinor => integer()();
  IntColumn get categoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get note => text().nullable()();

  /// Another space the part belongs to; null for this space.
  TextColumn get spaceId => text().nullable()();

  /// Version 91 (SC-8): the financial cost this part is, when the person
  /// says so (11-financial-costs.md §2): `fee`, `account_charge`,
  /// `borrowing`, `penalty`, `currency` or `investment`; null otherwise.
  TextColumn get costType => text().nullable().check(
    // ignore: recursive_getters
    costType.isIn(const [
      'fee',
      'account_charge',
      'borrowing',
      'penalty',
      'currency',
      'investment',
    ]),
  )();
}

/// "Split every payment to this payee like this": a remembered split that
/// new payments to [payeeId] take by themselves.
@DataClassName('SplitRuleRow')
class SplitRules extends Table {
  IntColumn get payeeId =>
      integer().references(Payees, #id, onDelete: KeyAction.cascade)();

  /// `SplitRule.toJson`.
  TextColumn get rule => text()();

  /// Leave a payment unsplit and ask when the split looks off.
  BoolColumn get askIfOff => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {payeeId};
}

/// The parts of a Plan bill, such as Rent and Water inside House. A part
/// with no amount plans for about what it came to over the last 3 months.
@DataClassName('BillPartRow')
class BillParts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get recurringId =>
      integer().references(Recurring, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  IntColumn get categoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The fixed amount, or for an "about" part, what it plans for until
  /// there are months to average.
  IntColumn get amountMinor => integer()();
  BoolColumn get isAbout => boolean().withDefault(const Constant(false))();
}

/// The rate a savings account earns, for estimates only: the current yield
/// of a money market fund, or a fixed deposit's rate and term. Income is
/// still only the interest that lands. One row per account at most.
@DataClassName('AccountRateRow')
class AccountRates extends Table {
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();

  /// Yearly rate in basis points (1,120 = 11.2%), before tax.
  IntColumn get rateBasisPoints => integer()();

  /// When the person last set [rateBasisPoints].
  DateTimeColumn get rateSetAt => dateTime()();

  /// For a fixed deposit: the day it started, as `yyyymmdd`. Null for a
  /// money market fund.
  IntColumn get startDay => integer().nullable()();

  /// For a fixed deposit: its term in months.
  IntColumn get termMonths => integer().nullable()();

  /// For a fixed deposit: true when interest is paid each month, false
  /// when at maturity.
  BoolColumn get paidMonthly => boolean().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

/// Version 113 (Phase 3, D-22, D-25): each yearly rate an account earned and
/// the day it took effect, so an estimate uses the rate in force on each
/// day. Rows from before are one per [AccountRates] row, as of when it was
/// set (`existing`). Estimates only: never income.
@DataClassName('AccountRateHistoryRow')
@TableIndex(
  name: 'account_rate_history_account',
  columns: {#accountId, #effectiveFrom},
  unique: true,
)
class AccountRateHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();

  /// Yearly rate in basis points (1,120 = 11.2%), before tax.
  IntColumn get rateBasisPoints => integer()();

  /// When this rate took effect.
  DateTimeColumn get effectiveFrom => dateTime()();

  /// `simple` or `compound`; null until a source says (D-25).
  TextColumn get interestKind => text().nullable().check(
    // ignore: recursive_getters
    interestKind.isIn(const ['simple', 'compound']),
  )();

  /// How often compound interest is added: `daily`, `monthly`,
  /// `quarterly` or `yearly`; null for simple interest or until known.
  TextColumn get compounding => text().nullable().check(
    // ignore: recursive_getters
    compounding.isIn(const ['daily', 'monthly', 'quarterly', 'yearly']),
  )();

  /// Where the rate came from: `user` (typed), `existing` (copied from the
  /// rate kept before version 113), `message` or `statement`.
  TextColumn get source => text().check(
    // ignore: recursive_getters
    source.isIn(const ['user', 'existing', 'message', 'statement']),
  )();

  DateTimeColumn get recordedAt => dateTime()();
}

/// Version 113 (Phase 3, D-22, D-24, D-27): who each account identity
/// belongs to, kept in Personal's database only: a line, wallet, Pochi,
/// till, paybill, product or bank account, by its value (a line's
/// reference, `pochi:<lineId>`, a till number). `exclusive` to one space,
/// `shared` between spaces, or `unassigned` until the person answers, when
/// its money goes to Personal marked "Owner not confirmed" (D-24).
@DataClassName('AccountOwnerRow')
@TableIndex(
  name: 'account_owners_identity',
  columns: {#identityKind, #identityValue},
  unique: true,
)
class AccountOwners extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get identityKind => text().check(
    // ignore: recursive_getters
    identityKind.isIn(const [
      'line',
      'wallet',
      'pochi',
      'till',
      'paybill',
      'product',
      'bank_account',
    ]),
  )();
  TextColumn get identityValue => text().withLength(min: 1)();

  TextColumn get state => text().check(
    // ignore: recursive_getters
    state.isIn(const ['exclusive', 'shared', 'unassigned']),
  )();

  /// The space an `exclusive` identity belongs to; for a `shared` one, the
  /// space it is shared with besides Personal. Null when `unassigned`.
  TextColumn get spaceId => text().nullable()();

  /// `user` (the person said), `existing` (an account that was in its
  /// space before version 113, D-24) or `inferred`.
  TextColumn get source => text().check(
    // ignore: recursive_getters
    source.isIn(const ['user', 'existing', 'inferred']),
  )();

  /// When the person confirmed it; null until they do.
  DateTimeColumn get confirmedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// Version 114 (D-29): whether every transaction of this identity is in
  /// the space this row says. `pending` from the moment the owner is set
  /// until the moves are checked; `placed` once nothing is left behind.
  /// Rows from before version 114 are `placed`.
  TextColumn get placement => text()
      .withDefault(const Constant('placed'))
      .check(
        // ignore: recursive_getters
        placement.isIn(const ['pending', 'placed']),
      )();

  @override
  List<String> get customConstraints => [
    "CHECK (state <> 'exclusive' OR space_id IS NOT NULL)",
    "CHECK (state <> 'unassigned' OR space_id IS NULL)",
    "CHECK (source <> 'user' OR confirmed_at IS NOT NULL)",
  ];
}

/// Version 114 (D-29): one row per transaction moved into this space, kept
/// in the space it moved TO and written in the same database transaction
/// as the copy, so the copy never exists without its record. The space it
/// came from still holds the original until that side is finished; a move
/// cut short (the app closed, a database that would not open) is finished
/// from this row on the next start ([SpaceMoveRecovery]). `copied` until
/// the original is gone from [sourceSpaceId] and checked, then `verified`;
/// `failed` after [attempts] reach the limit, for the person to see.
@DataClassName('SpaceMoveRow')
@TableIndex(name: 'space_moves_state', columns: {#state})
class SpaceMoves extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// A random id for the move, the same in logs and on every retry.
  TextColumn get operationId => text().withLength(min: 1).unique()();

  /// How the move was made, which says how to finish it: `switch_away`,
  /// `switch_back`, `move_home`, `move_outright`, `for_me`, `for_business`.
  TextColumn get kind => text().check(
    // ignore: recursive_getters
    kind.isIn(const [
      'switch_away',
      'switch_back',
      'move_home',
      'move_outright',
      'for_me',
      'for_business',
    ]),
  )();
  TextColumn get sourceSpaceId => text().withLength(min: 1)();

  /// The original's id in [sourceSpaceId]. Ids there are never reused.
  IntColumn get sourceTransactionId => integer()();

  /// The copy here; null once the copy is deleted or moved on.
  IntColumn get targetTransactionId => integer().nullable()();

  /// What the original looked like, to know it again on a retry.
  IntColumn get amountMinor => integer()();
  DateTimeColumn get occurredAt => dateTime()();

  /// The link both sides share, where the move keeps one.
  TextColumn get linkId => text().nullable()();

  /// Whether what was sent to Firefly III for the original came along.
  BoolColumn get keptInFirefly =>
      boolean().withDefault(const Constant(false))();

  TextColumn get state => text().check(
    // ignore: recursive_getters
    state.isIn(const ['copied', 'verified', 'failed']),
  )();
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Why the last attempt to finish stopped, for the person and support.
  TextColumn get error => text().nullable()();

  /// Version 117 (D-41): what the original and its copy held when the copy
  /// was written, as `o:<original>;c:<copy>` ([moveFingerprint]). The
  /// original is known again only while every money and filing field still
  /// matches; the copy is trusted only while its money fields do. Null on
  /// moves recorded before 117: those are checked by [amountMinor] and
  /// [occurredAt] alone, as before.
  TextColumn get fingerprint => text().nullable()();

  /// Version 117 (D-41): how the person settled a `failed` move: `kept_here`
  /// (the original stays, the copy stays left out of totals) or
  /// `used_copy` (the copy counts, the original is removed). Null while it
  /// waits for them, or for a move that never failed.
  TextColumn get resolution => text().nullable().check(
    // ignore: recursive_getters
    resolution.isIn(const ['kept_here', 'used_copy']),
  )();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

// ---------------------------------------------------------------------------
// Consulting billing (doc 15 §B, §C, §F; approved 2026-12-14). Calendar days
// in these tables are integers `yyyymmdd`, free of time zones.

/// A client with a stable id. Free-text client names stay on the older
/// rows (history, PDFs); `client_id` links them here.
@DataClassName('ClientRecord')
@TableIndex.sql(
  'CREATE UNIQUE INDEX IF NOT EXISTS clients_kra_pin ON clients (kra_pin) '
  'WHERE kra_pin IS NOT NULL',
)
@TableIndex(name: 'clients_name', columns: {#name})
class Clients extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 120)();

  /// KRA PIN, such as `A123456789B` (format to verify with KRA).
  TextColumn get kraPin => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get defaultCurrency =>
      text().withLength(min: 3, max: 3).nullable()();
  IntColumn get defaultDueDays => integer().nullable()();

  /// In basis points; null when the client withholds nothing.
  IntColumn get withholdingRate => integer().nullable()();

  /// Days after the due date before an invoice is overdue (owner
  /// default 10: none).
  IntColumn get graceDays => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    "CHECK (kra_pin IS NULL OR kra_pin GLOB '[AP][0-9][0-9][0-9][0-9][0-9]"
        "[0-9][0-9][0-9][0-9][A-Z]')",
    'CHECK (grace_days >= 0)',
  ];
}

/// A manual merge of [mergedClientId] into [keptClientId] (D4). Undone by
/// setting [undoneAt] within 30 days; never deleted.
@DataClassName('ClientMergeRecord')
class ClientMerges extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get keptClientId => integer().references(Clients, #id)();
  IntColumn get mergedClientId => integer().references(Clients, #id)();
  DateTimeColumn get mergedAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (kept_client_id <> merged_client_id)',
  ];
}

/// One row a merge moved, so an undo restores exactly those rows.
@DataClassName('ClientMergeMoveRecord')
class ClientMergeMoves extends Table {
  IntColumn get mergeId =>
      integer().references(ClientMerges, #id, onDelete: KeyAction.cascade)();
  TextColumn get movedTable => text()();
  IntColumn get rowId => integer()();

  @override
  Set<Column<Object>> get primaryKey => {mergeId, movedTable, rowId};
}

/// An effective-dated rate. Rows are added, never edited once an entry
/// uses them (a trigger refuses it).
@DataClassName('BillingRateRecord')
@TableIndex(name: 'billing_rates_client', columns: {#clientId})
class BillingRates extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get engagementId => integer().nullable().references(
    Engagements,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get contractId => integer().nullable().references(
    Contracts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get projectId => integer().nullable().references(
    ContractProjects,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// `day`, `hour`, `retainer` or `fixed`.
  TextColumn get unit => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get minutesPerDay => integer().withDefault(const Constant(480))();

  /// `yyyymmdd`.
  IntColumn get effectiveFrom => integer()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => [
    "CHECK (unit IN ('day', 'hour', 'retainer', 'fixed'))",
    'CHECK (amount_minor >= 0)',
    'CHECK (minutes_per_day > 0)',
  ];
}

/// A supplier the business pays (version 88, doc 07 V1, approved by the
/// owner 2026-12-16): software, cloud, a subcontractor. Free-text supplier
/// names stay on the older rows; `vendor_id` links them here.
@DataClassName('VendorRecord')
@TableIndex(name: 'vendors_name', columns: {#name})
class Vendors extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 120)();

  /// `software`, `cloud`, `subcontractor` or `other`; null when not said.
  TextColumn get kind => text().nullable()();

  /// KRA PIN, same shape as a client's.
  TextColumn get kraPin => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get website => text().nullable()();
  TextColumn get defaultCurrency =>
      text().withLength(min: 3, max: 3).nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    "CHECK (kra_pin IS NULL OR kra_pin GLOB '[AP][0-9][0-9][0-9][0-9][0-9]"
        "[0-9][0-9][0-9][0-9][A-Z]')",
    'CHECK (kind IS NULL OR kind IN '
        "('software', 'cloud', 'subcontractor', 'other'))",
  ];
}

/// An expense the client will reimburse, kept in its original currency.
/// Recoveries are not revenue.
@DataClassName('ReimbursableExpenseRecord')
@TableIndex(name: 'reimbursable_expenses_client', columns: {#clientId})
class ReimbursableExpenses extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get contractId => integer().nullable()();
  IntColumn get engagementId => integer().nullable()();
  TextColumn get supplier => text()();
  TextColumn get supplierReference => text().nullable()();

  /// Version 88: an optional link to a vendor; [supplier] stays what was
  /// written.
  IntColumn get vendorId => integer().nullable().references(
    Vendors,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// `yyyymmdd` on the supplier's document.
  IntColumn get spentOn => integer()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get taxMinor => integer().withDefault(const Constant(0))();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();

  /// The supplier's receipt or invoice, kept as it came.
  IntColumn get receiptDocumentId => integer().nullable().references(
    DocumentFiles,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// `paid` or `unpaid` (to the supplier).
  TextColumn get paymentStatus => text().withDefault(const Constant('paid'))();
  BoolColumn get eligible => boolean().withDefault(const Constant(true))();

  /// What the client reimburses, in [reimbursedCurrency]; supplied by the
  /// person, never converted by the app.
  IntColumn get reimbursedMinor => integer().nullable()();
  TextColumn get reimbursedCurrency => text().nullable()();

  /// `supplied` (the only source so far).
  TextColumn get reimbursedSource => text().nullable()();

  /// `open`, `approved`, `rejected`; billed and reimbursed are derived.
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// Version 80 (doc 18 §8): `on_behalf` (a disbursement, never revenue)
  /// or `principal` (charged on as income). Null until the person says;
  /// nothing posts to the Books for an expense without a basis.
  TextColumn get basis => text().nullable()();

  /// Version 80: the bank or M-Pesa payment to the supplier.
  IntColumn get transactionId => integer().nullable()();

  /// Version 80 (policy 7): `included_verify` by default; never shown as
  /// an authoritative tax figure.
  TextColumn get statutoryTreatment =>
      text().withDefault(const Constant('included_verify'))();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor >= 0)',
    "CHECK (status IN ('open', 'approved', 'rejected'))",
    "CHECK (payment_status IN ('paid', 'unpaid'))",
  ];
}

/// The invoice line an expense is billed on: at most one per expense.
@DataClassName('ExpenseAllocationRecord')
@TableIndex(name: 'expense_allocations_line', columns: {#invoiceLineId})
class ExpenseAllocations extends Table {
  IntColumn get expenseId => integer().references(
    ReimbursableExpenses,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get invoiceLineId =>
      integer().references(InvoiceLines, #id, onDelete: KeyAction.cascade)();

  /// Its part of the line, in the invoice's currency.
  IntColumn get amountMinor => integer()();

  @override
  Set<Column<Object>> get primaryKey => {expenseId};
}

/// The next number of each year's invoice series (`INV-2026-047`).
@DataClassName('InvoiceSeriesRecord')
class InvoiceSeries extends Table {
  IntColumn get year => integer()();
  IntColumn get nextNumber => integer().withDefault(const Constant(1))();

  @override
  Set<Column<Object>> get primaryKey => {year};
}

/// An exchange rate as taken: 1 [fromCurrency] = [rateMicros] / 1e6
/// [toCurrency], from [source], on [onDay]. Frozen once referenced.
@DataClassName('FxSnapshotRecord')
class FxSnapshots extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get fromCurrency => text().withLength(min: 3, max: 3)();
  TextColumn get toCurrency => text().withLength(min: 3, max: 3)();
  IntColumn get rateMicros => integer()();
  IntColumn get onDay => integer()();

  /// `RateSource` name: manual, engagement, client, previous, online,
  /// statutory.
  TextColumn get source => text()();

  /// `RatePurpose` name: fees, reimbursement, settlement, statutory.
  TextColumn get purpose => text().withDefault(const Constant('fees'))();

  /// The figure as typed and whether it was typed the other way round
  /// (1 [toCurrency] = x [fromCurrency]); [rateMicros] is canonical.
  TextColumn get enteredRate => text().nullable()();
  BoolColumn get enteredInverse =>
      boolean().withDefault(const Constant(false))();

  /// The figure typed the other way round, in millionths: 1 [toCurrency]
  /// = [inverseRateMicros] / 1e6 [fromCurrency], exactly as typed (Phase 1,
  /// FX-7). Amounts convert by dividing by it, so the six-decimal
  /// [rateMicros] never stands in for it. Null unless [enteredInverse], and
  /// for snapshots kept before version 107.
  IntColumn get inverseRateMicros => integer().nullable()();

  /// When the person confirmed it (required before issue).
  DateTimeColumn get confirmedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => ['CHECK (rate_micros > 0)'];
}

/// A consultant's preferred rate for a client or an engagement, from a
/// date (doc 16 §5.1). Added, never edited: a change is a new row.
@DataClassName('PreferredFxRateRecord')
class PreferredFxRates extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get clientId => integer().nullable().references(
    Clients,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get engagementId => integer().nullable()();
  TextColumn get fromCurrency => text().withLength(min: 3, max: 3)();
  TextColumn get toCurrency => text().withLength(min: 3, max: 3)();
  IntColumn get rateMicros => integer()();
  IntColumn get effectiveFrom => integer()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => ['CHECK (rate_micros > 0)'];
}

/// A write-off of what remains on an invoice (bad debt), with a reason.
/// Reversed by dating [reversedOn]; never deleted.
@DataClassName('InvoiceWriteOffRecord')
class InvoiceWriteOffs extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get invoiceId => integer().references(Invoices, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get reason => text()();
  IntColumn get onDay => integer()();
  IntColumn get reversedOn => integer().nullable()();
  TextColumn get reversalReason => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'CHECK (length(trim(reason)) > 0)',
  ];
}

/// A credit note against an invoice.
///
/// Retiring (DB-40, doc 20 §6): nothing in the app writes or reads it.
/// It stays, unread, and is kept in the restore path; it may be dropped
/// after two releases with no reads, never before. A credit note is
/// kept as an invoice write-off (`invoice_write_offs`); a row arriving
/// here by restore or sync is not read.
@DataClassName('CreditNoteRecord')
@TableIndex(name: 'credit_notes_request', columns: {#requestId}, unique: true)
class CreditNotes extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get invoiceId => integer().references(Invoices, #id)();
  TextColumn get number => text().unique()();
  IntColumn get issuedOn => integer()();
  TextColumn get reason => text()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get amountMinor => integer()();
  TextColumn get requestId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => ['CHECK (amount_minor > 0)'];
}

/// A line of a credit note.
/// Retiring (DB-40, doc 20 §6): nothing in the app writes or reads it.
/// It stays, unread, and is kept in the restore path; it may be dropped
/// after two releases with no reads, never before.
@DataClassName('CreditNoteLineRecord')
class CreditNoteLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get creditNoteId =>
      integer().references(CreditNotes, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();

  /// `fees` or `reimbursement`.
  TextColumn get component => text()();
  IntColumn get amountMinor => integer()();
}

/// Money a client paid outside an invoice ("paid outside an invoice").
@DataClassName('ClientReceiptRecord')
class ClientReceipts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get clientId => integer().references(Clients, #id)();
  IntColumn get receivedOn => integer()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get transactionId => integer().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

/// The time entries a receipt settled; an entry is settled at most once
/// and can then never be billed.
@DataClassName('ClientReceiptEntryRecord')
class ClientReceiptEntries extends Table {
  IntColumn get receiptId =>
      integer().references(ClientReceipts, #id, onDelete: KeyAction.cascade)();
  IntColumn get hourEntryId => integer().references(HourEntries, #id)();

  @override
  Set<Column<Object>> get primaryKey => {hourEntryId};
}

/// An eTIMS invoice issued outside the app, attached as evidence. Never
/// revenue. Its reference is typed by the person, never generated.
@DataClassName('EtimsDocumentRecord')
class EtimsDocuments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get invoiceId => integer().nullable().references(
    Invoices,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get reference => text()();
  IntColumn get onDay => integer()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get documentId => integer().nullable().references(
    DocumentFiles,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// `professionalFees`, `reimbursements`, `total` or `none`.
  TextColumn get matchedComponent => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

/// One document of an invoice's package, in [position] order: a kept
/// document (originals untouched) or a generated one.
@DataClassName('InvoicePackageItemRecord')
@TableIndex(name: 'invoice_package_items_invoice', columns: {#invoiceId})
class InvoicePackageItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get invoiceId =>
      integer().references(Invoices, #id, onDelete: KeyAction.cascade)();
  IntColumn get documentId => integer().nullable().references(
    DocumentFiles,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// `invoice` or `timesheet` for generated pages.
  TextColumn get generatedKind => text().nullable()();
  IntColumn get position => integer()();
  BoolColumn get included => boolean().withDefault(const Constant(true))();

  @override
  List<String> get customConstraints => [
    'CHECK ((document_id IS NULL) <> (generated_kind IS NULL))',
  ];
}

/// A client's default package order (owner default 6), by item kind:
/// `invoice`, `timesheet`, `receipts`, `etims`.
@DataClassName('ClientPackageDefaultRecord')
class ClientPackageDefaults extends Table {
  IntColumn get clientId =>
      integer().references(Clients, #id, onDelete: KeyAction.cascade)();
  TextColumn get itemKind => text()();
  IntColumn get position => integer()();
  BoolColumn get included => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {clientId, itemKind};
}

/// Version 80 (doc 18 §6.7, policy 4): what a client has in credit with
/// the consultant, and receipts not yet applied, as an append-only list.
/// A credit is a liability: it is never released to income except by an
/// approved `release` row with a reason. The balance is the sum.
@DataClassName('ClientCreditRecord')
@TableIndex(name: 'client_credits_client', columns: {#clientId, #currency})
@TableIndex(name: 'client_credits_transaction', columns: {#transactionId})
@TableIndex(name: 'client_credits_request', columns: {#requestId}, unique: true)
class ClientCredits extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get clientId => integer().references(Clients, #id)();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// Positive adds credit (an overpayment, an unapplied receipt); negative
  /// uses it (applied to an invoice, refunded, released).
  IntColumn get amountMinor => integer()();

  /// `overpayment`, `unapplied`, `applied`, `refund`, `release`.
  TextColumn get kind => text()();
  IntColumn get invoiceId => integer().nullable()();
  IntColumn get paymentId => integer().nullable()();
  IntColumn get transactionId => integer().nullable()();

  /// `yyyymmdd`.
  IntColumn get onDay => integer()();
  TextColumn get reason => text().nullable()();

  /// For a `release` only: when the person approved it.
  DateTimeColumn get approvedAt => dateTime().nullable()();
  IntColumn get reversesId => integer().nullable()();
  TextColumn get requestId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor <> 0)',
    "CHECK (kind IN ('overpayment', 'unapplied', 'applied', 'refund', "
        "'release'))",
    "CHECK (kind <> 'release' OR (approved_at IS NOT NULL AND "
        "length(trim(coalesce(reason, ''))) > 0))",
  ];
}

// Version 81 (doc 15 §A.6, approved 2026-12-14): ledger controls, plan
// payments, tax obligations and two client-workspace gaps. One step,
// additive only.

/// One dated interest adjustment on a loan (N02, mockup 03 C): the gap
/// between what the lender says is owed and what the app holds, booked as
/// interest with a reason. Repayments are never touched; a lower lender
/// balance is never interest.
@DataClassName('DebtInterestAdjustment')
class DebtInterestAdjustments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get debtId =>
      integer().references(Debts, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get onDate => dateTime()();
  IntColumn get amountMinor => integer()();
  TextColumn get reason => text()();

  /// The evidence: what the lender said, and what the app held, that day.
  IntColumn get lenderBalanceMinor => integer()();
  IntColumn get appBalanceMinor => integer()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'CHECK (length(trim(reason)) > 0)',
  ];
}

/// One reconciliation gap as its own item (A.2.1): never netted with
/// another. A re-run updates the item for the same window.
@DataClassName('ReconciliationException')
@TableIndex(
  name: 'reconciliation_exceptions_window',
  columns: {#accountId, #periodStart, #periodEnd},
  unique: true,
)
class ReconciliationExceptions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get foundAt => dateTime()();
  DateTimeColumn get periodStart => dateTime()();
  DateTimeColumn get periodEnd => dateTime()();
  IntColumn get expectedMinor => integer()();
  IntColumn get actualMinor => integer()();
  IntColumn get gapMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// `open` (including "still waiting", with its reason), `explained`, or
  /// `written_off` ("ignore", with its reason).
  TextColumn get status => text()
      .withDefault(const Constant('open'))
      // ignore: recursive_getters
      .check(status.isIn(const ['open', 'explained', 'written_off']))();
  IntColumn get resolutionTransactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  /// The transaction whose reported balance the gap is in (version 98,
  /// audit B13): the gap's journal item, which keeps the answer when a
  /// message found later splits the window. Null only for an answer whose
  /// checkpoint is gone.
  IntColumn get checkpointId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Version 112 (Phase 2, L-4, D-19): the kept balance enquiry the gap
  /// closes on, for a gap whose later balance is an enquiry, not a
  /// transaction ([checkpointId] is then null).
  IntColumn get observationId => integer().nullable().references(
    BalanceObservations,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

/// A closed month (A.2.2). Policy (owner, 2026-12-14): post-forward. A
/// change to a closed month posts a dated correction in the open period
/// with a reference to the original; the closed month is never rewritten.
@DataClassName('PeriodClose')
class PeriodCloses extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `YYYY-MM`.
  TextColumn get period => text().withLength(min: 7, max: 7).unique()();
  DateTimeColumn get closedAt => dateTime()();
  TextColumn get closedBy => text().nullable()();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get reopenedAt => dateTime().nullable()();

  /// The month's totals at close, to show they never change.
  TextColumn get snapshotJson => text()();
}

/// A plan item marked paid without a transaction (mockup 17).
@DataClassName('PlanPayment')
class PlanPayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get recurringId =>
      integer().references(Recurring, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get dueOn => dateTime()();
  IntColumn get amountMinor => integer()();
  DateTimeColumn get paidOn => dateTime()();

  /// Null for "an account not in the app".
  IntColumn get accountId => integer().nullable()();
  TextColumn get reference => text().nullable()();
  IntColumn get proofDocumentId => integer().nullable().references(
    DocumentFiles,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get status => text()
      .withDefault(const Constant('waiting'))
      // ignore: recursive_getters
      .check(status.isIn(const ['waiting', 'matched', 'final']))();
  IntColumn get matchedTransactionId => integer().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => ['CHECK (amount_minor > 0)'];
}

/// A tax obligation (§D.2.1), computed with the pack version stored on it.
/// Every figure is a working assumption: verify with KRA.
@DataClassName('TaxObligation')
@TableIndex(
  name: 'tax_obligations_period',
  columns: {#kind, #period},
  unique: true,
)
class TaxObligations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text().check(
    // ignore: recursive_getters
    kind.isIn(const ['tot', 'vat', 'instalment', 'income', 'wht']),
  )();

  /// `YYYY-MM` or `YYYY`.
  TextColumn get period => text()();
  DateTimeColumn get dueOn => dateTime()();

  /// KES.
  IntColumn get amountMinor => integer()();
  TextColumn get packVersion => text()();
  DateTimeColumn get computedAt => dateTime()();
  DateTimeColumn get filedAt => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();

  /// Version 87: the KRA acknowledgement number given when it was marked
  /// filed (mockup 09 D); null when none was given. The filed date is
  /// [filedAt].
  TextColumn get kraAcknowledgement => text().nullable()();
}

/// A KRA payment allocated to an obligation explicitly (§D.2.2).
@DataClassName('TaxPaymentAllocation')
class TaxPaymentAllocations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get obligationId =>
      integer().references(TaxObligations, #id, onDelete: KeyAction.cascade)();
  IntColumn get amountMinor => integer()();

  @override
  List<String> get customConstraints => ['CHECK (amount_minor > 0)'];
}

/// A correction to a kept tax obligation (doc 15 §A.6, schema 86): the
/// obligation row is never rewritten. The figure owed is the latest
/// amendment's, else the obligation's own; every row stays, so a period's
/// history reads in order (who, when, why, from what to what).
@DataClassName('TaxObligationAmendment')
class TaxObligationAmendments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get obligationId =>
      integer().references(TaxObligations, #id, onDelete: KeyAction.cascade)();

  /// The figure before this amendment, KES.
  IntColumn get previousMinor => integer()();

  /// The new figure, KES.
  IntColumn get amountMinor => integer()();
  TextColumn get packVersion => text()();
  TextColumn get reason => text()();
  DateTimeColumn get amendedAt => dateTime()();
  TextColumn get amendedBy => text()();

  /// The amendment this one replaces; null for the first.
  IntColumn get supersedesId => integer().nullable().references(
    TaxObligationAmendments,
    #id,
    onDelete: KeyAction.restrict,
  )();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor >= 0)',
    'CHECK (length(trim(reason)) > 0)',
    'CHECK (length(trim(amended_by)) > 0)',
  ];
}

/// Two clients the person said are not the same (mockup 05): never
/// suggested as duplicates again. [clientA] is the lower id.
@DataClassName('ClientMergeDismissal')
class ClientMergeDismissals extends Table {
  IntColumn get clientA =>
      integer().references(Clients, #id, onDelete: KeyAction.cascade)();
  IntColumn get clientB =>
      integer().references(Clients, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get dismissedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {clientA, clientB};

  @override
  List<String> get customConstraints => ['CHECK (client_a < client_b)'];
}

/// A retainer's schedule (mockup 06 C): what each period should bill, and
/// the invoice that billed it.
@DataClassName('RetainerScheduleRow')
class RetainerSchedules extends Table {
  IntColumn get engagementId =>
      integer().references(Engagements, #id, onDelete: KeyAction.cascade)();

  /// `YYYY-MM`.
  TextColumn get period => text().withLength(min: 7, max: 7)();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get invoiceId => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {engagementId, period};

  @override
  List<String> get customConstraints => ['CHECK (amount_minor > 0)'];
}

/// One import of clients or vendors from a CSV or Excel file (version 89,
/// doc 07 V2, approved by the owner 2026-12-16). Committed in one
/// transaction; undone exactly from its rows.
@DataClassName('ImportBatchRecord')
class ImportBatches extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `clients` or `vendors`.
  TextColumn get target => text()();
  TextColumn get fileName => text()();

  /// SHA-256 of the file, to say when the same file comes again.
  TextColumn get fileHash => text()();

  /// `csv` or `xlsx`.
  TextColumn get format => text()();

  /// Field name to column index, as JSON.
  TextColumn get mappingJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get committedAt => dateTime().nullable()();
  IntColumn get added => integer().withDefault(const Constant(0))();
  IntColumn get merged => integer().withDefault(const Constant(0))();
  IntColumn get skipped => integer().withDefault(const Constant(0))();
  IntColumn get failed => integer().withDefault(const Constant(0))();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    "CHECK (target IN ('clients', 'vendors'))",
    "CHECK (format IN ('csv', 'xlsx'))",
  ];
}

/// What one row of an import did. [beforeJson] keeps the merged record's
/// earlier values so an undo restores them exactly.
@DataClassName('ImportRowRecord')
class ImportRows extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get batchId =>
      integer().references(ImportBatches, #id, onDelete: KeyAction.cascade)();
  IntColumn get rowNumber => integer()();

  /// `add`, `merge`, `skip` or `error`.
  TextColumn get action => text()();
  IntColumn get recordId => integer().nullable()();
  TextColumn get beforeJson => text().nullable()();
  TextColumn get error => text().nullable()();

  @override
  List<String> get customConstraints => [
    "CHECK (action IN ('add', 'merge', 'skip', 'error'))",
  ];
}

/// Version 101 (doc 20 §5, audits DB-1, DB-3, DB-4, DB-5, DB-7): one
/// money event and what it pays. [eventKey] is the event's one identity,
/// `transaction:<id>` for money that moved an account the app keeps (with
/// [transactionId]); each row allocates part of it to one target: an
/// invoice, a sale, a loan and so on. The live allocations of a
/// transaction never add up to more than it, and in its currency; a target
/// is allocated a given event once while live. Append-only: undoing stamps
/// [undoneAt] and keeps the row.
///
/// Created empty and read by no screen yet: the claim tables move onto it
/// one by one (doc 20 §10, phase 3).
@DataClassName('MoneyAllocationRow')
@TableIndex(name: 'money_allocations_transaction', columns: {#transactionId})
@TableIndex(name: 'money_allocations_target', columns: {#targetKind, #targetId})
class MoneyAllocations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get eventKey => text()();
  IntColumn get transactionId =>
      integer().nullable().references(Transactions, #id)();

  /// `invoice_payment`, `sale_payment`, `quick_record`, `client_credit`,
  /// `reimbursable_expense`, `tax_payment_allocation`, `client_receipt_entry`,
  /// `plan_payment`, `debt`, `lent_loan` or `loan_payment`.
  TextColumn get targetKind => text()();
  IntColumn get targetId => integer()();

  /// Above zero, in [currency].
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// The caller's key: saving again with it changes nothing.
  TextColumn get requestId => text().nullable().unique()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'CHECK (length(trim(event_key)) > 0)',
    "CHECK (transaction_id IS NULL OR event_key = 'transaction:' || "
        'transaction_id)',
    "CHECK (target_kind IN ('invoice_payment', 'sale_payment', "
        "'quick_record', 'client_credit', 'reimbursable_expense', "
        "'tax_payment_allocation', 'client_receipt_entry', 'plan_payment', "
        "'debt', 'lent_loan', 'loan_payment'))",
  ];
}

/// Version 101 (doc 20 §5, audits C3, C4): money that left one account for
/// another and has not been seen arriving: in transit, never spending and
/// never yet in the other account. One row per outflow; it ends settled by
/// the inflow that brought it, or expired or cancelled with the person's
/// word. Created empty and read by no screen yet.
@DataClassName('PendingSettlementRow')
class PendingSettlements extends Table {
  IntColumn get outflowId => integer().references(Transactions, #id)();

  /// Where it is going, when known.
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();

  /// What is in transit, above zero, in [currency].
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// `pending`, `settled`, `expired` or `cancelled`.
  TextColumn get status => text().withDefault(const Constant('pending'))();

  /// The inflow that settled it.
  IntColumn get settledById =>
      integer().nullable().references(Transactions, #id)();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {outflowId};

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    "CHECK (status IN ('pending', 'settled', 'expired', 'cancelled'))",
    "CHECK ((status = 'settled') = (settled_by_id IS NOT NULL))",
    "CHECK ((status = 'pending') = (resolved_at IS NULL))",
    'CHECK (settled_by_id IS NULL OR settled_by_id <> outflow_id)',
  ];
}

/// Version 101 (doc 20 §5, audits E1, E5, D15): a balance seen for an
/// account, or for a debt on a lender's statement, at a moment: printed on
/// a message ([transactionId]), on a statement ([importId]), typed by the
/// person, or an opening. Evidence only: an observation never moves money;
/// what it shows beyond the records is a [ReconciliationItems] row.
/// Created empty and read by no screen yet.
@DataClassName('BalanceObservationRow')
@TableIndex(name: 'balance_observations_account', columns: {#accountId, #at})
@TableIndex(name: 'balance_observations_debt', columns: {#debtId, #at})
class BalanceObservations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();
  IntColumn get debtId => integer().nullable().references(Debts, #id)();
  DateTimeColumn get at => dateTime()();

  /// Signed, in [currency]: what the account holds, or what the debt owes.
  IntColumn get balanceMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// `message`, `statement`, `typed`, `lender`, `opening` or (version
  /// 111, S6) `enquiry`: a balance enquiry's balance, or one a message
  /// marked not a transaction printed, kept by its [messageHash] with no
  /// transaction.
  TextColumn get kind => text()();
  IntColumn get transactionId =>
      integer().nullable().references(Transactions, #id)();
  IntColumn get importId => integer().nullable().references(Imports, #id)();
  DateTimeColumn get recordedAt => dateTime()();

  /// Version 111 (S6): the message an `enquiry` balance came from.
  TextColumn get messageHash => text().nullable()();

  /// Version 113 (Phase 3, D-22): what [balanceMinor] measures: `balance`,
  /// what the account holds or the debt owes (every row from before), or
  /// `owed`, a total owed on the account read from an enquiry, such as
  /// Fuliza's. A balance check reads only `balance` rows.
  TextColumn get measure => text()
      .withDefault(const Constant('balance'))
      // ignore: recursive_getters
      .check(measure.isIn(const ['balance', 'owed']))();

  @override
  List<String> get customConstraints => [
    'CHECK ((account_id IS NULL) != (debt_id IS NULL))',
    "CHECK (kind IN ('message', 'statement', 'typed', 'lender', 'opening', "
        "'enquiry'))",
    "CHECK (kind <> 'message' OR transaction_id IS NOT NULL)",
    "CHECK (kind <> 'statement' OR import_id IS NOT NULL)",
    "CHECK (kind <> 'enquiry' OR message_hash IS NOT NULL)",
  ];
}

/// Version 101 (doc 20 §5, audits B1, B4, B13, E1, E2, D15): one stretch
/// of an account, debt or savings pocket whose balance the records do not
/// explain, from one observed balance ([fromAt], null for the start) to the
/// next ([toAt]), and what it came to (signed, exact minor units). It is
/// posted to the journal ([journalEntryId]) only once evidence or the
/// person explains it ([resolution]); until then it stays open, never
/// income or spending. Created empty and read by no screen yet.
@DataClassName('ReconciliationItemRow')
@TableIndex(
  name: 'reconciliation_items_subject',
  columns: {#subjectKind, #subjectId, #toAt},
  unique: true,
)
class ReconciliationItems extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `account`, `debt`, `savings_pocket`, (version 104, audit FZ-1)
  /// `fuliza`, the Fuliza owed on the M-Pesa account of that id, or
  /// (version 108, NW-1) `borrowing`, money borrowed in the transaction of
  /// that id that no debt holds ("Is this one of your debts?"); and its
  /// id.
  TextColumn get subjectKind => text()();
  IntColumn get subjectId => integer()();
  DateTimeColumn get fromAt => dateTime().nullable()();
  DateTimeColumn get toAt => dateTime()();

  /// The observed balance it ends at, when one is kept.
  IntColumn get toObservationId =>
      integer().nullable().references(BalanceObservations, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();

  /// Version 104 (FZ-1): what the person said the subject held or owed,
  /// when the item comes from their answer and no balance observation can
  /// keep it, as for Fuliza owed. Null otherwise.
  IntColumn get statedMinor => integer().nullable()();

  /// `open`, `resolved` or `dismissed`.
  TextColumn get status => text().withDefault(const Constant('open'))();

  /// What explained it, once resolved: `interest`, `fee`,
  /// `missing_transaction`, `correction` or `opening`.
  TextColumn get resolution => text().nullable()();

  /// `evidence` or `person`: who explained it.
  TextColumn get resolvedBy => text().nullable()();
  IntColumn get journalEntryId =>
      integer().nullable().references(JournalEntries, #id)();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor <> 0)',
    "CHECK (subject_kind IN ('account', 'debt', 'savings_pocket', "
        "'fuliza', 'borrowing'))",
    "CHECK (status IN ('open', 'resolved', 'dismissed'))",
    "CHECK (resolution IS NULL OR resolution IN ('interest', 'fee', "
        "'missing_transaction', 'correction', 'opening'))",
    "CHECK (resolved_by IS NULL OR resolved_by IN ('evidence', 'person'))",
    "CHECK ((status = 'resolved') = (resolution IS NOT NULL AND "
        'resolved_by IS NOT NULL))',
    "CHECK (status = 'resolved' OR journal_entry_id IS NULL)",
    "CHECK ((status = 'open') = (resolved_at IS NULL))",
    'CHECK (from_at IS NULL OR from_at < to_at)',
  ];
}

// ---------------------------------------------------------------------------
// Version 102, Phase D4 (DB-42, DB-43, C7): money facts held in
// `app_settings` blobs move into tables of their own. Each setting they
// came from is still written beside them for one release, so a file taken
// back to the version before still reads what it always read; nothing reads
// the settings any more.

/// The one exact, dated store of exchange rates the app fetched (DB-42,
/// C7): each rate an exact ratio of two integers ([rateNumerator] over
/// [rateDenominator]), never a float. One [base] unit buys that ratio of
/// [currency]. A [kind] `day` row is a local day's rates, the first fetched
/// that day, which amounts from that day convert at (they replace what
/// `rate_snapshots` kept, which is still written); a `latest` row is the
/// latest rates fetched on [day] (what the `currency.rates` setting kept),
/// and the newest day's stand for today. Rows are added, never edited,
/// except that a later fetch on the same day replaces that day's `latest`.
@DataClassName('DatedRateRow')
@TableIndex(
  name: 'dated_rates_key',
  columns: {#kind, #day, #base, #currency},
  unique: true,
)
class DatedRates extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `day` or `latest`.
  TextColumn get kind => text()();

  /// The local date, as `2026-11-03`.
  TextColumn get day => text().withLength(min: 10, max: 10)();
  TextColumn get base => text().withLength(min: 3, max: 3)();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  IntColumn get rateNumerator => integer()();
  IntColumn get rateDenominator => integer()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  List<String> get customConstraints => [
    "CHECK (kind IN ('day', 'latest'))",
    'CHECK (rate_numerator > 0)',
    'CHECK (rate_denominator > 0)',
  ];
}

/// The rates the person set for a currency (DB-42): one [base] unit buys
/// [rateNumerator] over [rateDenominator] of [currency], an exact ratio.
/// They take precedence over fetched rates. What the `currency.settings`
/// setting kept under `ownRates`, which is still written.
@DataClassName('OwnRateRow')
class OwnRates extends Table {
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  TextColumn get base => text().withLength(min: 3, max: 3)();
  IntColumn get rateNumerator => integer()();
  IntColumn get rateDenominator => integer()();

  /// When the person set it; null for one kept from before version 102.
  DateTimeColumn get setAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {currency};

  @override
  List<String> get customConstraints => [
    'CHECK (rate_numerator > 0)',
    'CHECK (rate_denominator > 0)',
  ];
}

/// The person's answer to "Was this a move between your accounts?" for
/// every move from one sender ([senderKey], see `moveSenderKey`): Yes
/// ([yes] true) or No (DB-43). What the `ledger.ownMoveAnswers` setting
/// kept, which is still written.
@DataClassName('OwnMoveAnswerRow')
class OwnMoveAnswers extends Table {
  TextColumn get senderKey => text()();
  BoolColumn get yes => boolean()();

  /// When the person answered; null for one kept from before version 102.
  DateTimeColumn get answeredAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {senderKey};
}

/// An unpaid bill a closed month carried into the next one's plan (DB-43),
/// as Plan tracks it: [frozenMinor], what it was when the month froze or
/// the person last set it (it never goes above this), and [leftMinor],
/// what Plan last left it at (0 once taken out, when [budgetItemId] is
/// null). [position] keeps the order Plan works through them in. What the
/// `plan.carried_arrears` setting kept as JSON, which is still written.
@DataClassName('CarriedArrearRow')
class CarriedArrears extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get position => integer()();

  /// The month whose plan it is in, as `yyyymm`: the one after the closed
  /// month.
  IntColumn get month => integer()();
  TextColumn get name => text()();
  IntColumn get categoryId => integer().nullable()();

  /// Its plan item; null while Plan has taken it out. Not a foreign key:
  /// an item the person deleted is told apart from one Plan took out by
  /// this id staying set.
  IntColumn get budgetItemId => integer().nullable()();
  IntColumn get frozenMinor => integer()();
  IntColumn get leftMinor => integer()();
}

/// A goal kept aside ("Keep it aside" on the goal), with what the person
/// answered after a dip (DB-43): [gapMinor], what they chose to leave out
/// of what is kept aside, and [seenDipMinor], the dip they answered. A note
/// in the app, never a bank lock. What the `goals.keptAside` setting kept,
/// which is still written.
@DataClassName('KeptAsideRow')
class KeptAsideGoals extends Table {
  IntColumn get goalId => integer()();
  IntColumn get gapMinor => integer().withDefault(const Constant(0))();
  IntColumn get seenDipMinor => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {goalId};

  @override
  List<String> get customConstraints => [
    'CHECK (gap_minor >= 0)',
    'CHECK (seen_dip_minor >= 0)',
  ];
}

/// A likely match the person said is not the same payment (DB-19, DB-20,
/// DB-1, DB-2): [kind] `plan_payment` for a bill marked paid and a
/// transaction ("Same payment?" No), `hand_repayment` for a loan repayment
/// typed by hand and a transaction ("Same repayment?" No). That pair is
/// never offered again; both keep counting. What the `plan.notSamePayment`
/// and `debts.notSameRepayment` settings kept, which are still written.
@DataClassName('DismissedMatchRow')
class DismissedMatches extends Table {
  TextColumn get kind => text()();

  /// The plan payment's or the hand repayment's id.
  IntColumn get recordId => integer()();
  IntColumn get transactionId => integer()();

  /// When the person answered; null for one kept from before version 102.
  DateTimeColumn get answeredAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {kind, recordId, transactionId};

  @override
  List<String> get customConstraints => [
    "CHECK (kind IN ('plan_payment', 'hand_repayment'))",
  ];
}

/// Version 103, D1 (DB-41, A13, C1; doc 20 §5): the one record of what
/// keeps a message, a statement line or a pair from coming back, whichever
/// table it was kept in: `set_aside` (a message set aside, by its hash),
/// `moved` (moved to another space, by account and dedupe key),
/// `tombstone` (deleted, by its identity), `deleted` (Recently deleted,
/// with [snapshotJson]) and `declined_pair` (an own transfer the person
/// unmatched). [key] names each once.
///
/// The five tables it folds stay and are still written: triggers keep
/// this table in step with every write to them, and the readers read it.
@DataClassName('EvidenceRow')
@TableIndex(name: 'evidence_message', columns: {#messageHash})
@TableIndex(name: 'evidence_twin', columns: {#twinMessageHash})
@TableIndex(name: 'evidence_kind_transaction', columns: {#kind, #transactionId})
@TableIndex(name: 'evidence_receipt', columns: {#accountId, #receiptNo})
class Evidence extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text()();
  TextColumn get key => text().unique()();

  /// The transaction it names (no reference: the evidence outlives it),
  /// and for a declined pair its inflow.
  IntColumn get transactionId => integer().nullable()();
  IntColumn get pairTransactionId => integer().nullable()();
  IntColumn get accountId => integer().nullable()();
  TextColumn get messageHash => text().nullable()();
  TextColumn get twinMessageHash => text().nullable()();
  TextColumn get dedupeKey => text().nullable()();
  TextColumn get receiptNo => text().nullable()();
  IntColumn get amountMinor => integer().nullable()();
  TextColumn get direction => text().nullable()();
  TextColumn get transactionKind => text().nullable()();
  DateTimeColumn get occurredAt => dateTime().nullable()();

  /// The space a moved payment went to.
  TextColumn get spaceId => text().nullable()();

  /// What Recently deleted keeps of a deletion, as JSON.
  TextColumn get snapshotJson => text().nullable()();

  /// When it was kept (a deletion's time), where known.
  DateTimeColumn get recordedAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    "CHECK (kind IN ('set_aside', 'moved', 'tombstone', 'deleted', "
        "'declined_pair'))",
  ];
}

/// Version 109 (Phase 1, S3; audits SB-6b, SB-6c, SB-9): how much of a
/// payment went to which bill. A bill is paid by what is placed on it, so
/// two bills in one category no longer share one pot. One payment can
/// cover several bills and a bill can take several payments; a payment
/// can pay a bill due in another month. Undo keeps the row and sets
/// [undoneAt]; nothing is deleted.
///
/// The bill is a recurring bill on one due date, or a budget item (a
/// one-off or carried arrears) for its month. Marking a bill paid without
/// a transaction stays in plan_payments.
@DataClassName('BillAllocation')
@TableIndex(name: 'bill_allocations_transaction', columns: {#transactionId})
@TableIndex(name: 'bill_allocations_recurring', columns: {#recurringId, #dueOn})
@TableIndex(name: 'bill_allocations_item', columns: {#budgetItemId})
class BillAllocations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get recurringId => integer().nullable().references(
    Recurring,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// The recurring bill's due date this pays; null for a budget item.
  DateTimeColumn get dueOn => dateTime().nullable()();
  IntColumn get budgetItemId => integer().nullable().references(
    BudgetItems,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Above zero, in [currency].
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text().withLength(min: 3, max: 3)();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => [
    'CHECK (amount_minor > 0)',
    'CHECK ((recurring_id IS NULL) <> (budget_item_id IS NULL))',
    'CHECK (recurring_id IS NULL OR due_on IS NOT NULL)',
  ];
}

/// Version 110 (Phase 1, S4): a transaction's values just before each edit,
/// for its history and for Undo. [before] holds the edited fields as JSON.
/// Undo puts them back and sets [undoneAt]; nothing is deleted until the
/// transaction itself is purged, 30 days after it is deleted. No reference
/// to the transaction: its history outlives a delete and a restore.
@DataClassName('TransactionVersion')
@TableIndex(name: 'transaction_versions_transaction', columns: {#transactionId})
class TransactionVersions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId => integer()();
  TextColumn get before => text()();

  /// Who changed it (`person`, or the app step) and from where.
  TextColumn get changedBy => text()();
  TextColumn get source => text()();
  DateTimeColumn get changedAt => dateTime()();
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  List<String> get customConstraints => ['CHECK (json_valid(before))'];
}
