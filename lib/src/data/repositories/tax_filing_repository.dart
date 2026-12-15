import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/plan/plan_payment.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'app_settings_repository.dart';
import 'tax_obligations_repository.dart';

/// What was kept when an obligation was marked filed (mockup 09 D).
typedef FiledDetails = ({String? acknowledgement, bool hasProof});

/// Marking a tax obligation filed and undoing it (mockup 09 D). Filing
/// sets `filed_at` only, through [TaxObligationsRepository.markFiled]; no
/// amount changes. The optional KRA acknowledgement number is kept in
/// `tax_obligations.kra_acknowledgement` (schema 87) and, until that
/// migration is verified in the field, also in the `tax.filed.<id>` app
/// setting, which keeps the history of undone filings. The optional proof
/// is an encrypted document keyed by the obligation.
class TaxFilingRepository {
  TaxFilingRepository(this._db, this._obligations, this._settings);

  final AppDatabase _db;
  final TaxObligationsRepository _obligations;
  final AppSettingsRepository _settings;

  static String _key(int id) => 'tax.filed.$id';

  /// The document kind of obligation [id]'s filing proof.
  static String proofKind(int id) => 'taxFiledProof.$id';

  /// Marks obligation [id] filed on [at], with an optional KRA
  /// [acknowledgement] and [proof].
  Future<void> markFiled(
    int id,
    DateTime at, {
    String? acknowledgement,
    ProofFile? proof,
  }) => _db.transaction(() async {
    await _obligations.markFiled(id, at);
    final ack = acknowledgement?.trim();
    await (_db.update(_db.taxObligations)..where((o) => o.id.equals(id))).write(
      TaxObligationsCompanion(
        kraAcknowledgement: Value(ack != null && ack.isNotEmpty ? ack : null),
      ),
    );
    final kept = await _settings.readJson(_key(id));
    await _settings.writeJson(_key(id), {
      if (ack != null && ack.isNotEmpty) 'acknowledgement': ack,
      'undone': ?kept?['undone'],
    });
    await (_db.delete(
      _db.documentFiles,
    )..where((d) => d.kind.equals(proofKind(id)))).go();
    if (proof != null) {
      await _db
          .into(_db.documentFiles)
          .insert(
            DocumentFilesCompanion.insert(
              kind: proofKind(id),
              name: proof.name,
              mimeType: proof.mimeType,
              bytes: proof.bytes,
              addedAt: at,
            ),
          );
    }
  });

  /// Undoes marking obligation [id] filed: `filed_at` is cleared and the
  /// filing that was undone is kept in its history (when it was filed and
  /// when that was undone).
  Future<void> undoFiled(int id, DateTime at) => _db.transaction(() async {
    final o = await (_db.select(
      _db.taxObligations,
    )..where((o) => o.id.equals(id))).getSingle();
    final filed = o.filedAt;
    if (filed == null) return;
    final json = {...?await _settings.readJson(_key(id))};
    json['undone'] = [
      ...?(json['undone'] as List<Object?>?),
      {'filedAt': filed.toIso8601String(), 'undoneAt': at.toIso8601String()},
    ];
    await _settings.writeJson(_key(id), json);
    await (_db.update(_db.taxObligations)..where((o) => o.id.equals(id))).write(
      const TaxObligationsCompanion(
        filedAt: Value(null),
        status: Value('open'),
      ),
    );
  });

  /// What was kept with obligation [id]'s filing.
  Future<FiledDetails> details(int id) async {
    final row = await (_db.select(
      _db.taxObligations,
    )..where((o) => o.id.equals(id))).getSingleOrNull();
    final json = row?.kraAcknowledgement == null
        ? await _settings.readJson(_key(id))
        : null;
    final proof = await (_db.select(
      _db.documentFiles,
    )..where((d) => d.kind.equals(proofKind(id)))).get();
    return (
      acknowledgement:
          row?.kraAcknowledgement ?? json?['acknowledgement'] as String?,
      hasProof: proof.isNotEmpty,
    );
  }
}

final taxFilingRepositoryProvider = Provider<TaxFilingRepository>(
  (ref) => TaxFilingRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(taxObligationsRepositoryProvider),
    ref.watch(appSettingsRepositoryProvider),
  ),
);
