import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../domain/books/books.dart';
import '../../domain/debts/debt.dart';
import '../../domain/debts/family_loan.dart';
import '../../domain/debts/loan_reconciliation.dart';
import '../../domain/debts/next_due.dart';
import '../../domain/debts/repayment_matcher.dart';
import '../../domain/payees/payee_identifier.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'added_interest_reader.dart';
import 'debt_cascade.dart';
import 'journal_repository.dart';
import 'loan_ledger.dart';
import 'transactions_repository.dart';

/// Debts, their agreed instalments and the repayments linked to them.
abstract interface class DebtsRepository {
  Future<int> add(DebtsCompanion debt);

  /// Adds a debt as the person typed it, with [startingBalanceMinor] owed.
  Future<int> addDetails(
    DebtDetails details, {
    required int startingBalanceMinor,
  });

  /// Adds money borrowed from [lender], a family member or friend.
  Future<int> addFamilyLoan({
    required String lender,
    required int startingBalanceMinor,
  });

  /// Changes a debt's details, such as its lender, rate or minimum.
  Future<void> update(int debtId, DebtsCompanion changes);

  /// Saves [details] as the person typed them for [debtId].
  Future<void> updateDetails(int debtId, DebtDetails details);

  Future<void> remove(int debtId);

  /// Repayment bills whose loan is gone, to ask the person about.
  Future<List<({int id, String name})>> leftoverRepayments();

  /// Deletes the leftover repayment bill [billId] and its parts.
  Future<void> removeLeftoverRepayment(int billId);

  /// Sets when [debtId]'s next instalment is due, as the person typed it on
  /// [setAt], or clears it. A repayment message after [setAt] replaces it.
  Future<void> setNextDue(int debtId, CalendarDate? date, DateTime setAt);

  /// Records a balance the user confirmed on [asOf], such as from a lender
  /// statement. Repayments after it come off it.
  Future<void> confirmBalance(int debtId, int balanceMinor, DateTime asOf);

  /// Replaces the instalments agreed on a family or friend loan.
  Future<void> setInstalments(int debtId, Iterable<DebtInstalment> agreed);

  /// Stores the user's own payoff order; debts left out lose their place.
  Future<void> setCustomOrder(List<int> debtIds);

  Future<List<int>> customOrder();

  /// Links a transaction to the debt it repays, once the user confirms.
  Future<void> linkRepayment(int transactionId, int debtId);

  /// Records that [interestMinor] of repayment [transactionId] paid
  /// interest (audit PF-02): spending under Loan interest, never off what
  /// is owed. Null clears it, so the whole repayment is principal again.
  /// Throws [ArgumentError] when it is negative or more than the payment.
  Future<void> setInterestPart(int transactionId, int? interestMinor);

  /// As [setInterestPart], for payment [paymentId] recorded by hand.
  Future<void> setHandPaymentInterest(int paymentId, int? interestMinor);

  /// Records a payment made by hand, such as cash handed to a relative, that
  /// no message shows. [interestMinor] of it paid interest, as on the loan
  /// statement; null for all principal. Throws [ArgumentError] when it is
  /// negative or more than the payment.
  Future<void> recordPayment(
    int debtId,
    DateTime paidAt,
    int amountMinor, {
    int? interestMinor,
  });

  /// What was first owed on each debt, by id.
  Future<Map<int, int>> startingBalances();

  /// What came off debts in `[from, to)`, linked or recorded by hand: the
  /// principal, since interest parts (audit PF-02) never came off what was
  /// owed, and interest paid off what a lender had added to the debt,
  /// which had (D-40).
  Future<int> repaidBetween(DateTime from, DateTime to);

  /// [repaidBetween] by the currency of the debt repaid, so net worth
  /// never adds one currency's units to another's (audit E12).
  /// Principal repaid between [from] and [to], by currency, leaving out
  /// the debts in [excluding].
  Future<Map<String, int>> repaidBetweenByCurrency(
    DateTime from,
    DateTime to, {
    Set<int> excluding = const {},
  });

  /// Links debt [debtId] to the account it is owed on, or unlinks it with
  /// null (NW-2, NW-3).
  Future<void> setAccount(int debtId, int? accountId);

  /// Every debt with what is owed now: the confirmed balance, or else the
  /// starting balance, less the repayments linked since. Family loans carry
  /// the instalments still to pay as of [today].
  Future<List<Debt>> debts({required CalendarDate today});

  /// The person's answer to "Repaid outside messages?" for debt [debtId]'s
  /// open gap ([Debt.gapItemId]), on [at]: Yes brings their records to the
  /// lender's figure with a dated correction; No keeps the lender's figure
  /// and the records beside it ([answerDebtGap]).
  Future<void> answerGap(
    int debtId, {
    required bool repaidOutside,
    required DateTime at,
  });

  /// Where a family or friend loan stands. Null for an unknown debt.
  Future<FamilyLoanStatus?> familyStatus(int debtId, CalendarDate today);

  /// Suggests which debt each unlinked payment in `[from, to)` repays.
  Future<List<RepaymentSuggestion>> repaymentSuggestions({
    required DateTime from,
    required DateTime to,
    required CalendarDate today,
  });
}

class DriftDebtsRepository implements DebtsRepository {
  DriftDebtsRepository(this._db);

  final AppDatabase _db;

  @override
  Future<int> add(DebtsCompanion debt) => _db
      .into(_db.debts)
      .insert(
        debt.currency.present
            ? debt
            : debt.copyWith(currency: Value(BaseCurrency.code)),
      );

  @override
  Future<int> addDetails(
    DebtDetails details, {
    required int startingBalanceMinor,
  }) => add(
    _typed(details).copyWith(startingBalanceMinor: Value(startingBalanceMinor)),
  );

  @override
  Future<int> addFamilyLoan({
    required String lender,
    required int startingBalanceMinor,
  }) => add(
    DebtsCompanion.insert(
      lender: lender,
      type: DebtType.family,
      startingBalanceMinor: startingBalanceMinor,
      isFormal: const Value(false),
    ),
  );

  @override
  Future<void> update(int debtId, DebtsCompanion changes) =>
      (_db.update(_db.debts)..where((d) => d.id.equals(debtId))).write(changes);

  @override
  Future<void> updateDetails(int debtId, DebtDetails details) =>
      update(debtId, _typed(details));

  /// What the debt sheet changes, as stored.
  static DebtsCompanion _typed(DebtDetails d) => DebtsCompanion(
    lender: Value(d.lender),
    type: Value(d.type),
    annualRateBasisPoints: Value(d.annualRateBasisPoints),
    minimumPaymentMinor: Value(d.minimumPaymentMinor),
    isFormal: Value(d.isFormal),
    // Reducing balance is kept as null, as for loans from before.
    interestMethod: Value(
      d.interestMethod == InterestMethod.flat ? InterestMethod.flat : null,
    ),
  );

  @override
  Future<void> remove(int debtId) =>
      _db.transaction(() => removeDebtAndLinks(_db, debtId));

  @override
  Future<List<({int id, String name})>> leftoverRepayments() async => [
    for (final b in await leftoverRepaymentBills(_db)) (id: b.id, name: b.name),
  ];

  @override
  Future<void> removeLeftoverRepayment(int billId) =>
      (_db.delete(_db.recurring)..where((r) => r.id.equals(billId))).go();

  @override
  Future<void> setNextDue(int debtId, CalendarDate? date, DateTime setAt) =>
      (_db.update(_db.debts)..where((d) => d.id.equals(debtId))).write(
        DebtsCompanion(
          nextDueDay: Value(date == null ? null : dayKey(date)),
          nextDueSetAt: Value(date == null ? null : setAt),
          nextDueTransactionId: const Value(null),
        ),
      );

  @override
  Future<void> confirmBalance(int debtId, int balanceMinor, DateTime asOf) =>
      _db.transaction(() async {
        await (_db.update(_db.debts)..where((d) => d.id.equals(debtId))).write(
          DebtsCompanion(
            balanceMinor: Value(balanceMinor),
            balanceAsOf: Value(asOf),
          ),
        );
        // A stated balance is evidence (D2): an observation, never a
        // posting. The debt row keeps it too, for the register's
        // cross-check and an older version of the app.
        await observeDebtBalance(
          _db,
          debtId: debtId,
          balanceMinor: balanceMinor,
          at: asOf,
        );
      });

  @override
  Future<void> setInstalments(int debtId, Iterable<DebtInstalment> agreed) =>
      _db.transaction(() async {
        await (_db.delete(
          _db.debtInstalments,
        )..where((i) => i.debtId.equals(debtId))).go();
        for (final instalment in agreed) {
          await _db
              .into(_db.debtInstalments)
              .insert(
                DebtInstalmentsCompanion.insert(
                  debtId: debtId,
                  dueDate: instalment.dueDate.startInstant,
                  amountMinor: instalment.amountMinor,
                ),
              );
        }
      });

  @override
  Future<void> setCustomOrder(List<int> debtIds) => _db.transaction(() async {
    await _db
        .update(_db.debts)
        .write(const DebtsCompanion(customOrder: Value(null)));
    for (var i = 0; i < debtIds.length; i++) {
      await (_db.update(_db.debts)..where((d) => d.id.equals(debtIds[i])))
          .write(DebtsCompanion(customOrder: Value(i)));
    }
  });

  @override
  Future<List<int>> customOrder() async {
    final rows =
        await (_db.select(_db.debts)
              ..where((d) => d.customOrder.isNotNull())
              ..orderBy([(d) => OrderingTerm.asc(d.customOrder)]))
            .get();
    return [for (final r in rows) r.id];
  }

  @override
  Future<void> linkRepayment(int transactionId, int debtId) =>
      (_db.update(_db.transactions)..where((t) => t.id.equals(transactionId)))
          .write(TransactionsCompanion(debtId: Value(debtId)));

  @override
  Future<void> setInterestPart(int transactionId, int? interestMinor) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(transactionId))).getSingle();
        _checkInterest(interestMinor, row.amountMinor);
        await (_db.update(
          _db.transactions,
        )..where((t) => t.id.equals(transactionId))).write(
          TransactionsCompanion(interestPartMinor: Value(interestMinor)),
        );
      });

  @override
  Future<void> setHandPaymentInterest(int paymentId, int? interestMinor) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.loanPayments,
        )..where((p) => p.id.equals(paymentId))).getSingle();
        _checkInterest(interestMinor, row.amountMinor);
        await (_db.update(
          _db.loanPayments,
        )..where((p) => p.id.equals(paymentId))).write(
          LoanPaymentsCompanion(interestPartMinor: Value(interestMinor)),
        );
      });

  @override
  Future<void> recordPayment(
    int debtId,
    DateTime paidAt,
    int amountMinor, {
    int? interestMinor,
  }) {
    _checkInterest(interestMinor, amountMinor);
    return _db
        .into(_db.loanPayments)
        .insert(
          LoanPaymentsCompanion.insert(
            debtId: Value(debtId),
            paidOn: paidAt,
            amountMinor: amountMinor,
            interestPartMinor: Value(interestMinor),
          ),
        );
  }

  @override
  Future<Map<int, int>> startingBalances() async => {
    for (final row in await _db.select(_db.debts).get())
      row.id: row.startingBalanceMinor,
  };

  @override
  Future<int> repaidBetween(DateTime from, DateTime to) async {
    var total = 0;
    for (final repayments in (await _repaymentsByDebt()).values) {
      for (final r in repayments) {
        if (!r.at.isBefore(from) && r.at.isBefore(to)) {
          total += _offDebt(r);
        }
      }
    }
    return total;
  }

  @override
  Future<Map<String, int>> repaidBetweenByCurrency(
    DateTime from,
    DateTime to, {
    Set<int> excluding = const {},
  }) async {
    final currencyOf = {
      for (final row in await _db.select(_db.debts).get()) row.id: row.currency,
    };
    final out = <String, int>{};
    for (final MapEntry(key: id, value: repayments)
        in (await _repaymentsByDebt()).entries) {
      if (excluding.contains(id)) continue;
      final currency = currencyOf[id] ?? BaseCurrency.code;
      for (final r in repayments) {
        if (!r.at.isBefore(from) && r.at.isBefore(to)) {
          out[currency] = (out[currency] ?? 0) + _offDebt(r);
        }
      }
    }
    return out;
  }

  @override
  Future<void> setAccount(int debtId, int? accountId) =>
      (_db.update(_db.debts)..where((d) => d.id.equals(debtId))).write(
        DebtsCompanion(accountId: Value(accountId)),
      );

  @override
  Future<void> answerGap(
    int debtId, {
    required bool repaidOutside,
    required DateTime at,
  }) async {
    // The items as the books stand now.
    await JournalRepository(_db).sync();
    final itemId = (await debtGaps(_db))[debtId]?.openItemId;
    if (itemId == null) throw StateError('No open gap on debt $debtId');
    await answerDebtGap(
      _db,
      itemId: itemId,
      repaidOutside: repaidOutside,
      at: at,
    );
  }

  @override
  Future<List<Debt>> debts({required CalendarDate today}) async {
    final rows = await (_db.select(
      _db.debts,
    )..orderBy([(d) => OrderingTerm.asc(d.id)])).get();
    final instalments = await _instalmentsByDebt();
    final repayments = await _repaymentsByDebt();
    final identifiers = await _identifiersByPayee();
    final sources = await _dueSources(rows);
    final adjusted = <int, List<DebtInterestAdjustment>>{};
    for (final a in await _db.select(_db.debtInterestAdjustments).get()) {
      (adjusted[a.debtId] ??= []).add(a);
    }
    // Each debt's sub-ledger in the journal (D2): what the person's
    // records add up to. A debt the lender stated a balance for shows the
    // lender's figure (owner decision, 24 Dec 2026); its gap is asked.
    final ledgers = await readLoanSubLedgers(_db);
    final gaps = await debtGaps(_db);

    return [
      for (final row in rows)
        _toDebt(
          row,
          agreed: instalments[row.id] ?? const [],
          repayments: repayments[row.id] ?? const [],
          identifiers: row.payeeId == null
              ? const []
              : identifiers[row.payeeId] ?? const [],
          today: today,
          dueSource: sources[row.nextDueTransactionId],
          adjustments: adjusted[row.id] ?? const [],
          ledgerOwedMinor: ledgers != null && ledgers.hasDebt(row.id)
              ? ledgers.owed(row.id)
              : null,
          gap: gaps[row.id],
        ),
    ];
  }

  /// What the app holds for [debtId] against the lender's balance on
  /// [statementDate] (audit N02, mockup 03 C), from the confirmed balance
  /// (or the starting one) and the repayments since. Adjustments already
  /// made count as part of the app's balance.
  Future<LoanReconciliation> loanCheck(
    int debtId, {
    required int lenderBalanceMinor,
    required CalendarDate statementDate,
  }) async {
    final row = await (_db.select(
      _db.debts,
    )..where((d) => d.id.equals(debtId))).getSingle();
    final asOf = row.balanceAsOf;
    final repayments = (await _repaymentsByDebt())[debtId] ?? const [];
    final adjustments = await (_db.select(
      _db.debtInterestAdjustments,
    )..where((a) => a.debtId.equals(debtId))).get();
    final opening = CalendarDate.local(asOf ?? DateTime.utc(1970));
    final counted = [
      for (final r in repayments)
        if ((asOf == null || !r.at.isBefore(asOf)) &&
            CalendarDate.local(r.at).isAfter(opening.addDays(-1)) &&
            !CalendarDate.local(r.at).isAfter(statementDate))
          r,
    ];
    // The lender's figure is checked against what Debts shows: the stated
    // balance where there is one (owner decision, 24 Dec 2026), else the
    // journal's sub-ledger on the statement day (D2). The repayments
    // counted are listed as before.
    final ledgers = row.balanceMinor != null
        ? null
        : await readLoanSubLedgers(_db);
    final journalOwed = ledgers != null && ledgers.hasDebt(debtId)
        ? ledgers.owedOn(debtId, statementDate.addDays(1).startInstant)
        : null;
    return LoanReconciliation(
      openingMinor: journalOwed != null
          ? journalOwed + counted.fold(0, (s, r) => s + _offDebt(r))
          : (row.balanceMinor ?? row.startingBalanceMinor) +
                _adjustedSince(adjustments, asOf),
      // A day before, so a repayment on the confirmed day still counts, as
      // the debt's balance counts it.
      openingDate: opening.addDays(-1),
      lenderBalanceMinor: lenderBalanceMinor,
      statementDate: statementDate,
      repayments: [
        for (final r in repayments)
          if (asOf == null || !r.at.isBefore(asOf))
            ReconciledRepayment(
              date: CalendarDate.local(r.at),
              amountMinor: r.amountMinor,
              // Interest that paid what the lender had added came off what
              // is owed (D-40): only the rest stays out of the principal.
              interestPartMinor: r.interestMinor - r.paidAddedMinor,
            ),
      ],
    );
  }

  /// Records the one dated interest adjustment [check] allows, with the
  /// person's [reason]: refused without a reason, and for a gap where the
  /// lender says less is owed. Repayments are never changed.
  Future<int> addInterestAdjustment(
    int debtId,
    LoanReconciliation check, {
    required String reason,
    required DateTime at,
  }) async {
    final a = check.adjustment(reason: reason);
    return await _db
        .into(_db.debtInterestAdjustments)
        .insert(
          DebtInterestAdjustmentsCompanion.insert(
            debtId: debtId,
            onDate: a.date.startInstant,
            amountMinor: a.amountMinor,
            reason: a.reason,
            lenderBalanceMinor: check.lenderBalanceMinor,
            appBalanceMinor: check.appBalanceMinor,
            createdAt: at,
          ),
        );
  }

  /// Every interest adjustment, for the books, in its loan's currency.
  Future<List<LoanInterestPosting>> interestPostings() async {
    final rows = await _db.select(_db.debtInterestAdjustments).join([
      innerJoin(
        _db.debts,
        _db.debts.id.equalsExp(_db.debtInterestAdjustments.debtId),
      ),
    ]).get();
    return [
      for (final r in rows)
        (
          id: r.readTable(_db.debtInterestAdjustments).id,
          at: r.readTable(_db.debtInterestAdjustments).onDate,
          currency: r.readTable(_db.debts).currency,
          amountMinor: r.readTable(_db.debtInterestAdjustments).amountMinor,
          reason: r.readTable(_db.debtInterestAdjustments).reason,
        ),
    ];
  }

  /// The message each debt's next due date came from, by transaction id.
  Future<Map<int, DueSource>> _dueSources(List<DebtRecord> debts) async {
    final ids = {
      for (final d in debts)
        if (d.nextDueDay != null && d.nextDueTransactionId != null)
          d.nextDueTransactionId!,
    };
    if (ids.isEmpty) return const {};
    final t = _db.transactions;
    final a = _db.accounts;
    final rows = await (_db.select(t).join([
      innerJoin(a, a.id.equalsExp(t.accountId)),
    ])..where(t.id.isIn(ids))).get();
    return {
      for (final row in rows)
        row.readTable(t).id: DueSource(
          readAt: row.readTable(t).occurredAt,
          institutionId: row.readTable(a).institutionId,
          account: row.readTable(a).name,
        ),
    };
  }

  @override
  Future<FamilyLoanStatus?> familyStatus(int debtId, CalendarDate today) async {
    final row = await (_db.select(
      _db.debts,
    )..where((d) => d.id.equals(debtId))).getSingleOrNull();
    if (row == null) return null;
    return FamilyLoanStatus.of(
      amountMinor: row.startingBalanceMinor,
      agreed: (await _instalmentsByDebt())[debtId] ?? const [],
      payments: _loanPayments((await _repaymentsByDebt())[debtId] ?? const []),
      today: today,
    );
  }

  @override
  Future<List<RepaymentSuggestion>> repaymentSuggestions({
    required DateTime from,
    required DateTime to,
    required CalendarDate today,
  }) async {
    final entries = await DriftTransactionsRepository(_db)
        .ledgerEntries(from: from, to: to);
    final t = _db.transactions;
    final records = {
      for (final r
          in await (_db.select(t)..where(
                (t) =>
                    t.occurredAt.isBiggerOrEqualValue(from) &
                    t.occurredAt.isSmallerThanValue(to),
              ))
              .get())
        r.id: r,
    };
    return suggestRepayments(
      debts: await debts(today: today),
      candidates: [
        for (final entry in entries)
          RepaymentCandidate(
            entry,
            counterparty: _counterparty(records[entry.id]),
          ),
      ],
      linkedEntryIds: {
        for (final r in records.values)
          if (r.debtId != null) r.id,
      },
    );
  }

  Future<Map<int, List<DebtInstalment>>> _instalmentsByDebt() async {
    final byDebt = <int, List<DebtInstalment>>{};
    for (final row in await _db.select(_db.debtInstalments).get()) {
      (byDebt[row.debtId] ??= []).add(
        DebtInstalment(
          dueDate: CalendarDate.local(row.dueDate),
          amountMinor: row.amountMinor,
        ),
      );
    }
    return byDebt;
  }

  /// Outflows linked to each debt and payments recorded by hand, oldest
  /// first.
  Future<Map<int, List<_Repayment>>> _repaymentsByDebt() async {
    final rows =
        await (_db.select(_db.transactions)
              ..where(
                (t) =>
                    t.debtId.isNotNull() &
                    t.direction.equalsValue(TransactionDirection.outflow),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
            .get();
    final byDebt = <int, List<_Repayment>>{};
    // What each interest part paid of interest the lender had added (D-40).
    final paidAdded = await addedInterestPaidByTransaction(_db);
    for (final row in rows) {
      final interest = row.interestPartMinor ?? 0;
      (byDebt[row.debtId!] ??= []).add((
        at: row.occurredAt,
        amountMinor: row.amountMinor,
        interestMinor: interest < 0
            ? 0
            : interest > row.amountMinor
            ? row.amountMinor
            : interest,
        paidAddedMinor: paidAdded[row.id] ?? 0,
        ref: RepaymentRef.message(row.id, interestMinor: row.interestPartMinor),
      ));
    }
    // A repayment recorded by hand that is linked to the transaction that
    // carried it is that transaction's note, never a second repayment
    // (DB-1, DB-2, D9): the transaction counts and the row is skipped.
    // One not linked counts on its own; a likely match is offered to link
    // (`handRepaymentLinkSuggestions`).
    final manual = await (_db.select(
      _db.loanPayments,
    )..where((p) => p.debtId.isNotNull() & paidFromOutside(_db, p))).get();
    for (final row in manual) {
      (byDebt[row.debtId!] ??= []).add((
        at: row.paidOn,
        amountMinor: row.amountMinor,
        interestMinor: (row.interestPartMinor ?? 0).clamp(0, row.amountMinor),
        paidAddedMinor: 0,
        ref: RepaymentRef.byHand(row.id, interestMinor: row.interestPartMinor),
      ));
    }
    for (final list in byDebt.values) {
      list.sort((a, b) => a.at.compareTo(b.at));
    }
    return byDebt;
  }

  Future<Map<int, List<PayeeIdentifier>>> _identifiersByPayee() async {
    final byPayee = <int, List<PayeeIdentifier>>{};
    for (final row in await _db.select(_db.payeeIdentifiers).get()) {
      (byPayee[row.payeeId] ??= []).add(
        PayeeIdentifier.stored(row.kind, row.value),
      );
    }
    return byPayee;
  }
}

/// Throws when [interestMinor] is negative or more than [amountMinor].
void _checkInterest(int? interestMinor, int amountMinor) {
  if (interestMinor != null &&
      (interestMinor < 0 || interestMinor > amountMinor)) {
    throw ArgumentError.value(
      interestMinor,
      'interestMinor',
      'must be between 0 and the payment',
    );
  }
}

Debt _toDebt(
  DebtRecord row, {
  required List<DebtInstalment> agreed,
  required List<_Repayment> repayments,
  required List<PayeeIdentifier> identifiers,
  required CalendarDate today,
  DueSource? dueSource,
  List<DebtInterestAdjustment> adjustments = const [],
  int? ledgerOwedMinor,
  ({int unexplainedMinor, int? openItemId, bool disputed})? gap,
}) {
  final asOf = row.balanceAsOf;
  final base =
      (row.balanceMinor ?? row.startingBalanceMinor) +
      _adjustedSince(adjustments, asOf);
  final repaid = repayments
      .where((r) => asOf == null || !r.at.isBefore(asOf))
      .fold(0, (sum, r) => sum + _offDebt(r));
  final register = base - repaid;
  // The lender's latest stated balance less what was repaid since, where
  // the lender stated one (owner decision, 24 Dec 2026: as before version
  // 103); else the journal's sub-ledger when the debt has one (D2), which
  // equals the register; else the register. Paid beyond what was owed:
  // shown, never lost (D10).
  final net = row.balanceMinor == null ? ledgerOwedMinor ?? register : register;
  final owed = net > 0 ? net : 0;
  final overpaid = net < 0 ? -net : 0;

  final remainingInstalments = agreed.isEmpty
      ? const <DebtInstalment>[]
      : FamilyLoanStatus.of(
          amountMinor: row.startingBalanceMinor,
          agreed: agreed,
          payments: _loanPayments(repayments),
          today: today,
        ).remainingInstalments;

  return Debt(
    id: row.id,
    lender: row.lender,
    type: row.type,
    balanceMinor: owed,
    currency: row.currency,
    annualRateBasisPoints: row.annualRateBasisPoints ?? 0,
    minimumPaymentMinor: row.minimumPaymentMinor,
    isFormal: row.isFormal,
    instalments: remainingInstalments,
    payeeId: row.payeeId,
    accountId: row.accountId,
    identifiers: identifiers,
    nextDue: _nextDue(row, repayments, dueSource),
    lastPayment: repayments.isEmpty
        ? null
        : (
            date: CalendarDate.local(repayments.last.at),
            amountMinor: repayments.last.amountMinor,
          ),
    lastPaymentRef: repayments.isEmpty ? null : repayments.last.ref,
    payments: [
      for (final r in repayments.reversed)
        (date: CalendarDate.local(r.at), amountMinor: r.amountMinor),
    ],
    interestMethod: row.interestMethod ?? InterestMethod.reducing,
    borrowedMinor: row.startingBalanceMinor,
    overpaidMinor: overpaid,
    recordsBalanceMinor: ledgerOwedMinor,
    unexplainedMinor: ledgerOwedMinor == null ? 0 : gap?.unexplainedMinor ?? 0,
    gapItemId: ledgerOwedMinor == null ? null : gap?.openItemId,
    gapDisputed: ledgerOwedMinor != null && (gap?.disputed ?? false),
  );
}

/// Interest adjustments on or after [asOf] (all of them without it): a
/// balance confirmed later already holds the earlier ones.
int _adjustedSince(List<DebtInterestAdjustment> adjustments, DateTime? asOf) =>
    adjustments
        .where((a) => asOf == null || !a.onDate.isBefore(asOf))
        .fold(0, (s, a) => s + a.amountMinor);

/// When [row]'s next instalment is due, and whether a repayment has come in
/// since that day.
NextDue? _nextDue(
  DebtRecord row,
  List<_Repayment> repayments,
  DueSource? source,
) {
  final key = row.nextDueDay;
  if (key == null) return null;
  final date = fromDayKey(key);
  return NextDue(
    date: date,
    paidSince: repayments.any((r) => !CalendarDate.local(r.at).isBefore(date)),
    source: row.nextDueTransactionId == null ? null : source,
  );
}

/// A payment towards a debt: [interestMinor] of it paid interest, and only
/// the rest came off what is owed (audit PF-02), with [paidAddedMinor] of
/// the interest, which paid interest the lender had added to the debt
/// earlier (D-40): that interest was already part of what is owed.
typedef _Repayment = ({
  DateTime at,
  int amountMinor,
  int interestMinor,
  int paidAddedMinor,
  RepaymentRef ref,
});

/// What [r] took off what is owed: its principal, and the interest it paid
/// of what the lender had added (D-40).
int _offDebt(_Repayment r) =>
    r.amountMinor - r.interestMinor + r.paidAddedMinor;

List<LoanPayment> _loanPayments(List<_Repayment> repayments) => [
  for (final r in repayments)
    LoanPayment(date: CalendarDate.local(r.at), amountMinor: r.amountMinor),
];

PayeeIdentifier? _counterparty(TransactionRecord? record) {
  final kind = record?.counterpartyKind;
  final value = record?.counterpartyValue;
  if (kind == null || value == null) return null;
  return PayeeIdentifier.stored(kind, value);
}

final debtsRepositoryProvider = Provider<DebtsRepository>(
  (ref) => DriftDebtsRepository(ref.watch(appDatabaseProvider)),
);

/// The Drift repository itself, for the loan check (schema 81), which the
/// interface leaves out so its fakes stay as they are.
final driftDebtsRepositoryProvider = Provider<DriftDebtsRepository>(
  (ref) => DriftDebtsRepository(ref.watch(appDatabaseProvider)),
);
