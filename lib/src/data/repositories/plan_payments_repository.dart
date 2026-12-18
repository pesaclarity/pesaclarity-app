import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/plan/month_plan.dart';
import '../../domain/plan/plan_payment.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Plan items marked paid without a transaction (mockup 17, schema 81).
///
/// A payment marked here counts once towards its bill's category in Plan
/// while no real transaction is found for it. When the message or
/// statement line arrives, it is matched and the transaction counts
/// instead, never both. Undo keeps the row and sets `undone_at`; nothing
/// is deleted.
class PlanPaymentsRepository {
  PlanPaymentsRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Marks recurring bill [recurringId], due [dueOn], paid. [accountId]
  /// null is "an account not in the app". [proofText], a pasted
  /// confirmation message, is kept as a document beside it. Refuses a
  /// second live payment for the same due date (the duplicate guard) and
  /// an amount that is not positive. Returns its id.
  Future<int> markPaid({
    required int recurringId,
    required CalendarDate dueOn,
    required int amountMinor,
    required CalendarDate paidOn,
    int? accountId,
    String? reference,
    String? proofText,
    ProofFile? proofFile,
    String? note,
  }) => _db.transaction(() async {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be > 0');
    }
    final live =
        await (_db.select(_db.planPayments)..where(
              (p) =>
                  p.recurringId.equals(recurringId) &
                  p.dueOn.equals(dueOn.startInstant) &
                  p.undoneAt.isNull(),
            ))
            .get();
    if (live.isNotEmpty) {
      throw StateError('Already marked paid for this due date');
    }
    final now = _clock();
    int? proof;
    final pasted = proofText?.trim();
    var keptNote = note;
    if (proofFile != null) {
      // One file per payment (mockup 22): the photo or PDF is the proof
      // document; a pasted message goes with the note so it is not lost.
      proof = await _insertProof(proofFile, now);
      if (pasted != null && pasted.isNotEmpty) {
        final n = note?.trim() ?? '';
        keptNote = [if (n.isNotEmpty) n, 'Pasted message: $pasted'].join('\n');
      }
    } else if (pasted != null && pasted.isNotEmpty) {
      proof = await _db
          .into(_db.documentFiles)
          .insert(
            DocumentFilesCompanion.insert(
              kind: planProofKind,
              name: 'Confirmation message',
              mimeType: 'text/plain',
              bytes: utf8.encode(pasted),
              addedAt: now,
            ),
          );
    }
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    return _db
        .into(_db.planPayments)
        .insert(
          PlanPaymentsCompanion.insert(
            recurringId: recurringId,
            dueOn: dueOn.startInstant,
            amountMinor: amountMinor,
            paidOn: paidOn.startInstant,
            accountId: Value(accountId),
            reference: Value(clean(reference)),
            proofDocumentId: Value(proof),
            note: Value(clean(keptNote)),
            createdAt: now,
          ),
        );
  });

  Future<int> _insertProof(ProofFile f, DateTime at) => _db
      .into(_db.documentFiles)
      .insert(
        DocumentFilesCompanion.insert(
          kind: planProofKind,
          name: f.name,
          mimeType: f.mimeType,
          bytes: f.bytes,
          addedAt: at,
        ),
      );

  /// The proof kept for payment [id], or null.
  Future<ProofFile?> proof(int id) async {
    final p = await (_db.select(
      _db.planPayments,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    final doc = p?.proofDocumentId;
    if (doc == null) return null;
    final f = await (_db.select(
      _db.documentFiles,
    )..where((d) => d.id.equals(doc))).getSingleOrNull();
    if (f == null) return null;
    return (name: f.name, mimeType: f.mimeType, bytes: f.bytes);
  }

  /// Attaches [file] to payment [id] as its one proof: a file kept before
  /// is deleted from the phone once the new one is in. The payment itself
  /// does not change.
  Future<void> attachProof(int id, ProofFile file) => _db.transaction(() async {
    final p = await (_db.select(
      _db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    final doc = await _insertProof(file, _clock());
    await (_db.update(_db.planPayments)..where((r) => r.id.equals(id))).write(
      PlanPaymentsCompanion(proofDocumentId: Value(doc)),
    );
    await _deleteDocument(p.proofDocumentId);
  });

  /// Removes payment [id]'s proof and deletes its file from the phone.
  /// The payment stays marked paid.
  Future<void> removeProof(int id) => _db.transaction(() async {
    final p = await (_db.select(
      _db.planPayments,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (p?.proofDocumentId == null) return;
    await (_db.update(_db.planPayments)..where((r) => r.id.equals(id))).write(
      const PlanPaymentsCompanion(proofDocumentId: Value(null)),
    );
    await _deleteDocument(p!.proofDocumentId);
  });

  Future<void> _deleteDocument(int? id) async {
    if (id == null) return;
    await (_db.delete(_db.documentFiles)..where((d) => d.id.equals(id))).go();
  }

  /// Undoes payment [id]: kept, with `undone_at` set, so it stops counting.
  Future<void> undo(int id) =>
      (_db.update(_db.planPayments)
            ..where((p) => p.id.equals(id) & p.undoneAt.isNull()))
          .write(PlanPaymentsCompanion(undoneAt: Value(_clock())));

  /// "Confirm as final": no message will come, so stop looking.
  Future<void> confirmFinal(int id) =>
      (_db.update(_db.planPayments)..where(
            (p) =>
                p.id.equals(id) &
                p.undoneAt.isNull() &
                p.status.equals('waiting'),
          ))
          .write(const PlanPaymentsCompanion(status: Value('final')));

  /// Live payments whose due date falls in [month], oldest first.
  Future<List<PlanPayment>> inMonth(YearMonth month) =>
      (_db.select(_db.planPayments)
            ..where(
              (p) =>
                  p.undoneAt.isNull() &
                  p.dueOn.isBiggerOrEqualValue(month.startInstant) &
                  p.dueOn.isSmallerThanValue(month.endInstant),
            )
            ..orderBy([(p) => OrderingTerm.asc(p.dueOn)]))
          .get();

  /// The transaction that is payment [p], or null: an outflow of the same
  /// amount within [planMatchDays] of the day paid (on its account when
  /// one was given), or one whose receipt number is its reference. One
  /// already matched to another live payment is never taken twice.
  Future<int?> findMatch(PlanPayment p) async {
    final taken = {
      for (final o
          in await (_db.select(_db.planPayments)..where(
                (o) =>
                    o.undoneAt.isNull() &
                    o.matchedTransactionId.isNotNull() &
                    o.id.equals(p.id).not(),
              ))
              .get())
        o.matchedTransactionId!,
    };
    final t = _db.transactions;
    const window = Duration(days: planMatchDays);
    final byReference = p.reference == null
        ? const <TransactionRecord>[]
        : await (_db.select(t)..where(
                (x) =>
                    x.receiptNo.equals(p.reference!) &
                    x.direction.equalsValue(TransactionDirection.outflow),
              ))
              .get();
    final byAmount =
        await (_db.select(t)
              ..where(
                (x) =>
                    x.direction.equalsValue(TransactionDirection.outflow) &
                    x.amountMinor.equals(p.amountMinor) &
                    x.occurredAt.isBiggerOrEqualValue(
                      p.paidOn.subtract(window),
                    ) &
                    x.occurredAt.isSmallerThanValue(
                      p.paidOn.add(window).add(const Duration(days: 1)),
                    ) &
                    (p.accountId == null
                        ? const Constant(true)
                        : x.accountId.equals(p.accountId!)),
              )
              ..orderBy([(x) => OrderingTerm.asc(x.occurredAt)]))
            .get();
    for (final x in [...byReference, ...byAmount]) {
      if (!taken.contains(x.id)) return x.id;
    }
    return null;
  }

  /// Matches payment [id] to [transactionId]: from then on the
  /// transaction counts and the payment does not.
  Future<void> match(int id, int transactionId) =>
      (_db.update(
        _db.planPayments,
      )..where((p) => p.id.equals(id) & p.undoneAt.isNull())).write(
        PlanPaymentsCompanion(
          status: const Value('matched'),
          matchedTransactionId: Value(transactionId),
        ),
      );

  /// "Match now" for payment [id]; whether a transaction was found.
  Future<bool> matchNow(int id) async {
    final p = await (_db.select(
      _db.planPayments,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (p == null || p.undoneAt != null || p.status != 'waiting') {
      return false;
    }
    final found = await findMatch(p);
    if (found == null) return false;
    await match(id, found);
    return true;
  }

  /// What bills marked paid add to each category of [plan] now, without
  /// changing anything: payments whose transaction has not been found, so
  /// a bill marked paid is not still due and nothing counts twice. Plan
  /// reads the same once [matchWaiting] has run.
  Future<Map<int?, int>> markedPaidMinor(MonthPlan plan) async =>
      markedPaidTotals(await markedPaidBills(plan));

  /// The bills behind [markedPaidMinor], each with the day it was paid.
  Future<List<MarkedPaidBill>> markedPaidBills(MonthPlan plan) async {
    final marked = await inMonth(plan.month);
    final found = <int, int>{};
    for (final p in marked) {
      if (PlanPaymentStatus.of(p.status) == PlanPaymentStatus.matched) {
        continue;
      }
      final transaction = await findMatch(p);
      if (transaction != null) found[p.id] = transaction;
    }
    return markedPaidBillsOf(plan, marked, found);
  }

  /// Matches every waiting payment that has its transaction now. A final
  /// payment is not matched; one whose transaction turns up anyway is
  /// returned as a possible duplicate (payment id to transaction id).
  Future<Map<int, int>> matchWaiting() async {
    final duplicates = <int, int>{};
    for (final p
        in await (_db.select(_db.planPayments)..where(
              (p) => p.undoneAt.isNull() & p.status.isIn(['waiting', 'final']),
            ))
            .get()) {
      final found = await findMatch(p);
      if (found == null) continue;
      if (PlanPaymentStatus.of(p.status) == PlanPaymentStatus.final_) {
        duplicates[p.id] = found;
      } else {
        await match(p.id, found);
      }
    }
    return duplicates;
  }
}

/// What [marked] adds to each category of [plan]: payments neither
/// matched to a transaction nor found again as [duplicates].
Map<int?, int> markedPaidByCategory(
  MonthPlan plan,
  Iterable<PlanPayment> marked,
  Map<int, int> duplicates,
) => markedPaidTotals(markedPaidBillsOf(plan, marked, duplicates));

/// The bills behind [markedPaidByCategory], each with the day it was paid.
List<MarkedPaidBill> markedPaidBillsOf(
  MonthPlan plan,
  Iterable<PlanPayment> marked,
  Map<int, int> duplicates,
) {
  final out = <MarkedPaidBill>[];
  for (final p in marked) {
    if (p.status == 'matched' || duplicates.containsKey(p.id)) continue;
    final line = plan.lines
        .where(
          (l) =>
              l.source == PlanLineSource.recurring &&
              l.sourceId == p.recurringId,
        )
        .firstOrNull;
    if (line == null) continue;
    out.add(
      MarkedPaidBill(
        categoryId: line.categoryId,
        paidOn: CalendarDate.local(p.paidOn),
        amountMinor: p.amountMinor,
      ),
    );
  }
  return out;
}

/// The document kind of a payment's proof.
const planProofKind = 'planProof';

final planPaymentsRepositoryProvider = Provider<PlanPaymentsRepository>(
  (ref) => PlanPaymentsRepository(ref.watch(appDatabaseProvider)),
);
