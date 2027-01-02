import 'package:drift/drift.dart';

import '../../domain/books/adjustment_postings.dart';
import '../../domain/books/book_account.dart';
import '../../domain/books/books.dart';
import '../../domain/ledger/ledger_entry.dart';
import '../../domain/ledger/ledger_role.dart';
import '../../domain/spaces/space.dart';
import '../../domain/spaces/space_categories.dart';
import '../database/app_database.dart';
import 'accounts_repository.dart';
import 'added_interest_reader.dart';
import 'app_settings_repository.dart';
import 'debts_repository.dart';
import 'journal_fingerprint.dart';
import 'lending_repository.dart';
import 'loan_ledger.dart' as loans;
import 'plan_payments_repository.dart';
import 'quick_records_repository.dart';
import 'sales_repository.dart';
import 'stock_repository.dart';
import 'tax_repository.dart';
import 'transactions_repository.dart';

/// What the space journal takes from records other than a transaction's
/// own entry: stock bought to sell, interest paid by hand, what was owed
/// before the records (a business only), credit sales, credit purchases,
/// stock moves, withheld tax (a business only), loan interest
/// adjustments (and what repayments paid of them, D-40), loans repaid
/// outside messages and bills paid from outside
/// the app, as journal entries with
/// deterministic identities ([adjustmentIdentity]).
class BooksAdjustmentsJournal {
  BooksAdjustmentsJournal(this._db);

  final AppDatabase _db;

  /// Every table the entries are read from ([wanted]).
  static const dependencies = [
    'categories',
    'sales',
    'sale_payments',
    'invoices',
    'quick_records',
    'stock_moves',
    'withheld_taxes',
    'debts',
    'debt_interest_adjustments',
    'loan_payments',
    'money_allocations',
    'lent_loans',
    'accounts',
    'plan_payments',
    'recurring',
    // A one-off ticked paid posts what its transactions did not pay, as
    // Plan reads it with the payments placed on bills (SB-16, D-20).
    'budget_items',
    'bill_allocations',
  ];

  /// Where the app notes whether the open space is a Business
  /// ([noteActiveSpace]).
  static const activeBusinessKey = loans.activeBusinessKey;

  /// Notes whether the space open on this database is a Business. Withheld
  /// tax always posted in a Business space by the open space's kind; an
  /// older database never marked with its kind ([AppDatabase.spaceKind]
  /// reads Personal) keeps its withheld tax this way. Writes only when it
  /// changed, and then tells the money views: what withheld tax posts has
  /// changed, and the settings alone refresh none (`FinancialTables`).
  static Future<void> noteActiveSpace(AppDatabase db, SpaceKind kind) async {
    final settings = DriftAppSettingsRepository(db);
    final business = kind == SpaceKind.business;
    final before = await settings.readJson(activeBusinessKey);
    if (before?['business'] == business) return;
    await settings.writeJson(activeBusinessKey, {'business': business});
    db.notifyUpdates({TableUpdate.onTable(db.withheldTaxes)});
  }

  /// Whether withheld tax posts: the database is marked Business, or the
  /// space open on it is one.
  Future<bool> _business() => loans.booksAreBusiness(_db);

  /// A fingerprint of everything [wanted] depends on.
  Future<String> signature() async => tablesFingerprint(
    _db,
    dependencies,
    extra: [
      'kind=${(await _db.spaceKind()).name}',
      'business=${await _business()}',
      // Repayments by hand post only for a loan whose money moved through
      // an account, and lent loans count them against what was paid in.
      for (final r in await _loanLinks())
        '${r.id} ${r.debtId} ${r.lentLoanId} ${r.direction.name} '
            '${r.amountMinor} ${r.occurredAt.toIso8601String()} '
            // What a repayment's interest part paid of interest a lender
            // added turns on its interest part and what it is (D-40).
            '${r.interestPartMinor} ${r.kind?.name} ${r.currency} '
            '${r.transferPairId} ${r.transferAccountId}',
      // Stock bought to sell is read from its transactions, which change
      // far more often than the rest: their entries stand for them.
      for (final e in await _restockEntries())
        '${e.id} ${e.occurredAt.toIso8601String()} ${e.amountMinor} '
            '${e.currency} ${e.direction.name} ${e.categoryId} '
            '${roleOf(e).name}',
      // Whether a bill marked paid was paid outside the app turns on the
      // transactions found for it, which the tables above do not hold.
      for (final e in await _outsidePayments())
        'outside ${e.id} ${e.occurredAt.toIso8601String()} ${e.amountMinor} '
            '${e.categoryId}',
      // A loan repaid outside messages is the person's answer on a debt
      // item, which the tables above do not hold.
      for (final c in await loans.loanCorrections(_db))
        'corrected ${c.itemId} ${c.at.toIso8601String()} ${c.amountMinor} '
            '${c.currency}',
    ],
  );

  /// Bills marked paid with no transaction found for them.
  Future<List<LedgerEntry>> _outsidePayments() =>
      PlanPaymentsRepository(_db)
          .outsidePayments(from: DateTime.utc(1970), to: DateTime.utc(9999));

  /// The transactions of stock bought to sell, as the books read them.
  Future<List<LedgerEntry>> _restockEntries() async {
    final ids = await DriftQuickRecordsRepository(_db).restockTransactions();
    if (ids.isEmpty) return const [];
    // In each transaction's own currency: the books convert them when
    // read, as they convert transactions (see `JournalRepository.entries`).
    return DriftTransactionsRepository(
      _db,
    ).ledgerEntries(from: DateTime.utc(1970), to: DateTime.utc(9999), ids: ids);
  }

  /// The transactions linked to a debt or a lent loan.
  Future<List<TransactionRecord>> _loanLinks() =>
      (_db.select(_db.transactions)
            ..where((t) => t.debtId.isNotNull() | t.lentLoanId.isNotNull())
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();

  /// The principal of each loan repayment recorded by hand, posted as
  /// money from outside the app: each hand record whose live allocation
  /// (`money_allocations`, D2) names no transaction. One linked to the
  /// transaction that carried it is that transaction's note: the
  /// transaction posts it, once (DB-1, DB-2).
  ///
  /// In a Personal space every loan with a sub-ledger takes its hand
  /// repayments ([loans.subLedgerLoans]): each opens in the journal (D14).
  /// Otherwise, as before D2, only a loan whose money the journal holds
  /// does: a debt borrowed into an account, or money lent from one. What
  /// lent loans count is what Lent and borrowed counts ([lentRepaid]). A
  /// business customer's payment taken off what they owe ("Got paid") is
  /// its transaction's, never one by hand.
  Future<List<HandRepayment>> _handRepayments() async {
    final links = await _loanLinks();
    final ledgers = await loans.subLedgerLoans(_db);
    final borrowedInto = {
      ...ledgers.debts.keys,
      for (final t in links)
        if (t.debtId != null && t.direction == TransactionDirection.inflow)
          t.debtId!,
    };
    final lentFrom = {
      ...ledgers.lent.keys,
      for (final t in links)
        if (t.lentLoanId != null && t.direction == TransactionDirection.outflow)
          t.lentLoanId!,
    };
    if (borrowedInto.isEmpty && lentFrom.isEmpty) return const [];
    final debts = {for (final d in await _db.select(_db.debts).get()) d.id: d};
    final lentLoans = {
      for (final l in await _db.select(_db.lentLoans).get()) l.id: l,
    };
    final gotPaid = {
      for (final row
          in await _db
              .customSelect(
                'SELECT lp.id FROM loan_payments lp '
                'JOIN lent_loans l ON l.id = lp.lent_loan_id '
                'JOIN quick_records q ON lower(trim(q.party)) = '
                'lower(trim(l.person)) '
                "AND q.kind = 'gotPaid' "
                'JOIN transactions t ON t.id = q.transaction_id '
                'AND t.occurred_at = lp.paid_on',
                readsFrom: {
                  _db.loanPayments,
                  _db.lentLoans,
                  _db.quickRecords,
                  _db.transactions,
                },
              )
              .get())
        row.read<int>('id'),
    };
    final repaid = (await lentRepaid(_db)).byHandPayment;
    return [
      for (final p
          in await (_db.select(_db.loanPayments)
                ..where((p) => loans.paidFromOutside(_db, p))
                ..orderBy([
                  (p) => OrderingTerm.asc(p.paidOn),
                  (p) => OrderingTerm.asc(p.id),
                ]))
              .get())
        if (p.debtId case final id? when borrowedInto.contains(id))
          HandRepayment(
            paymentId: p.id,
            at: p.paidOn,
            currency: debts[id]!.currency,
            amountMinor:
                p.amountMinor -
                (p.interestPartMinor ?? 0).clamp(0, p.amountMinor),
            toYou: false,
          )
        else if (p.lentLoanId case final id?
            when lentFrom.contains(id) && !gotPaid.contains(p.id))
          HandRepayment(
            paymentId: p.id,
            at: p.paidOn,
            currency: lentLoans[id]!.currency,
            amountMinor: repaid[p.id] ?? 0,
            toYou: true,
          ),
    ];
  }

  /// Each loan's opening (D14): in a Personal space, what each loan with a
  /// sub-ledger ([loans.subLedgerLoans]) stood at beyond what its own
  /// transactions borrowed or lent, as the journal posts them. A debt
  /// opens with its starting balance, less the Borrowed its linked money
  /// in posted, dated when the books start (or at the debt's first record,
  /// or its stated balance's day, if earlier); money lent opens with its
  /// amount, less the Owed to you its linked money out posted, on the day
  /// it was lent. Nothing when its transactions already hold it all.
  Future<List<LoanOpening>> _loanOpenings(
    Map<int, BookCategory> categories,
  ) async {
    final ledgers = await loans.subLedgerLoans(_db);
    if (ledgers.debts.isEmpty && ledgers.lent.isEmpty) return const [];
    final links = await _loanLinks();
    final entries = {
      for (final e in await DriftTransactionsRepository(_db).ledgerEntries(
        from: DateTime.utc(1970),
        to: DateTime.utc(9999),
        ids: {for (final t in links) t.id},
      ))
        e.id: e,
    };
    final borrowed = <int, int>{};
    final lentOut = <int, int>{};
    final firstOn = <int, DateTime>{};
    void first(int debt, DateTime at) {
      final was = firstOn[debt];
      if (was == null || at.isBefore(was)) firstOn[debt] = at;
    }

    for (final t in links) {
      final e = entries[t.id];
      if (t.debtId case final debt? when ledgers.debts.containsKey(debt)) {
        first(debt, t.occurredAt);
        if (e != null &&
            t.direction == TransactionDirection.inflow &&
            e.currency == ledgers.debts[debt]) {
          for (final l in postEntry(e, categories: categories).lines) {
            if (l.account == BookAccount.borrowed) {
              borrowed[debt] = (borrowed[debt] ?? 0) - l.amountMinor;
            }
          }
        }
      }
      if (t.lentLoanId case final loan?
          when ledgers.lent.containsKey(loan) &&
              t.direction == TransactionDirection.outflow &&
              e != null &&
              e.currency == ledgers.lent[loan]) {
        for (final l in postEntry(e, categories: categories).lines) {
          if (l.account == BookAccount.owedToYou) {
            lentOut[loan] = (lentOut[loan] ?? 0) + l.amountMinor;
          }
        }
      }
    }
    for (final p in await (_db.select(
      _db.loanPayments,
    )..where((p) => p.debtId.isNotNull())).get()) {
      if (ledgers.debts.containsKey(p.debtId)) first(p.debtId!, p.paidOn);
    }
    for (final a in await _db.select(_db.debtInterestAdjustments).get()) {
      if (ledgers.debts.containsKey(a.debtId)) first(a.debtId, a.onDate);
    }
    final start = await _booksStart();
    return [
      for (final d in await (_db.select(
        _db.debts,
      )..orderBy([(d) => OrderingTerm.asc(d.id)])).get())
        if (ledgers.debts.containsKey(d.id))
          LoanOpening(
            loanId: d.id,
            at: [
              start,
              ?firstOn[d.id],
              ?d.balanceAsOf,
            ].reduce((a, b) => a.isBefore(b) ? a : b),
            currency: d.currency,
            amountMinor: d.startingBalanceMinor - (borrowed[d.id] ?? 0),
            toYou: false,
          ),
      for (final l in await (_db.select(
        _db.lentLoans,
      )..orderBy([(l) => OrderingTerm.asc(l.id)])).get())
        if (ledgers.lent.containsKey(l.id))
          LoanOpening(
            loanId: l.id,
            at: l.lentOn,
            currency: l.currency,
            amountMinor: l.amountMinor - (lentOut[l.id] ?? 0),
            toYou: true,
          ),
    ];
  }

  /// When the books start: the earliest account opening.
  Future<DateTime> _booksStart() async {
    final accounts = await DriftAccountsRepository(_db)
        .openings(betweenSpaces: true);
    return accounts.isEmpty
        ? DateTime.utc(1970)
        : accounts
              .map((a) => a.openingDate)
              .reduce((a, b) => a.isBefore(b) ? a : b);
  }

  /// The entries wanted now, in a fixed order.
  Future<List<JournalEntry>> wanted() async {
    final categories = await _db.select(_db.categories).get();
    final sales = categories
        .where((c) => c.key == salesCategoryKey)
        .firstOrNull;
    final business = await _business();
    final byId = <int, BookCategory>{
      for (final c in categories) c.id: (key: c.key, type: c.type),
    };
    return adjustmentEntries(
      categories: byId,
      credits: sales == null
          ? const []
          : await DriftSalesRepository(_db)
                .creditSales(salesCategoryId: sales.id),
      purchases: await DriftQuickRecordsRepository(_db).creditPurchases(),
      stock: await DriftStockRepository(_db).stockEntries(),
      withheld: business
          ? await DriftTaxRepository(_db).bookEntries()
          : const [],
      interestAdjustments: await DriftDebtsRepository(_db).interestPostings(),
      interestCleared: (await readAddedInterest(_db)).cleared,
      restocks: await _restockEntries(),
      handInterest: await handPaymentInterest(
        _db,
        from: DateTime.utc(1970),
        to: DateTime.utc(9999),
      ),
      handRepayments: await _handRepayments(),
      // Only a business keeps customers and suppliers in its books.
      owedBefore: business
          ? await DriftQuickRecordsRepository(_db)
                .owedBefore(suppliersAt: await _booksStart())
          : const [],
      outsidePayments: await _outsidePayments(),
      loanOpenings: business ? const [] : await _loanOpenings(byId),
      loanCorrections: business ? const [] : await loans.loanCorrections(_db),
    );
  }
}
