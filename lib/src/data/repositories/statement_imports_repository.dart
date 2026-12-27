import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'account_items.dart' show accountSubject;

/// Records of imported statements, and the ledger reads an import needs.
abstract interface class StatementImportsRepository {
  /// The earlier import of the file with SHA-256 [fileHash], if any.
  Future<Import?> findByHash(String fileHash);

  /// Stores the record of a finished import.
  Future<int> record(ImportsCompanion import);

  /// Every import, newest first.
  Stream<List<Import>> watchAll();

  /// Transactions on [accountId] with time in `[from, to)`, oldest first.
  Future<List<TransactionRecord>> transactionsBetween(
    int accountId, {
    required DateTime from,
    required DateTime to,
  });

  /// Sets [accountId]'s opening balance to [balanceMinor] at [at], when the
  /// account currently opens at or after [at], so a statement that reaches
  /// further back than SMS anchors the balance. Returns whether it changed.
  ///
  /// An opening the person typed is never lost (audit SS-1): it is kept as
  /// a `typed` balance observation at its date. When [statedAt] gives what
  /// the statement says the account held at that date and the two differ,
  /// the difference is an open reconciliation item, never a transaction.
  Future<bool> openEarlier(
    int accountId, {
    required int balanceMinor,
    required DateTime at,
    int? Function(DateTime typedAt)? statedAt,
    DateTime? recordedAt,
  });

  /// Sets transaction [id]'s fee to [feeMinor] when it has none: a bank SMS
  /// that left out the charge its statement shows. Returns whether it
  /// changed.
  Future<bool> fillMissingFee(int id, int feeMinor);

  /// Sets transaction [id]'s balance after it to [balanceMinor], what the
  /// statement line it matched prints.
  Future<void> keepBalance(int id, int balanceMinor);
}

class DriftStatementImportsRepository implements StatementImportsRepository {
  DriftStatementImportsRepository(this._db);

  final AppDatabase _db;

  @override
  Future<Import?> findByHash(String fileHash) => (_db.select(
    _db.imports,
  )..where((i) => i.fileHash.equals(fileHash))).getSingleOrNull();

  @override
  Future<int> record(ImportsCompanion import) =>
      _db.into(_db.imports).insert(import);

  @override
  Stream<List<Import>> watchAll() => (_db.select(
    _db.imports,
  )..orderBy([(i) => OrderingTerm.desc(i.importedAt)])).watch();

  @override
  Future<List<TransactionRecord>> transactionsBetween(
    int accountId, {
    required DateTime from,
    required DateTime to,
  }) =>
      (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.accountId.equals(accountId) &
                  t.occurredAt.isBiggerOrEqualValue(from) &
                  t.occurredAt.isSmallerThanValue(to),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]))
          .get();

  @override
  Future<bool> openEarlier(
    int accountId, {
    required int balanceMinor,
    required DateTime at,
    int? Function(DateTime typedAt)? statedAt,
    DateTime? recordedAt,
  }) => _db.transaction(() async {
    final account = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (account == null || account.openingDate.isBefore(at)) return false;
    final typed = account.openingBalanceSource == BalanceSource.userSet
        ? account.openingBalanceMinor
        : null;
    if (typed != null) {
      final now = recordedAt ?? DateTime.now();
      final typedAt = account.openingDate;
      final observation = await _db
          .into(_db.balanceObservations)
          .insert(
            BalanceObservationsCompanion.insert(
              accountId: Value(accountId),
              at: typedAt,
              balanceMinor: typed,
              currency: account.currency,
              kind: 'typed',
              recordedAt: now,
            ),
          );
      final stated = statedAt?.call(typedAt);
      if (stated != null && stated != typed) {
        await _db
            .into(_db.reconciliationItems)
            .insert(
              ReconciliationItemsCompanion.insert(
                subjectKind: accountSubject,
                subjectId: accountId,
                fromAt: Value(at.isBefore(typedAt) ? at : null),
                toAt: typedAt,
                toObservationId: Value(observation),
                amountMinor: typed - stated,
                currency: account.currency,
                reason: const Value(
                  'The opening balance typed differs from the statement',
                ),
                createdAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }
    await (_db.update(
      _db.accounts,
    )..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(
        openingBalanceMinor: Value(balanceMinor),
        openingBalanceSource: const Value(BalanceSource.statementImported),
        openingDate: Value(at),
      ),
    );
    return true;
  });

  @override
  Future<bool> fillMissingFee(int id, int feeMinor) async {
    final updated =
        await (_db.update(_db.transactions)
              ..where((t) => t.id.equals(id) & t.feeMinor.equals(0)))
            .write(TransactionsCompanion(feeMinor: Value(feeMinor)));
    return updated > 0;
  }

  @override
  Future<void> keepBalance(int id, int balanceMinor) =>
      (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(balanceAfterMinor: Value(balanceMinor)),
      );
}

final statementImportsRepositoryProvider = Provider<StatementImportsRepository>(
  (ref) => DriftStatementImportsRepository(ref.watch(appDatabaseProvider)),
);
