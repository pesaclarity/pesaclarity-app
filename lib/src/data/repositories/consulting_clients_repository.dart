import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/consulting/kra_pin.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// The tables whose rows name a client by `client_id` and move with a
/// merge. Each client's own settings stay with it: rates, preferred FX
/// rates and package defaults, so the kept client's prices never change
/// (moved entries keep their rate snapshot).
const mergedTables = [
  'contracts',
  'engagements',
  'contract_projects',
  'hour_entries',
  'invoices',
  'withheld_taxes',
  'reimbursable_expenses',
  'client_receipts',
  'client_credits',
];

/// Why two clients may be the same (mockup 05 A); only ever suggested.
class MergeSuggestion {
  const MergeSuggestion({
    required this.keep,
    required this.merge,
    required this.reasons,
  });

  final ClientRecord keep;
  final ClientRecord merge;
  final List<String> reasons;
}

/// A client's contact and billing details, as typed on the client form.
class ClientDetails {
  const ClientDetails({
    required this.name,
    this.kraPin,
    this.email,
    this.phone,
    this.address,
    this.currency,
    this.dueDays,
    this.notes,
  });

  final String name;
  final String? kraPin;
  final String? email;
  final String? phone;
  final String? address;
  final String? currency;
  final int? dueDays;
  final String? notes;
}

/// What a merge would move, table by table (mockup 05 B).
typedef MergeImpact = Map<String, int>;

/// Client records for the client workspace (mockup 05): the KRA PIN,
/// engagements, and manual merges with a 30-day undo (decision D4). A
/// merge moves only `client_id` on rows; names written on older rows,
/// invoice numbers and amounts are never changed.
class ConsultingClientsRepository {
  ConsultingClientsRepository(this._db);

  final AppDatabase _db;

  /// Sets or clears [clientId]'s KRA PIN. Refused when its shape is wrong
  /// or another client has it (suggest a merge instead).
  Future<void> setKraPin(int clientId, String? pin) =>
      _db.transaction(() async {
        final value = normalKraPin(pin);
        if (value != null && !isKraPinShape(value)) {
          throw ArgumentError.value(
            pin,
            'kraPin',
            'Expected A or P, nine digits and a letter',
          );
        }
        if (value != null) {
          final other =
              await (_db.select(_db.clients)..where(
                    (c) => c.kraPin.equals(value) & c.id.equals(clientId).not(),
                  ))
                  .getSingleOrNull();
          if (other != null) {
            throw StateError('PIN already on ${other.name}');
          }
        }
        await (_db.update(_db.clients)..where((c) => c.id.equals(clientId)))
            .write(ClientsCompanion(kraPin: Value(value)));
      });

  /// Every client, by name: archived ones only when [archived], else only
  /// those in use. Archived clients keep their invoices and history.
  Future<List<ClientRecord>> allClients({bool archived = false}) =>
      (_db.select(_db.clients)
            ..where(
              (c) =>
                  archived ? c.archivedAt.isNotNull() : c.archivedAt.isNull(),
            )
            ..orderBy([(c) => OrderingTerm.asc(c.name)]))
          .get();

  /// Creates a client with no sale or invoice needed (mockup 03 B). A KRA
  /// PIN already on another client is refused: suggest a merge instead.
  Future<int> createClient(ClientDetails details, {required DateTime at}) =>
      _db.transaction(() async {
        final pin = await _checkedPin(details.kraPin, null);
        return _db
            .into(_db.clients)
            .insert(
              ClientsCompanion.insert(
                name: _name(details.name),
                kraPin: Value(pin),
                email: Value(_blank(details.email)),
                phone: Value(_blank(details.phone)),
                address: Value(_blank(details.address)),
                defaultCurrency: Value(_currency(details.currency)),
                defaultDueDays: Value(_dueDays(details.dueDays)),
                notes: Value(_blank(details.notes)),
                createdAt: at,
              ),
            );
      });

  /// Edits [id]'s contact and billing details. Invoices already issued
  /// keep the details printed on them.
  Future<void> updateClient(int id, ClientDetails details) =>
      _db.transaction(() async {
        final pin = await _checkedPin(details.kraPin, id);
        await (_db.update(_db.clients)..where((c) => c.id.equals(id))).write(
          ClientsCompanion(
            name: Value(_name(details.name)),
            kraPin: Value(pin),
            email: Value(_blank(details.email)),
            phone: Value(_blank(details.phone)),
            address: Value(_blank(details.address)),
            defaultCurrency: Value(_currency(details.currency)),
            defaultDueDays: Value(_dueDays(details.dueDays)),
            notes: Value(_blank(details.notes)),
          ),
        );
      });

  /// Hides [id] from lists; its invoices and history stay as they are.
  Future<void> archive(int id, {required DateTime at}) =>
      (_db.update(_db.clients)..where((c) => c.id.equals(id))).write(
        ClientsCompanion(archivedAt: Value(at)),
      );

  /// Brings an archived client back.
  Future<void> restore(int id) =>
      (_db.update(_db.clients)..where((c) => c.id.equals(id))).write(
        const ClientsCompanion(archivedAt: Value(null)),
      );

  Future<String?> _checkedPin(String? pin, int? self) async {
    final value = normalKraPin(pin);
    if (value == null) return null;
    if (!isKraPinShape(value)) {
      throw ArgumentError.value(
        pin,
        'kraPin',
        'Expected A or P, nine digits and a letter',
      );
    }
    final query = _db.select(_db.clients)..where((c) => c.kraPin.equals(value));
    if (self != null) query.where((c) => c.id.equals(self).not());
    final other = await query.getSingleOrNull();
    if (other != null) throw StateError('PIN already on ${other.name}');
    return value;
  }

  static String _name(String name) {
    final t = name.trim();
    if (t.isEmpty) throw ArgumentError.value(name, 'name', 'Must not be empty');
    return t;
  }

  static String? _blank(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static String? _currency(String? c) {
    final t = _blank(c)?.toUpperCase();
    if (t == null) return null;
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(t)) {
      throw ArgumentError.value(c, 'currency', 'Expected a 3-letter code');
    }
    return t;
  }

  static int? _dueDays(int? d) {
    if (d == null) return null;
    if (d < 0) throw ArgumentError.value(d, 'dueDays', 'Must not be negative');
    return d;
  }

  Future<List<EngagementRecord>> engagementsOf(int clientId) =>
      (_db.select(_db.engagements)
            ..where((e) => e.clientId.equals(clientId))
            ..orderBy([(e) => OrderingTerm.desc(e.createdAt)]))
          .get();

  /// Adds engagement [name] to client [clientId] (mockup 20) with its
  /// billing basis [unit] (`day`, `hour`, `retainer` or `fixed`) at
  /// [rateMinor] from [effectiveFrom], all at once. The client record is
  /// shared: nothing of it is copied but its name, as the engagement
  /// table keeps it. Returns the engagement's id.
  Future<int> createEngagement({
    required int clientId,
    required String name,
    required String currency,
    required int quoteMinor,
    required int dueDays,
    required String unit,
    required int rateMinor,
    required int effectiveFromKey,
    required DateTime at,
    int? withholdingRate,
    int? retention,
    int minutesPerDay = 480,
    List<({String name, int? rateMinor})> projects = const [],
  }) => _db.transaction(() async {
    final client = await (_db.select(
      _db.clients,
    )..where((c) => c.id.equals(clientId))).getSingle();
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError.value(name, 'name', 'is empty');
    if (quoteMinor < 0 || rateMinor <= 0 || dueDays < 0) {
      throw ArgumentError('Amounts must be more than 0');
    }
    if (!const {'day', 'hour', 'retainer', 'fixed'}.contains(unit)) {
      throw ArgumentError.value(unit, 'unit');
    }
    final id = await _db
        .into(_db.engagements)
        .insert(
          EngagementsCompanion.insert(
            client: client.name,
            name: clean,
            currency: currency,
            quoteMinor: quoteMinor,
            dueDays: Value(dueDays),
            withholdingRate: Value(withholdingRate),
            retention: Value(retention),
            clientId: Value(clientId),
            createdAt: at,
          ),
        );
    await _db
        .into(_db.billingRates)
        .insert(
          BillingRatesCompanion.insert(
            clientId: Value(clientId),
            engagementId: Value(id),
            unit: unit,
            amountMinor: rateMinor,
            currency: currency,
            minutesPerDay: Value(minutesPerDay),
            effectiveFrom: effectiveFromKey,
            createdAt: at,
          ),
        );
    // Its projects (schema 87): a null rate is the engagement's.
    for (final p in projects) {
      final n = p.name.trim();
      if (n.isEmpty) throw ArgumentError.value(p.name, 'project name');
      if (p.rateMinor case final r? when r <= 0) {
        throw ArgumentError.value(r, 'project rate');
      }
      await _db
          .into(_db.engagementProjects)
          .insert(
            EngagementProjectsCompanion.insert(
              engagementId: id,
              name: n,
              rateMinor: Value(p.rateMinor),
              createdAt: at,
            ),
          );
    }
    return id;
  });

  /// Engagement [engagementId]'s projects, in the order added.
  Future<List<EngagementProjectRecord>> projectsOf(int engagementId) =>
      (_db.select(_db.engagementProjects)
            ..where((p) => p.engagementId.equals(engagementId))
            ..orderBy([(p) => OrderingTerm.asc(p.id)]))
          .get();

  Future<EngagementRecord> engagement(int id) =>
      (_db.select(_db.engagements)..where((e) => e.id.equals(id))).getSingle();

  /// The quote plus every change that added to it.
  Future<int> engagementBudget(int id) async {
    final e = await engagement(id);
    final changes = await (_db.select(
      _db.jobChanges,
    )..where((c) => c.engagementId.equals(id))).get();
    return changes.fold<int>(e.quoteMinor, (s, c) => s + c.amountMinor);
  }

  /// Invoices that bill [engagementId]: its milestones and its hours.
  Future<Set<int>> engagementInvoiceIds(int engagementId) async {
    final milestones = await (_db.select(
      _db.milestones,
    )..where((m) => m.engagementId.equals(engagementId))).get();
    final hours = await (_db.select(
      _db.hourEntries,
    )..where((h) => h.engagementId.equals(engagementId))).get();
    return {
      for (final m in milestones)
        if (m.invoiceId != null) m.invoiceId!,
      for (final h in hours)
        if (h.invoiceId != null) h.invoiceId!,
    };
  }

  Future<List<HourEntryRecord>> engagementEntries(int engagementId) =>
      (_db.select(_db.hourEntries)
            ..where((h) => h.engagementId.equals(engagementId))
            ..orderBy([(h) => OrderingTerm.asc(h.day)]))
          .get();

  /// Remembers that [a] and [b] are not the same client, so they are
  /// never suggested as duplicates again. Safe to say twice.
  Future<void> keepApart(int a, int b, DateTime at) => _db
      .into(_db.clientMergeDismissals)
      .insert(
        ClientMergeDismissalsCompanion.insert(
          clientA: a < b ? a : b,
          clientB: a < b ? b : a,
          dismissedAt: at,
        ),
        mode: InsertMode.insertOrIgnore,
      );

  /// Possible duplicates among live clients, never merged here: the same
  /// name once case, punctuation and "Ltd"/"Limited" are set aside, the
  /// same email domain, or the same phone. The client with a PIN, then
  /// the older one, is suggested to keep.
  Future<List<MergeSuggestion>> suggestions() async {
    final live = await (_db.select(
      _db.clients,
    )..where((c) => c.archivedAt.isNull())).get();
    final apart = {
      for (final d in await _db.select(_db.clientMergeDismissals).get())
        (d.clientA, d.clientB),
    };
    final out = <MergeSuggestion>[];
    for (var i = 0; i < live.length; i++) {
      for (var j = i + 1; j < live.length; j++) {
        final a = live[i];
        final b = live[j];
        final reasons = <String>[
          if (_plain(a.name) == _plain(b.name)) 'similar name',
          if (_domain(a.email) case final d? when d == _domain(b.email))
            'same email domain',
          if (_digits(a.phone) case final p? when p == _digits(b.phone))
            'same phone',
        ];
        if (reasons.isEmpty) continue;
        // The person said these are not the same (mockup 05).
        if (apart.contains(a.id < b.id ? (a.id, b.id) : (b.id, a.id))) {
          continue;
        }
        if (a.kraPin != null && b.kraPin != null && a.kraPin != b.kraPin) {
          continue; // Two different PINs are two taxpayers.
        }
        final keepA = (a.kraPin != null) != (b.kraPin != null)
            ? a.kraPin != null
            : a.id < b.id;
        out.add(
          MergeSuggestion(
            keep: keepA ? a : b,
            merge: keepA ? b : a,
            reasons: reasons,
          ),
        );
      }
    }
    return out;
  }

  static String _plain(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && w != 'ltd' && w != 'limited')
      .join(' ');

  static String? _domain(String? email) {
    final at = email?.indexOf('@') ?? -1;
    return at < 0 ? null : email!.substring(at + 1).trim().toLowerCase();
  }

  static String? _digits(String? phone) {
    final d = phone?.replaceAll(RegExp('[^0-9]'), '');
    return d == null || d.length < 7 ? null : d.substring(d.length - 9);
  }

  /// What merging [mergedId] would move, per table with any rows.
  Future<MergeImpact> impact(int mergedId) async => {
    for (final t in mergedTables)
      if (await _count(t, mergedId) case final n when n > 0) t: n,
  };

  Future<int> _count(String table, int clientId) async =>
      (await _db
              .customSelect(
                'SELECT count(*) AS n FROM $table WHERE client_id = ?',
                variables: [Variable.withInt(clientId)],
              )
              .getSingle())
          .read<int>('n');

  /// Merges [mergedId] into [keptId] after the person confirmed it: every
  /// row of [mergedTables] moves, each move is recorded for an exact undo,
  /// and the merged client is archived. Names on older rows, invoice
  /// numbers and amounts are unchanged. Returns the merge id.
  Future<int> merge({
    required int keptId,
    required int mergedId,
    required DateTime at,
  }) => _db.transaction(() async {
    if (keptId == mergedId) throw ArgumentError('A client is itself');
    final kept = await _client(keptId);
    final merged = await _client(mergedId);
    if (kept.archivedAt != null || merged.archivedAt != null) {
      throw StateError('Only live clients merge');
    }
    final id = await _db
        .into(_db.clientMerges)
        .insert(
          ClientMergesCompanion.insert(
            keptClientId: keptId,
            mergedClientId: mergedId,
            mergedAt: at,
          ),
        );
    for (final t in mergedTables) {
      final rows = await _db
          .customSelect(
            'SELECT id FROM $t WHERE client_id = ?',
            variables: [Variable.withInt(mergedId)],
          )
          .get();
      for (final r in rows) {
        await _db
            .into(_db.clientMergeMoves)
            .insert(
              ClientMergeMovesCompanion.insert(
                mergeId: id,
                movedTable: t,
                rowId: r.read<int>('id'),
              ),
            );
      }
      await _db.customStatement(
        'UPDATE $t SET client_id = ? WHERE client_id = ?',
        [keptId, mergedId],
      );
    }
    await (_db.update(_db.clients)..where((c) => c.id.equals(mergedId))).write(
      ClientsCompanion(archivedAt: Value(at)),
    );
    return id;
  });

  /// Merges not undone, newest first.
  Future<List<ClientMergeRecord>> merges() =>
      (_db.select(_db.clientMerges)
            ..where((m) => m.undoneAt.isNull())
            ..orderBy([(m) => OrderingTerm.desc(m.mergedAt)]))
          .get();

  /// Whether merge [m] can still be undone at [at].
  static bool undoable(ClientMergeRecord m, DateTime at) =>
      m.undoneAt == null &&
      at.difference(m.mergedAt) <= const Duration(days: mergeUndoDays);

  /// Undoes merge [mergeId] within 30 days: exactly the rows it moved go
  /// back, rows added to the kept client since stay, and the merged
  /// client is live again. The merge row stays, marked undone.
  Future<void> undo(int mergeId, {required DateTime at}) =>
      _db.transaction(() async {
        final m = await (_db.select(
          _db.clientMerges,
        )..where((r) => r.id.equals(mergeId))).getSingle();
        if (!undoable(m, at)) {
          throw StateError('This merge can no longer be undone');
        }
        final moves = await (_db.select(
          _db.clientMergeMoves,
        )..where((r) => r.mergeId.equals(mergeId))).get();
        for (final mv in moves) {
          if (!mergedTables.contains(mv.movedTable)) continue;
          await _db.customStatement(
            'UPDATE ${mv.movedTable} SET client_id = ? '
            'WHERE id = ? AND client_id = ?',
            [m.mergedClientId, mv.rowId, m.keptClientId],
          );
        }
        await (_db.update(_db.clients)
              ..where((c) => c.id.equals(m.mergedClientId)))
            .write(const ClientsCompanion(archivedAt: Value(null)));
        await (_db.update(_db.clientMerges)..where((r) => r.id.equals(mergeId)))
            .write(ClientMergesCompanion(undoneAt: Value(at)));
      });

  Future<ClientRecord> _client(int id) =>
      (_db.select(_db.clients)..where((c) => c.id.equals(id))).getSingle();
}

final consultingClientsRepositoryProvider =
    Provider<ConsultingClientsRepository>(
      (ref) => ConsultingClientsRepository(ref.watch(appDatabaseProvider)),
    );
