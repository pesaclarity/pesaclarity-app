import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accounts/sacco.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'loan_ledger.dart';
import 'sacco_links.dart';

export '../../domain/accounts/sacco.dart'
    show SaccoActivity, SaccoActivityKind, SaccoLoanInput;

/// SACCO accounts: one account each, holding deposits, shares and a loan.
/// The note on the correction a change of SACCO shares posts: the part of
/// the change payments since the shares were last set do not explain.
const saccoSharesSetNote = 'Shares set';

class SaccoRepository {
  SaccoRepository(this._db);

  final AppDatabase _db;

  /// Adds a SACCO from what its statement shows on [at]: its deposits and
  /// shares start the account's balance, and its loan, if any, joins
  /// Debts. Payments to its paybill from [at] on become moves to it.
  Future<int> add({
    required String name,
    required String currency,
    required int depositsMinor,
    required int sharesMinor,
    required DateTime at,
    String? paybill,
    int? contributionMinor,
    int? borrowTimesTenths,
    SaccoLoanInput? loan,
  }) async {
    final id = await _db.transaction(() async {
      final accountId = await _db
          .into(_db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: name.trim(),
              type: AccountType.sacco,
              currency: Value(currency),
              openingBalanceMinor: Value(depositsMinor + sharesMinor),
              openingDate: at,
            ),
          );
      await _db
          .into(_db.saccoDetails)
          .insert(
            SaccoDetailsCompanion.insert(
              accountId: Value(accountId),
              paybill: Value(saccoPaybill(paybill)),
              sharesMinor: Value(sharesMinor),
              sharesSetAt: Value(at),
              contributionMinor: Value(contributionMinor),
              borrowTimesTenths: Value(borrowTimesTenths),
            ),
          );
      if (loan != null) {
        await _setLoan(accountId, name.trim(), currency, loan, at);
      }
      return accountId;
    });
    await syncSaccos(_db);
    await repostPaymentAccounts(_db, await saccoPaymentsBeforeAdded(_db));
    return id;
  }

  /// Changes a SACCO's details. [sharesMinor] is what the shares hold on
  /// [at] (now if null), payments since they were last set included: only
  /// the part of the change those payments do not explain moves the
  /// account's balance (owner decision on E5, 20 Dec 2026). That part is a
  /// correction dated [at]; the account's opening is never changed (I4).
  Future<void> update(
    int accountId, {
    required String name,
    String? paybill,
    required int sharesMinor,
    int? contributionMinor,
    int? borrowTimesTenths,
    DateTime? at,
  }) async {
    final now = at ?? DateTime.now();
    final before = await saccoPaymentsBeforeAdded(_db);
    await _db.transaction(() async {
      final account = await (_db.select(
        _db.accounts,
      )..where((a) => a.id.equals(accountId))).getSingle();
      final details = await saccoDetailsOf(_db, accountId);
      final oldShares = details?.sharesMinor ?? 0;
      final change = sharesMinor - oldShares;
      final setAt = details?.sharesSetAt ?? account.openingDate;
      final explained = change == 0
          ? 0
          : sharesChangeExplained(
              change,
              await _movedSince(accountId, setAt, now),
            );
      await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
          .write(AccountsCompanion(name: Value(name.trim())));
      final unexplained = change - explained;
      if (unexplained != 0) {
        await _db
            .into(_db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: accountId,
                occurredAt: now,
                amountMinor: unexplained.abs(),
                direction: unexplained < 0
                    ? TransactionDirection.outflow
                    : TransactionDirection.inflow,
                kind: const Value(TransactionKind.correction),
                currency: Value(account.currency),
                source: TransactionSource.manual,
                item: const Value(saccoSharesSetNote),
              ),
            );
      }
      await _db
          .into(_db.saccoDetails)
          .insertOnConflictUpdate(
            SaccoDetailsCompanion(
              accountId: Value(accountId),
              paybill: Value(saccoPaybill(paybill)),
              sharesMinor: Value(sharesMinor),
              contributionMinor: Value(contributionMinor),
              borrowTimesTenths: Value(borrowTimesTenths),
              loanDebtId: Value(details?.loanDebtId),
              checkOff: Value(details?.checkOff ?? false),
              checkOffDay: Value(details?.checkOffDay),
              checkOffFrom: Value(details?.checkOffFrom),
              sharesSetAt: Value(change == 0 ? details?.sharesSetAt : now),
            ),
          );
      // Its loan keeps its name.
      if (details?.loanDebtId case final debtId?) {
        await (_db.update(_db.debts)..where(
              (d) =>
                  d.id.equals(debtId) & d.lender.equals('${account.name} loan'),
            ))
            .write(DebtsCompanion(lender: Value('${name.trim()} loan')));
      }
    });
    await syncSaccos(_db);
    await repostPaymentAccounts(_db, {
      ...before,
      ...await saccoPaymentsBeforeAdded(_db),
    });
  }

  /// What moved into SACCO [accountId] after [from] up to [to], less what
  /// left it.
  Future<int> _movedSince(int accountId, DateTime from, DateTime to) async {
    final rows =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.accountId.equals(accountId) &
                  t.occurredAt.isBiggerThanValue(from) &
                  t.occurredAt.isSmallerOrEqualValue(to),
            ))
            .get();
    return rows.fold<int>(
      0,
      (sum, t) =>
          sum +
          (t.direction == TransactionDirection.inflow
              ? t.amountMinor
              : -t.amountMinor),
    );
  }

  /// Sets or changes the SACCO's loan as owed on [at].
  Future<void> setLoan(int accountId, SaccoLoanInput loan, DateTime at) async {
    await _db.transaction(() async {
      final account = await (_db.select(
        _db.accounts,
      )..where((a) => a.id.equals(accountId))).getSingle();
      await _setLoan(accountId, account.name, account.currency, loan, at);
    });
    await syncSaccos(_db);
  }

  Future<void> _setLoan(
    int accountId,
    String name,
    String currency,
    SaccoLoanInput loan,
    DateTime at,
  ) async {
    final details = await saccoDetailsOf(_db, accountId);
    var debtId = details?.loanDebtId;
    if (debtId == null) {
      debtId = await _db
          .into(_db.debts)
          .insert(
            DebtsCompanion.insert(
              lender: '$name loan',
              type: DebtType.saccoLoan,
              currency: Value(currency),
              startingBalanceMinor: loan.owedMinor,
              annualRateBasisPoints: Value(loan.rateBasisPoints),
              minimumPaymentMinor: Value(loan.monthlyMinor),
              balanceMinor: Value(loan.owedMinor),
              balanceAsOf: Value(at),
            ),
          );
    } else {
      await (_db.update(_db.debts)..where((d) => d.id.equals(debtId!))).write(
        DebtsCompanion(
          annualRateBasisPoints: Value(loan.rateBasisPoints),
          minimumPaymentMinor: Value(loan.monthlyMinor),
          balanceMinor: Value(loan.owedMinor),
          balanceAsOf: Value(at),
        ),
      );
    }
    // The loan's stated balance is evidence too (D2).
    await observeDebtBalance(
      _db,
      debtId: debtId,
      balanceMinor: loan.owedMinor,
      at: at,
    );
    await (_db.update(
      _db.saccoDetails,
    )..where((s) => s.accountId.equals(accountId))).write(
      SaccoDetailsCompanion(
        loanDebtId: Value(debtId),
        checkOff: Value(loan.checkOff),
        checkOffDay: Value(loan.checkOff ? loan.checkOffDay : null),
        checkOffFrom: Value(loan.checkOff ? at : null),
      ),
    );
  }

  /// Every SACCO with its details, updating as they change.
  Stream<List<(Account, SaccoDetailsRow)>> watchAll() =>
      (_db.select(_db.accounts).join([
        innerJoin(
          _db.saccoDetails,
          _db.saccoDetails.accountId.equalsExp(_db.accounts.id),
        ),
      ])..orderBy([OrderingTerm.asc(_db.accounts.name)])).watch().map(
        (rows) => [
          for (final r in rows)
            (r.readTable(_db.accounts), r.readTable(_db.saccoDetails)),
        ],
      );

  /// What happened on SACCO [accountId] lately, newest first: deposits,
  /// money taken out, and the loan's repayments, check-offs included.
  Future<List<SaccoActivity>> recent(int accountId, {int limit = 5}) async {
    final details = await saccoDetailsOf(_db, accountId);
    final t = _db.transactions;
    final rows =
        await (_db.select(t)
              ..where((t) => t.accountId.equals(accountId))
              ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])
              ..limit(limit))
            .get();
    final fromNames = {
      for (final a in await _db.select(_db.accounts).get()) a.id: a.name,
    };
    final list = [
      for (final r in rows)
        SaccoActivity(
          at: r.occurredAt,
          signedMinor: r.direction == TransactionDirection.inflow
              ? r.amountMinor
              : -r.amountMinor,
          kind: r.debtId != null
              ? SaccoActivityKind.loanByPaybill
              : r.direction == TransactionDirection.inflow
              ? SaccoActivityKind.deposit
              : SaccoActivityKind.takenOut,
          from: fromNames[r.transferAccountId],
          ownTransfer: r.transferPairId != null,
        ),
    ];
    if (details?.loanDebtId case final debtId? when details!.checkOff) {
      for (final p
          in await (_db.select(_db.loanPayments)
                ..where((p) => p.debtId.equals(debtId))
                ..orderBy([(p) => OrderingTerm.desc(p.paidOn)])
                ..limit(limit))
              .get()) {
        list.add(
          SaccoActivity(
            at: p.paidOn,
            signedMinor: -p.amountMinor,
            kind: SaccoActivityKind.checkOff,
          ),
        );
      }
    }
    list.sort((a, b) => b.at.compareTo(a.at));
    return list.take(limit).toList();
  }
}

final saccoRepositoryProvider = Provider<SaccoRepository>(
  (ref) => SaccoRepository(ref.watch(appDatabaseProvider)),
);
