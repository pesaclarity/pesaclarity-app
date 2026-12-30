import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/ledger/ledger_entry.dart';
import '../../domain/plan/bill_placements.dart';
import '../../domain/plan/month_plan.dart';
import '../../domain/plan/plan_payment.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'bill_allocations_repository.dart';
import 'ledger_answers.dart';
import 'plan_repository.dart';
import 'transactions_repository.dart';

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

  /// Live payments whose due date falls in [month], oldest first. One
  /// matched to a transaction that no longer exists reads as waiting
  /// again, so the bill counts as paid rather than nowhere (P3); the row
  /// is left as it is.
  Future<List<PlanPayment>> inMonth(YearMonth month) async => _withLostMatches(
    await (_db.select(_db.planPayments)
          ..where(
            (p) =>
                p.undoneAt.isNull() &
                p.dueOn.isBiggerOrEqualValue(month.startInstant) &
                p.dueOn.isSmallerThanValue(month.endInstant),
          )
          ..orderBy([(p) => OrderingTerm.asc(p.dueOn)]))
        .get(),
  );

  /// [payments], each matched to a transaction that is gone read as
  /// waiting.
  Future<List<PlanPayment>> _withLostMatches(List<PlanPayment> payments) async {
    final matched = {
      for (final p in payments)
        if (p.status == PlanPaymentStatus.matched.stored)
          ?p.matchedTransactionId,
    };
    if (matched.isEmpty) return payments;
    final t = _db.transactions;
    final kept = {
      for (final row
          in await (_db.selectOnly(t)
                ..addColumns([t.id])
                ..where(t.id.isIn(matched)))
              .get())
        row.read(t.id)!,
    };
    return [
      for (final p in payments)
        if (p.status == PlanPaymentStatus.matched.stored &&
            !kept.contains(p.matchedTransactionId))
          p.copyWith(
            status: PlanPaymentStatus.waiting.stored,
            matchedTransactionId: const Value(null),
          )
        else
          p,
    ];
  }

  /// The transaction that is payment [p], or null, matched only on proof
  /// (DB-19): one whose receipt number is its reference, or an outflow of
  /// the same amount within [planMatchDays] of the day marked paid, on its
  /// account when one was given, that the person filed under the bill's own
  /// category or linked to the debt the bill repays. A category the app
  /// guessed (the categoriser's suggestion or the payee's default) never
  /// matches by itself: it is a likely duplicate for the person ([_look]).
  /// A payment in another category is never taken for the bill (P1). One
  /// already matched to another live payment is never taken twice.
  Future<int?> findMatch(PlanPayment p) async => (await _look(p)).match;

  /// [findMatch], and when it finds nothing, a likely duplicate, left for
  /// the person and never matched by itself (DB-20): an outflow of the same
  /// amount that the person filed under the bill's category further from
  /// the day marked paid but in the month the bill is due (P2), or one the
  /// app only guessed is in the bill's category, near or far.
  Future<({int? match, int? likely})> _look(PlanPayment p) async {
    // Guesses the person said are not this payment ([notSamePayment]).
    final notThis = {
      for (final (payment, transaction) in await _notSame())
        if (payment == p.id) transaction,
    };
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
    final byReference = p.reference == null
        ? const <TransactionRecord>[]
        : await (_db.select(t)..where(
                (x) =>
                    x.receiptNo.equals(p.reference!) &
                    x.direction.equalsValue(TransactionDirection.outflow),
              ))
              .get();
    for (final x in byReference) {
      if (!taken.contains(x.id)) return (match: x.id, likely: null);
    }
    final bill = await (_db.select(
      _db.recurring,
    )..where((r) => r.id.equals(p.recurringId))).getSingleOrNull();
    final category = bill?.categoryId;
    final debt = bill?.debtId;
    if (category == null && debt == null) return (match: null, likely: null);
    const window = Duration(days: planMatchDays);
    final soonest = p.paidOn.subtract(window);
    final latest = p.paidOn.add(window).add(const Duration(days: 1));
    final due = CalendarDate.local(p.dueOn).yearMonth;
    final from = soonest.isBefore(due.startInstant)
        ? soonest
        : due.startInstant;
    final to = latest.isAfter(due.endInstant) ? latest : due.endInstant;
    final query =
        _db.select(t).join([
            leftOuterJoin(_db.payees, _db.payees.id.equalsExp(t.payeeId)),
          ])
          ..where(
            t.direction.equalsValue(TransactionDirection.outflow) &
                t.amountMinor.equals(p.amountMinor) &
                t.occurredAt.isBiggerOrEqualValue(from) &
                t.occurredAt.isSmallerThanValue(to) &
                (p.accountId == null
                    ? const Constant(true)
                    : t.accountId.equals(p.accountId!)),
          )
          ..orderBy([OrderingTerm.asc(t.occurredAt)]);
    int? likely;
    for (final row in await query.get()) {
      final x = row.readTable(t);
      if (taken.contains(x.id)) continue;
      // Proof: the person filed it under the bill's category, or linked it
      // to the debt the bill repays.
      final proven =
          (category != null && x.categoryOverrideId == category) ||
          (debt != null && x.debtId == debt);
      // A guess: what the payee's default or the categoriser suggests,
      // with nothing the person chose.
      final guessed =
          !proven &&
          category != null &&
          x.categoryOverrideId == null &&
          (row.readTableOrNull(_db.payees)?.defaultCategoryId ??
                  x.autoCategoryId) ==
              category;
      if (!proven && !guessed) continue;
      final close =
          !x.occurredAt.isBefore(soonest) && x.occurredAt.isBefore(latest);
      if (proven && close) return (match: x.id, likely: null);
      if (notThis.contains(x.id)) continue;
      likely ??= x.id;
    }
    return (match: null, likely: likely);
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
    final row = await (_db.select(
      _db.planPayments,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    final p = row == null ? null : (await _withLostMatches([row])).single;
    if (p == null || p.undoneAt != null || p.status != 'waiting') {
      return false;
    }
    final found = await findMatch(p);
    if (found == null) return false;
    await match(id, found);
    return true;
  }

  /// The bills marked paid that count in [plan] now, without changing
  /// anything, and the guessed transactions held out meanwhile (DB-20).
  /// Plan, notifications, month close, Home's upcoming bills, health
  /// index and forecast, and Safe to spend all read it, so a payment counts
  /// once everywhere: only a match on proof ([findMatch]) takes a mark's
  /// place; while a likely duplicate's question is open the mark counts
  /// and the guess is held out of the categories ([BillsMarkedPaid]).
  /// Guesses are held out whatever month they fall in, so a guess in the
  /// next month does not count beside a mark in this one.
  ///
  /// With [stillIn], what is set aside for bills: a mark still waiting that
  /// names one of these accounts, with no transaction found for it and no
  /// "Same payment?" question open, is left out, so its bill stays set
  /// aside. No money has left that account yet as far as its balance
  /// knows (audit SB-12).
  Future<BillsMarkedPaid> markedPaid(
    MonthPlan plan, {
    Set<int> stillIn = const {},
  }) async {
    final marked = await inMonth(plan.month);
    final found = <int, int>{};
    for (final p in marked) {
      if (PlanPaymentStatus.of(p.status) == PlanPaymentStatus.matched) {
        continue;
      }
      if ((await _look(p)).match case final transaction?) {
        found[p.id] = transaction;
      }
    }
    final guesses = await openGuesses();
    bool moneyStillIn(PlanPayment p) =>
        PlanPaymentStatus.of(p.status) == PlanPaymentStatus.waiting &&
        stillIn.contains(p.accountId) &&
        !found.containsKey(p.id) &&
        !guesses.containsKey(p.id);
    return BillsMarkedPaid(
      bills: markedPaidBillsOf(plan, [
        for (final p in marked)
          if (!moneyStillIn(p)) p,
      ], found),
      heldOut: {...guesses.values},
      placed: await _placed(marked, found),
    );
  }

  /// Payments placed on bills, with each transaction matched (or found)
  /// for a mark placed on the mark's bill, up to what either holds
  /// (Phase 1, S3, SB-6c): "Same payment?" Yes pays that bill, not its
  /// category.
  Future<BillPlacements> _placed(
    List<PlanPayment> marked,
    Map<int, int> found,
  ) async {
    var placed = await BillAllocationsRepository(_db).placements();
    final from = placed.fromEntries;
    for (final p in marked) {
      final tx = PlanPaymentStatus.of(p.status) == PlanPaymentStatus.matched
          ? p.matchedTransactionId
          : found[p.id];
      if (tx == null) continue;
      final row = await (_db.select(
        _db.transactions,
      )..where((t) => t.id.equals(tx))).getSingleOrNull();
      if (row == null) continue;
      final already = from[tx] ?? 0;
      final room = row.amountMinor - already;
      final amount = p.amountMinor < room ? p.amountMinor : room;
      if (amount <= 0) continue;
      placed = placed.withEntry(tx, {
        BillRef.recurring(p.recurringId, CalendarDate.local(p.dueOn)): amount,
      });
      from[tx] = already + amount;
    }
    return placed;
  }

  /// What bills marked paid add to each category of [plan] now
  /// ([markedPaid]).
  Future<Map<int?, int>> markedPaidMinor(MonthPlan plan) async =>
      (await markedPaid(plan)).byCategory;

  /// The bills behind [markedPaidMinor], each with the day it was paid.
  Future<List<MarkedPaidBill>> markedPaidBills(MonthPlan plan) async =>
      (await markedPaid(plan)).bills;

  /// Every live payment not matched on proof whose likely duplicate's
  /// question is open: payment id to the guessed transaction (DB-20).
  Future<Map<int, int>> openGuesses() async {
    final live = await _withLostMatches(
      await (_db.select(
        _db.planPayments,
      )..where((p) => p.undoneAt.isNull())).get(),
    );
    final open = <int, int>{};
    for (final p in live) {
      if (PlanPaymentStatus.of(p.status) == PlanPaymentStatus.matched) {
        continue;
      }
      final (:match, :likely) = await _look(p);
      if (match == null && likely != null) open[p.id] = likely;
    }
    return open;
  }

  /// "Same payment?" Yes for payment [id]: its likely duplicate is matched
  /// to it, so the transaction counts and the mark does not. False when
  /// it has none.
  Future<bool> sameAsGuess(int id) async {
    final guess = (await openGuesses())[id];
    if (guess == null) return false;
    await match(id, guess);
    return true;
  }

  /// "Same payment?" No for payment [id]: its likely duplicate is never
  /// offered for it again and counts as any other payment; the mark keeps
  /// counting. Kept in the settings (no schema change).
  Future<void> notSamePayment(int id) async {
    final guess = (await openGuesses())[id];
    if (guess == null) return;
    // Kept in `dismissed_matches` (version 102, DB-43), and the
    // `plan.notSamePayment` setting for one release.
    await LedgerAnswers.dismiss(_db, LedgerAnswers.planPayment, id, guess);
    // Plan and every reader of marked bills follow the payments table.
    _db.notifyUpdates({TableUpdate.onTable(_db.planPayments)});
  }

  /// The (payment, transaction) pairs the person said are not the same.
  Future<List<(int, int)>> _notSame() =>
      LedgerAnswers.dismissed(_db, LedgerAnswers.planPayment);

  /// Bills marked paid with no transaction found for them, as spending
  /// paid from outside the app (L1-3), dated in `[from, to)`, oldest
  /// first: what Insights, Home and the books count, as Plan counts
  /// [markedPaidMinor]. A payment counts while nothing is matched to it on
  /// proof, by the rules [matchWaiting] keeps, so it never counts beside
  /// its transaction. While a likely duplicate's question is open the
  /// transaction counts here instead of the mark (Plan holds the guess out
  /// and counts the mark: the same amount); after No both count (DB-20).
  /// An undone one never counts. Each is on no account ([outsidePaymentEntryId]) and moves no
  /// balance. It is dated the day it was paid, kept inside the month the
  /// bill is due, where Plan counts it.
  Future<List<LedgerEntry>> outsidePayments({
    required DateTime from,
    required DateTime to,
  }) async {
    final live = await _withLostMatches(
      await (_db.select(
        _db.planPayments,
      )..where((p) => p.undoneAt.isNull())).get(),
    );
    final ticked = await _tickedItems(from: from, to: to);
    if (live.isEmpty) return ticked;
    final bills = {
      for (final r in await _db.select(_db.recurring).get()) r.id: r,
    };
    final categories = {
      for (final c in await _db.select(_db.categories).get()) c.id: c,
    };
    final out = <LedgerEntry>[];
    for (final p in live) {
      if (PlanPaymentStatus.of(p.status) == PlanPaymentStatus.matched) {
        continue;
      }
      final bill = bills[p.recurringId];
      if (bill == null) continue;
      final due = CalendarDate.local(p.dueOn).yearMonth;
      final paid = CalendarDate.local(p.paidOn);
      final day = paid.isBefore(due.firstDay)
          ? due.firstDay
          : paid.isAfter(due.lastDay)
          ? due.lastDay
          : paid;
      final at = day.startInstant;
      if (at.isBefore(from) || !at.isBefore(to)) continue;
      // Matched on proof, the transaction counts. While a likely
      // duplicate's question is open, Home and Insights count the real
      // transaction rather than the mark, so the payment counts once there
      // too (DB-20).
      final (:match, :likely) = await _look(p);
      if (match != null || likely != null) continue;
      final category = categories[bill.categoryId];
      final parent = category?.parentId;
      out.add(
        LedgerEntry(
          id: outsidePaymentEntryId(p.id),
          accountId: 0,
          occurredAt: at,
          amountMinor: p.amountMinor,
          direction: TransactionDirection.outflow,
          kind: TransactionKind.paybill,
          categoryId: parent ?? category?.id,
          subcategoryId: parent == null ? null : category?.id,
          categoryType: category?.type,
          source: TransactionSource.manual,
          payeeName: bill.name,
          note: bill.name,
        ),
      );
    }
    out.addAll(ticked);
    return out..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  }

  /// One-offs and arrears ticked paid (SB-16, D-20): what their
  /// transactions did not pay, as [MonthReview] reads it for Plan, dated
  /// the day each was ticked (its month's last day for one ticked before
  /// version 112), in `[from, to)`.
  Future<List<LedgerEntry>> _tickedItems({
    required DateTime from,
    required DateTime to,
  }) async {
    final ticked = await (_db.select(
      _db.budgetItems,
    )..where((b) => b.isPaid.equals(true))).get();
    if (ticked.isEmpty) return const [];
    CalendarDate dayOf(BudgetItem b) {
      final month = YearMonth.fromKey(b.month);
      final paid = b.paidOn;
      if (paid == null) return month.lastDay;
      final day = CalendarDate.local(paid);
      return day.isBefore(month.firstDay)
          ? month.firstDay
          : day.isAfter(month.lastDay)
          ? month.lastDay
          : day;
    }

    final inRange = [
      for (final b in ticked)
        if (!dayOf(b).startInstant.isBefore(from) &&
            dayOf(b).startInstant.isBefore(to))
          b,
    ];
    if (inRange.isEmpty) return const [];
    final categories = {
      for (final c in await _db.select(_db.categories).get()) c.id: c,
    };
    final plans = DriftPlanRepository(_db);
    final transactions = DriftTransactionsRepository(_db);
    final out = <LedgerEntry>[];
    for (final key in {for (final b in inRange) b.month}) {
      final month = YearMonth.fromKey(key);
      final plan = await plans.monthPlan(month);
      final marked = await markedPaid(plan);
      final review = MonthReview.of(
        plan,
        await transactions.categoryEntries(
          from: month.startInstant,
          to: month.next.startInstant,
        ),
        markedPaidMinor: marked.byCategory,
        heldOut: marked.heldOut,
        placements: marked.placements,
      );
      for (final b in inRange) {
        if (b.month != key) continue;
        final rest = review.paidOutsideMinor[b.id] ?? 0;
        if (rest <= 0) continue;
        final category = categories[b.categoryId];
        final parent = category?.parentId;
        out.add(
          LedgerEntry(
            id: tickedItemEntryId(b.id),
            accountId: 0,
            occurredAt: dayOf(b).startInstant,
            amountMinor: rest,
            direction: TransactionDirection.outflow,
            kind: TransactionKind.paybill,
            categoryId: parent ?? category?.id,
            subcategoryId: parent == null ? null : category?.id,
            categoryType: category?.type,
            source: TransactionSource.manual,
            payeeName: b.name,
            note: b.name,
          ),
        );
      }
    }
    return out;
  }

  /// What [matchWaiting] finds now, without changing anything: each
  /// waiting payment whose transaction has come, to be matched
  /// ([matches]), and the payments found again as possible duplicates
  /// ([duplicates]), payment id to transaction id. A final payment is not
  /// matched; one whose transaction turns up anyway is a possible
  /// duplicate, as is a waiting payment with only a likely duplicate
  /// ([_look]). Plan reads this; the matching runs in `LedgerJobs` (DB-17).
  Future<({Map<int, int> matches, Map<int, int> duplicates})>
  lookWaiting() async {
    final matches = <int, int>{};
    final duplicates = <int, int>{};
    final live = await _withLostMatches(
      await (_db.select(
        _db.planPayments,
      )..where((p) => p.undoneAt.isNull())).get(),
    );
    for (final p in live) {
      if (PlanPaymentStatus.of(p.status) == PlanPaymentStatus.matched) {
        continue;
      }
      final (:match, :likely) = await _look(p);
      if (match != null &&
          PlanPaymentStatus.of(p.status) == PlanPaymentStatus.waiting) {
        matches[p.id] = match;
      } else if (match ?? likely case final found?) {
        duplicates[p.id] = found;
      }
    }
    return (matches: matches, duplicates: duplicates);
  }

  /// Matches every waiting payment that has its transaction now, as
  /// [lookWaiting] finds them, and returns the possible duplicates.
  Future<Map<int, int>> matchWaiting() async {
    final (:matches, :duplicates) = await lookWaiting();
    for (final MapEntry(key: payment, value: transaction) in matches.entries) {
      await match(payment, transaction);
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
        bill: BillRef.recurring(p.recurringId, CalendarDate.local(p.dueOn)),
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

/// [entries] (oldest first) with [outside], bills paid from outside the
/// app ([PlanPaymentsRepository.outsidePayments]), merged by time.
List<LedgerEntry> withOutsidePayments(
  List<LedgerEntry> entries,
  List<LedgerEntry> outside,
) {
  if (outside.isEmpty) return entries;
  final merged = <LedgerEntry>[];
  var o = 0;
  for (final e in entries) {
    while (o < outside.length && outside[o].occurredAt.isBefore(e.occurredAt)) {
      merged.add(outside[o++]);
    }
    merged.add(e);
  }
  return merged..addAll(outside.skip(o));
}
