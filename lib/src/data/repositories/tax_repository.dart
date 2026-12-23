import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../domain/books/books.dart';
import '../../domain/consulting/billing/fx_choice.dart';
import '../../domain/tax/withheld.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'app_settings_repository.dart';
import 'quick_records_repository.dart';

/// Withholding tax kept back by clients, with its certificates.
abstract interface class TaxRepository {
  /// [person] kept back [amountMinor] of what they owed and paid it to KRA.
  /// It comes off loan [lentLoanId], the debt it was withheld from, and
  /// off no other (DB-33); with none named, no debt is relieved and the
  /// person matches it by hand.
  Future<int> withhold({
    required String person,
    required int amountMinor,
    required DateTime at,
    String? certificate,
    int? lentLoanId,
  });

  /// Everything withheld, oldest first, consulting withholding included
  /// unless reversed.
  Future<List<Withheld>> withheld();

  /// Saves the certificate number for withheld record [id].
  Future<void> setCertificate(int id, String? number);

  /// What the books post: tax paid, less what clients owe.
  Future<List<WithheldTax>> bookEntries();

  /// Marks cost [transactionId] as having an eTIMS invoice, or not.
  Future<void> setEtims(int transactionId, {required bool has});

  /// The costs with an eTIMS invoice.
  Future<Set<int>> etimsCosts();

  /// Sets the statutory KES rate of non-KES transaction [transactionId]
  /// (schema 84): one unit of its currency is [rateMicros] millionths of
  /// KES, from [source] (the person's entry, or an online rate they took).
  /// The KES amount is worked out exactly. A rate already set is never
  /// rewritten unless [replace] says the person chose to.
  Future<void> setTaxKesRate(
    int transactionId, {
    required int rateMicros,
    required String source,
    bool replace = false,
  });

  /// Statutory KES rates set, by transaction id. A transaction missing
  /// here needs a rate.
  Future<Map<int, int>> taxKesRates();
}

/// A statutory KES rate is already set and was not asked to be replaced.
class TaxKesRateSetError extends StateError {
  TaxKesRateSetError(int id) : super('transaction $id already has a KES rate');
}

class DriftTaxRepository implements TaxRepository {
  DriftTaxRepository(this._db);

  final AppDatabase _db;

  @override
  Future<int> withhold({
    required String person,
    required int amountMinor,
    required DateTime at,
    String? certificate,
    int? lentLoanId,
  }) => _db.transaction(() async {
    final id = await _db
        .into(_db.withheldTaxes)
        .insert(
          WithheldTaxesCompanion.insert(
            person: person.trim(),
            amountMinor: amountMinor,
            currency: Value(BaseCurrency.code),
            at: at,
            certificate: Value(certificate),
          ),
        );
    if (lentLoanId != null) {
      await takeOffLoan(_db, lentLoanId, amountMinor, at);
    }
    return id;
  });

  @override
  Future<List<Withheld>> withheld() async {
    // Consulting withholding (linked to an invoice payment) is listed too,
    // in its invoice's currency, unless its allocation was reversed
    // (DB-32).
    final reversed = {
      for (final p in await (_db.select(
        _db.invoicePayments,
      )..where((p) => p.reversesId.isNotNull())).get())
        p.reversesId!,
    };
    return [
      for (final r in await (_db.select(
        _db.withheldTaxes,
      )..orderBy([(w) => OrderingTerm.asc(w.at)])).get())
        if (!reversed.contains(r.invoicePaymentId))
          Withheld(
            id: r.id,
            person: r.person,
            amountMinor: r.amountMinor,
            currency: r.currency,
            at: r.at,
            certificate: r.certificate,
          ),
    ];
  }

  @override
  Future<void> setCertificate(int id, String? number) async {
    final n = number?.trim();
    await (_db.update(_db.withheldTaxes)..where((w) => w.id.equals(id))).write(
      WithheldTaxesCompanion(
        certificate: Value(n == null || n.isEmpty ? null : n),
      ),
    );
  }

  @override
  Future<void> setEtims(int transactionId, {required bool has}) async {
    if (has) {
      await _db
          .into(_db.etimsCosts)
          .insertOnConflictUpdate(
            EtimsCostsCompanion.insert(transactionId: Value(transactionId)),
          );
    } else {
      await (_db.delete(
        _db.etimsCosts,
      )..where((e) => e.transactionId.equals(transactionId))).go();
    }
  }

  @override
  Future<Set<int>> etimsCosts() async => {
    for (final r in await _db.select(_db.etimsCosts).get()) r.transactionId,
  };

  @override
  Future<void> setTaxKesRate(
    int transactionId, {
    required int rateMicros,
    required String source,
    bool replace = false,
  }) => _db.transaction(() async {
    final t = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(transactionId))).getSingle();
    if (t.currency == BaseCurrency.code) {
      throw ArgumentError.value(transactionId, 'transactionId', 'is in KES');
    }
    final why = source.trim();
    if (why.isEmpty) throw ArgumentError.value(source, 'source', 'is empty');
    if (t.taxKesRateMicros != null && !replace) {
      throw TaxKesRateSetError(transactionId);
    }
    await (_db.update(
      _db.transactions,
    )..where((r) => r.id.equals(transactionId))).write(
      TransactionsCompanion(
        taxKesAmountMinor: Value(
          convertMinor(
            t.amountMinor,
            t.currency,
            BaseCurrency.code,
            rateMicros,
          ),
        ),
        taxKesRateMicros: Value(rateMicros),
        taxKesRateSource: Value(why),
      ),
    );
  });

  @override
  Future<Map<int, int>> taxKesRates() async => {
    for (final t in await (_db.select(
      _db.transactions,
    )..where((t) => t.taxKesRateMicros.isNotNull())).get())
      t.id: t.taxKesRateMicros!,
  };

  /// Where the last withholding already posted as a tax expense is
  /// remembered (DB-31).
  static const _bookedAsTaxKey = 'books.withheldBookedAsTaxThrough';

  /// The last withholding id already posted as a tax expense: found once,
  /// from the journal, and remembered, so what was posted stays as it is
  /// and every later withholding posts as a credit.
  Future<int> _bookedAsTaxThrough() async {
    final settings = DriftAppSettingsRepository(_db);
    if ((await settings.readJson(_bookedAsTaxKey))?['id'] case final int id) {
      return id;
    }
    final row = await _db
        .customSelect(
          'SELECT MAX(source_id) AS id FROM journal_entries '
          'WHERE source_kind = ?',
          variables: [Variable(JournalSource.withheld.name)],
          readsFrom: {_db.journalEntries},
        )
        .getSingle();
    final id = row.read<int?>('id') ?? 0;
    await settings.writeJson(_bookedAsTaxKey, {'id': id});
    return id;
  }

  @override
  Future<List<WithheldTax>> bookEntries() async {
    final asTax = await _bookedAsTaxThrough();
    return [
      // Consulting withholding posts with its invoice, never here.
      for (final w
          in await (_db.select(_db.withheldTaxes)
                ..where((w) => w.invoicePaymentId.isNull())
                ..orderBy([(w) => OrderingTerm.asc(w.at)]))
              .get())
        WithheldTax(
          sourceId: w.id,
          at: w.at,
          amountMinor: w.amountMinor,
          currency: w.currency,
          bookedAsTax: w.id <= asTax,
        ),
    ];
  }
}

final taxRepositoryProvider = Provider<TaxRepository>(
  (ref) => DriftTaxRepository(ref.watch(appDatabaseProvider)),
);
