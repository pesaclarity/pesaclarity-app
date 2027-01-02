import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/accounts/mpesa_lines.dart';
import '../../domain/spaces/account_ownership.dart'
    show routeByAccount, routeByUser;
import '../../domain/spaces/move_outcome.dart';
import '../../domain/spaces/space.dart';
import '../../domain/spaces/space_categories.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import '../database/space_databases.dart';
import 'account_items.dart' show accountSubject;
import 'category_seeds.dart';
import 'firefly_triggers.dart';
import 'message_links.dart';
import 'message_reads_repository.dart';
import 'savings_links.dart';
import 'space_move_journal.dart';

/// Switches a transaction from the open space to another (decision 0027,
/// section 2): from then on it shows only in that space, in its Activity,
/// totals, reports, search and exports. A transaction is always in exactly
/// one space, and can be switched as often as the person likes.
abstract interface class SpaceMoveRepository {
  /// Switches [transactionId] to [spaceId].
  ///
  /// * One read from a message or statement, on an account that lives in
  ///   the open space, goes to [spaceId] on the owner's account there ("On
  ///   your M-Pesa"), with its amount, time, name, category, fee and code
  ///   but no balance. The open space keeps a balance record on the account
  ///   (the amount, time, fee, code and the balance its message printed),
  ///   posted against Held for [spaceId], so the account still adds up and
  ///   the message is never read in again.
  /// * One switched in earlier, on the owner's account, goes back: the
  ///   balance record turns back into the transaction where its account
  ///   lives, with the details this space held, and Held for is as it was.
  /// * A payment out of a business's own account switched to Personal is
  ///   "This was for me" ([forMe]), unless it follows its account's owner
  ///   there (`account`, HX-4): then it is switched as any other.
  /// * A purchase in Personal paid with a business's money switched to that
  ///   business is "This was for the business" ([forTheBusiness]).
  /// * One typed by hand on an account no messages are read into moves
  ///   outright, onto the account of the same name there, and leaves
  ///   nothing behind.
  ///
  /// Its category comes along when [spaceId] has one with the same key, or
  /// is [toCategoryId]; with neither it waits for review there (HX-6, D15),
  /// money in included: never filed as Sales by default. A payment held by
  /// an invoice, a client's receipt or credit, or a reimbursable expense
  /// stays where it is ([heldFromMove]). A payment into or out of
  /// a savings account the app keeps stays where it is (see
  /// `isSavingsLinked`).
  ///
  /// [routeSource] says why it moved (`transactions.route_source`): the
  /// person's own choice, `user`, unless the router moved it by a rule
  /// (`rule`) or by who owns its account (`account`). A row the person
  /// placed is never moved by the router again. Null puts one back as
  /// nothing decided, as an Undo does.
  ///
  /// Returns how it turned out ([MoveOutcome]).
  Future<MoveOutcome> move(
    int transactionId,
    String spaceId, {
    int? toCategoryId,
    String? routeSource = routeByUser,
  });

  /// "This was for me" on [transactionId], a payment out of a business's
  /// own account (decision 0027, section 6): in the business it becomes
  /// Paid yourself, never a cost; Personal gets the purchase, with no
  /// Personal account going down, "Paid from" the business. Personal files
  /// it under [personalCategoryId], or later.
  Future<MoveOutcome> forMe(int transactionId, {int? personalCategoryId});

  /// "This was for the business" on a purchase with the business's money,
  /// from either side: Personal's entry goes and Paid yourself becomes a
  /// cost, under [costCategoryId] or not yet sorted.
  Future<MoveOutcome> forTheBusiness(int transactionId, {int? costCategoryId});

  /// The categories in [spaceId], to choose one for what moves there.
  Future<List<({int id, String name})>> categoriesIn(String spaceId);

  /// Keeps the parts of this space's split payments that belong to
  /// another space placed there, as payments of their own on the owner's
  /// account (as [move] does with a whole payment); here they post against
  /// Held for that space. Each part is placed once, follows its split as
  /// it changes, and goes when its split is undone or its payment is
  /// deleted or switched away, so no money is left behind. Safe to run
  /// again: it changes nothing once every part is in place.
  Future<void> placeSplitParts();
}

class DriftSpaceMoveRepository implements SpaceMoveRepository {
  DriftSpaceMoveRepository(
    this._source,
    this._openTarget, {
    this.sourceSpaceId = personalSpaceId,
    Future<String> Function(String spaceId)? nameOf,
  }) : _nameOf =
           nameOf ?? ((id) async => id == personalSpaceId ? 'Personal' : id);

  final AppDatabase _source;

  /// The open space's id.
  final String sourceSpaceId;

  /// Opens [spaceId]'s database and says whether the caller must close it.
  final Future<(AppDatabase, bool)> Function(String spaceId) _openTarget;

  /// A space's name, for naming the accounts money between spaces keeps.
  final Future<String> Function(String spaceId) _nameOf;

  @override
  Future<List<({int id, String name})>> categoriesIn(String spaceId) async {
    final (target, close) = await _openTarget(spaceId);
    try {
      return [
        for (final c in await (target.select(
          target.categories,
        )..orderBy([(c) => OrderingTerm.asc(c.name)])).get())
          (id: c.id, name: c.name),
      ];
    } finally {
      if (close) await target.close();
    }
  }

  /// Moves each of [transactionIds] to [spaceId], as [move] does, opening
  /// that space's database once. Returns how each turned out, by outcome
  /// (D-41). A failure stops it and is rethrown, as [move]'s is: those
  /// already moved stay moved, and a copy already written is finished on
  /// the next start.
  Future<Map<MoveOutcome, int>> moveMany(
    Iterable<int> transactionIds,
    String spaceId, {
    String? routeSource = routeByUser,
  }) async {
    final (target, close) = await _openTarget(spaceId);
    try {
      final once = DriftSpaceMoveRepository(
        _source,
        (_) async => (target, false),
        sourceSpaceId: sourceSpaceId,
        nameOf: _nameOf,
      );
      final outcomes = <MoveOutcome, int>{};
      for (final id in transactionIds) {
        final outcome = await once.move(id, spaceId, routeSource: routeSource);
        outcomes.update(outcome, (n) => n + 1, ifAbsent: () => 1);
      }
      return outcomes;
    } finally {
      if (close) await target.close();
    }
  }

  Future<T> _with<T>(
    String spaceId,
    Future<T> Function(AppDatabase db) work,
  ) async {
    final (db, close) = await _openTarget(spaceId);
    try {
      return await work(db);
    } finally {
      if (close) await db.close();
    }
  }

  @override
  Future<void> placeSplitParts() async {
    final rows = await _source
        .customSelect(
          'SELECT p.transaction_id, p.position, p.amount_minor, '
          'p.category_id, p.note, p.space_id FROM transaction_parts p '
          'JOIN transactions t ON t.id = p.transaction_id '
          'JOIN accounts a ON a.id = t.account_id '
          'WHERE p.space_id IS NOT NULL AND p.space_id <> ? '
          'AND a.linked_space_id IS NULL',
          variables: [Variable(sourceSpaceId)],
          readsFrom: {
            _source.transactionParts,
            _source.transactions,
            _source.accounts,
          },
        )
        .get();
    final wanted = <String, List<QueryRow>>{};
    for (final r in rows) {
      (wanted[r.read<String>('space_id')] ??= []).add(r);
    }
    // Spaces parts were placed in before: each has Held for here.
    final held = await (_source.select(
      _source.accounts,
    )..where((a) => a.type.equalsValue(AccountType.heldForSpace))).get();
    final spaces = {
      ...wanted.keys,
      ...held.map((a) => a.linkedSpaceId).nonNulls,
    }..remove(sourceSpaceId);
    for (final spaceId in spaces) {
      try {
        await _placeIn(spaceId, wanted[spaceId] ?? const []);
      } on Object catch (error) {
        // A space that is gone or cannot open: the rest still go.
        if (kDebugMode) debugPrint('Placing parts in $spaceId failed: $error');
      }
    }
  }

  /// Makes [spaceId]'s placed parts from here exactly [parts].
  Future<void> _placeIn(String spaceId, List<QueryRow> parts) async {
    final prefix = 'part:$sourceSpaceId:';
    final want = <String, (TransactionRecord, Account, QueryRow)>{};
    for (final p in parts) {
      final tx = await (_source.select(
        _source.transactions,
      )..where((t) => t.id.equals(p.read<int>('transaction_id')))).getSingle();
      final account = await _accountOf(_source, tx.accountId);
      await ensureHeldForAccount(
        _source,
        spaceId: spaceId,
        account: account,
        spaceName: await _nameOf(spaceId),
      );
      want['$prefix${tx.id}:${p.read<int>('position')}'] = (tx, account, p);
    }
    await _with(spaceId, (target) async {
      await target.transaction(() async {
        final placed = await (target.select(
          target.transactions,
        )..where((t) => t.linkId.like('$prefix%'))).get();
        final kept = <String>{};
        for (final row in placed) {
          final w = want[row.linkId];
          final same =
              w != null &&
              !kept.contains(row.linkId) &&
              row.amountMinor == w.$3.read<int>('amount_minor') &&
              row.occurredAt == w.$1.occurredAt &&
              row.direction == w.$1.direction &&
              row.categoryOverrideId ==
                  await _partCategory(
                    target,
                    w.$3.readNullable<int>('category_id'),
                  );
          if (same) {
            kept.add(row.linkId!);
          } else {
            await (target.delete(
              target.transactions,
            )..where((t) => t.id.equals(row.id))).go();
          }
        }
        for (final MapEntry(key: link, value: (tx, account, p))
            in want.entries) {
          if (kept.contains(link)) continue;
          final owners = await ensureOwnersAccount(
            target,
            spaceId: sourceSpaceId,
            account: account,
            spaceName: await _nameOf(sourceSpaceId),
          );
          await target
              .into(target.transactions)
              .insert(
                TransactionsCompanion.insert(
                  accountId: owners,
                  occurredAt: tx.occurredAt,
                  amountMinor: p.read<int>('amount_minor'),
                  direction: tx.direction,
                  kind: Value(tx.kind),
                  currency: Value(tx.currency),
                  counterpartyKind: Value(tx.counterpartyKind),
                  counterpartyValue: Value(tx.counterpartyValue),
                  counterpartyName: Value(tx.counterpartyName),
                  item: Value(p.readNullable<String>('note') ?? tx.item),
                  categoryOverrideId: Value(
                    await _partCategory(
                      target,
                      p.readNullable<int>('category_id'),
                    ),
                  ),
                  receiptNo: Value(tx.receiptNo),
                  source: tx.source,
                  linkId: Value(link),
                  linkedSpaceId: Value(sourceSpaceId),
                ),
              );
        }
      });
    });
  }

  /// The category in [target] for a part filed under [id] here: the one
  /// with its key, else the one with its name, else none.
  Future<int?> _partCategory(AppDatabase target, int? id) async {
    final byKey = await _sameCategoryOf(target, id);
    if (byKey != null || id == null) return byKey;
    final own = await (_source.select(
      _source.categories,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    if (own == null) return null;
    return (await (target.select(target.categories)
              ..where((c) => c.name.lower().equals(own.name.toLowerCase()))
              ..limit(1))
            .getSingleOrNull())
        ?.id;
  }

  @override
  Future<MoveOutcome> move(
    int transactionId,
    String spaceId, {
    int? toCategoryId,
    String? routeSource = routeByUser,
  }) => MoveLock.run(
    sourceSpaceId,
    () => _move(
      transactionId,
      spaceId,
      toCategoryId: toCategoryId,
      routeSource: routeSource,
    ),
  );

  Future<MoveOutcome> _move(
    int transactionId,
    String spaceId, {
    int? toCategoryId,
    String? routeSource = routeByUser,
  }) async {
    const unchanged = MoveOutcome.unchanged;
    if (spaceId == sourceSpaceId) return unchanged;
    if (await isSavingsLinked(_source, transactionId)) return unchanged;
    if (await heldFromMove(_source, transactionId) != null) return unchanged;
    final tx = await (_source.select(
      _source.transactions,
    )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    if (tx == null) return unchanged;
    final account = await _accountOf(_source, tx.accountId);

    switch (account.type) {
      case AccountType.ownersAccount:
        final home = account.linkedSpaceId!;
        final (:backId, :outcome) = await _switchBack(
          tx,
          account,
          toCategoryId: toCategoryId,
          routeSource: routeSource,
        );
        if (home != spaceId && backId != null) {
          if (outcome != MoveOutcome.moved) return outcome;
          // On to a third space, from the space the account lives in, as
          // the row it became there (HX-5).
          return _with(home, (db) async {
            return DriftSpaceMoveRepository(
              db,
              _openTarget,
              sourceSpaceId: home,
              nameOf: _nameOf,
            ).move(
              backId,
              spaceId,
              toCategoryId: toCategoryId,
              routeSource: routeSource,
            );
          });
        }
        return outcome;
      case AccountType.paidBySpace:
        if (account.linkedSpaceId == spaceId) {
          return forTheBusiness(transactionId, costCategoryId: toCategoryId);
        }
        return unchanged;
      case AccountType.heldForSpace:
        // A side of Pay yourself, or a correction of the other space's part:
        // it belongs to the pair, not to one space.
        return unchanged;
      case _:
        break;
    }

    if (tx.linkId != null && tx.linkedSpaceId == spaceId) {
      // Already "This was for me": Personal has the purchase.
      return unchanged;
    }
    if (account.institutionId != null &&
        !await _reads(_source, account) &&
        await _with(spaceId, (db) => _reads(db, account))) {
      // To the space that reads its account: a copy moved here before
      // money between spaces going back, or an M-Pesa line's payments
      // following the line to the space it was given to. It takes its
      // balance with it, and is never "This was for me".
      return _moveHome(
        tx,
        account,
        spaceId,
        toCategoryId: toCategoryId,
        routeSource: routeSource,
      );
    }
    // A payment out following its account's owner to Personal (HX-4) is
    // Personal's own payment, on the owner's account there: never "This
    // was for me".
    if (spaceId == personalSpaceId &&
        sourceSpaceId != personalSpaceId &&
        routeSource != routeByAccount &&
        tx.direction == TransactionDirection.outflow) {
      return forMe(transactionId, personalCategoryId: toCategoryId);
    }
    if (account.institutionId == null &&
        tx.source == TransactionSource.manual) {
      return _moveOutright(tx, account, spaceId, toCategoryId: toCategoryId);
    }
    return _switchAway(
      tx,
      account,
      spaceId,
      toCategoryId: toCategoryId,
      routeSource: routeSource,
    );
  }

  static Future<Account> _accountOf(AppDatabase db, int id) =>
      (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();

  /// The link both sides of a switched payment share, the same however
  /// often it is made, so writing it twice changes nothing.
  String _linkOf(TransactionRecord tx) =>
      'switch:$sourceSpaceId:${tx.accountId}:'
      '${tx.dedupeKey ?? tx.messageHash ?? tx.id}';

  /// The category in [target] for what [tx] was filed under here, by key.
  Future<int?> _sameCategory(AppDatabase target, TransactionRecord tx) =>
      _sameCategoryOf(target, tx.categoryOverrideId ?? tx.autoCategoryId);

  /// The category in [target] with the key of category [id] here.
  Future<int?> _sameCategoryOf(AppDatabase target, int? id) async {
    if (id == null) return null;
    final category = await (_source.select(
      _source.categories,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    final key = category?.key;
    if (key == null) return null;
    return (await (target.select(
      target.categories,
    )..where((c) => c.key.equals(key))).getSingleOrNull())?.id;
  }

  /// A payment read on an account that lives here, switched to [spaceId]:
  /// the transaction there on the owner's account, a balance record here.
  Future<MoveOutcome> _switchAway(
    TransactionRecord tx,
    Account account,
    String spaceId, {
    int? toCategoryId,
    required String? routeSource,
  }) async {
    final link = _linkOf(tx);
    final operation = await _with(spaceId, (target) async {
      return target.transaction(() async {
        final owners = await ensureOwnersAccount(
          target,
          spaceId: sourceSpaceId,
          account: account,
          spaceName: await _nameOf(sourceSpaceId),
        );
        final done = await (target.select(
          target.transactions,
        )..where((t) => t.linkId.equals(link))).getSingleOrNull();
        if (done != null) {
          return await _recordedId(target, tx.id) ??
              await recordMove(
                target,
                source: _source,
                kind: MoveKind.switchAway,
                sourceSpaceId: sourceSpaceId,
                original: tx,
                targetTransactionId: done.id,
                linkId: link,
              );
        }
        // No Sales by default (HX-6): with no category it waits for review.
        final category = toCategoryId ?? await _sameCategory(target, tx);
        final copyId = await target
            .into(target.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: owners,
                occurredAt: tx.occurredAt,
                amountMinor: tx.amountMinor,
                direction: tx.direction,
                kind: Value(tx.kind),
                feeMinor: Value(tx.feeMinor),
                currency: Value(tx.currency),
                categoryOverrideId: Value(category),
                receiptNo: Value(tx.receiptNo),
                source: tx.source,
                dedupeKey: Value(tx.dedupeKey),
                linkId: Value(link),
                linkedSpaceId: Value(sourceSpaceId),
                routeSource: Value(routeSource),
              ).carriedFrom(tx),
            );
        await _carryAlong(target, tx.id, copyId);
        return recordMove(
          target,
          source: _source,
          kind: MoveKind.switchAway,
          sourceSpaceId: sourceSpaceId,
          original: tx,
          targetTransactionId: copyId,
          linkId: link,
        );
      });
    });
    return _finish(
      spaceId,
      operation,
      () => _finishAway(tx, account, spaceId, link),
    );
  }

  /// The source side of [_switchAway]: a balance record here, the
  /// transaction gone. Safe to run again.
  Future<void> _finishAway(
    TransactionRecord tx,
    Account account,
    String spaceId,
    String link,
  ) async {
    await _source.transaction(() async {
      await ensureHeldForAccount(
        _source,
        spaceId: spaceId,
        account: account,
        spaceName: await _nameOf(spaceId),
      );
      final kept = await (_source.select(
        _source.balanceRecords,
      )..where((r) => r.linkId.equals(link))).getSingleOrNull();
      if (kept == null) {
        await _source
            .into(_source.balanceRecords)
            .insert(
              BalanceRecordsCompanion.insert(
                accountId: tx.accountId,
                occurredAt: tx.occurredAt,
                amountMinor: tx.amountMinor,
                direction: tx.direction,
                kind: Value(tx.kind),
                feeMinor: Value(tx.feeMinor),
                currency: Value(tx.currency),
                receiptNo: Value(tx.receiptNo),
                dedupeKey: Value(tx.dedupeKey),
                messageHash: Value(tx.messageHash),
                twinMessageHash: Value(tx.twinMessageHash),
                balanceAfterMinor: Value(tx.balanceAfterMinor),
                claimedBalanceMinor: Value(tx.claimedBalanceMinor),
                availableBalanceMinor: Value(tx.availableBalanceMinor),
                owedAfterMinor: Value(tx.owedAfterMinor),
                owedDueAt: Value(tx.owedDueAt),
                transactionId: Value(tx.id),
                linkId: link,
                spaceId: spaceId,
              ),
            );
      }
      await _remove(tx);
    });
  }

  /// What this space sent to Firefly III for [transactionId], if anything.
  Future<FireflySentRow?> _sentToFirefly(int transactionId) => (_source.select(
    _source.fireflySent,
  )..where((s) => s.transactionId.equals(transactionId))).getSingleOrNull();

  /// Carries [sent] over to [movedId] in [target], to be retagged in
  /// Firefly III, when [target]'s space is sent too (decision 0029), and
  /// says whether it did; otherwise it is deleted there from the space it
  /// leaves. Only a transaction that moves whole keeps its record: one
  /// switched onto the owner's account, or back, is on another account
  /// there, so it is deleted from the one space and sent from the other.
  static Future<bool> _keepInFirefly(
    AppDatabase target,
    FireflySentRow? sent,
    int movedId,
  ) async {
    if (sent == null || !await _sendsToFirefly(target)) return false;
    await target
        .into(target.fireflySent)
        .insertOnConflictUpdate(
          sent.copyWith(transactionId: movedId).toCompanion(true),
        );
    return true;
  }

  /// Whether [db]'s space is being sent to Firefly III.
  static Future<bool> _sendsToFirefly(AppDatabase db) async =>
      (await (db.select(
            db.appSettings,
          )..where((s) => s.key.equals(fireflySendingKey))).getSingleOrNull())
          ?.value ==
      'true';

  /// Removes [tx] from the open space, its messages set aside so reading
  /// them again does not bring it back. When [keptInFirefly], what was sent
  /// for it went with it, so its going leaves no delete for Firefly III.
  Future<void> _remove(
    TransactionRecord tx, {
    bool keptInFirefly = false,
  }) async {
    await setAsideMessagesOf(_source, [tx.id]);
    await unlinkLoanRepayment(_source, tx);
    // A balance the person typed on it goes with its row (the trigger
    // `balance_observations_transaction_gone`): an open item that ends at
    // it keeps the figure as what they said (HX-8). What its message
    // printed stays on the balance record left here.
    await _source.customUpdate(
      'UPDATE reconciliation_items SET stated_minor = (SELECT o.balance_minor '
      'FROM balance_observations o WHERE o.id = to_observation_id) WHERE '
      'stated_minor IS NULL AND subject_kind = ? AND to_observation_id IN '
      '(SELECT id FROM balance_observations WHERE transaction_id = ? AND '
      "kind = 'typed' AND account_id IS NOT NULL)",
      variables: [const Variable(accountSubject), Variable(tx.id)],
      updates: {_source.reconciliationItems},
    );
    // An own transfer's other half stays here, now on its own.
    await (_source.update(_source.transactions)
          ..where((t) => t.transferPairId.equals(tx.id)))
        .write(const TransactionsCompanion(transferPairId: Value(null)));
    if (keptInFirefly) {
      await (_source.delete(
        _source.fireflySent,
      )..where((s) => s.transactionId.equals(tx.id))).go();
    }
    await (_source.delete(
      _source.transactions,
    )..where((t) => t.id.equals(tx.id))).go();
  }

  /// [tx], on the owner's account [account], back to the space its account
  /// lives in: the balance record there turns back into the transaction.
  /// Returns its id there, or null when there was nowhere to put it back,
  /// when [tx] stays where it is (never deleted with no copy).
  Future<({int? backId, MoveOutcome outcome})> _switchBack(
    TransactionRecord tx,
    Account account, {
    int? toCategoryId,
    required String? routeSource,
  }) async {
    final home = account.linkedSpaceId!;
    final link = tx.linkId;
    final moved = await _with(home, (db) async {
      return db.transaction<(int, String)?>(() async {
        final record = link == null
            ? null
            : await (db.select(
                db.balanceRecords,
              )..where((r) => r.linkId.equals(link))).getSingleOrNull();
        final accountId = record?.accountId ?? account.linkedAccountId;
        if (accountId == null ||
            await (db.select(
                  db.accounts,
                )..where((a) => a.id.equals(accountId))).getSingleOrNull() ==
                null) {
          return null;
        }
        final category = toCategoryId ?? await _sameCategory(db, tx);
        final key = record?.dedupeKey ?? tx.dedupeKey;
        final already = key == null
            ? null
            : await (db.select(db.transactions)..where(
                    (t) =>
                        t.accountId.equals(accountId) & t.dedupeKey.equals(key),
                  ))
                  .getSingleOrNull();
        // A copy put back before, by its move record, when it has no key.
        final putBack = already == null ? await _recordedCopy(db, tx.id) : null;
        var backId = already?.id ?? putBack;
        if (backId == null) {
          backId = await db
              .into(db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  accountId: accountId,
                  occurredAt: record?.occurredAt ?? tx.occurredAt,
                  amountMinor: record?.amountMinor ?? tx.amountMinor,
                  direction: record?.direction ?? tx.direction,
                  kind: Value(record?.kind ?? tx.kind),
                  feeMinor: Value(record?.feeMinor ?? tx.feeMinor),
                  currency: Value(record?.currency ?? tx.currency),
                  categoryOverrideId: Value(category),
                  receiptNo: Value(record?.receiptNo ?? tx.receiptNo),
                  source: tx.source,
                  messageHash: Value(record?.messageHash),
                  twinMessageHash: Value(record?.twinMessageHash),
                  dedupeKey: Value(key),
                  balanceAfterMinor: Value(record?.balanceAfterMinor),
                  claimedBalanceMinor: Value(record?.claimedBalanceMinor),
                  availableBalanceMinor: Value(record?.availableBalanceMinor),
                  owedAfterMinor: Value(record?.owedAfterMinor),
                  owedDueAt: Value(record?.owedDueAt),
                  routeSource: Value(routeSource),
                ).carriedFrom(tx),
              );
          await _carryAlong(db, tx.id, backId);
        }
        final hashes = [?record?.messageHash, ?record?.twinMessageHash];
        if (hashes.isNotEmpty) {
          await (db.delete(
            db.setAsideMessages,
          )..where((m) => m.messageHash.isIn(hashes))).go();
        }
        if (key != null) {
          await (db.delete(db.movedTransactions)..where(
                (m) => m.accountId.equals(accountId) & m.dedupeKey.equals(key),
              ))
              .go();
        }
        if (record != null) {
          await (db.delete(
            db.balanceRecords,
          )..where((r) => r.id.equals(record.id))).go();
        }
        final operation =
            await _recordedId(db, tx.id) ??
            await recordMove(
              db,
              source: _source,
              kind: MoveKind.switchBack,
              sourceSpaceId: sourceSpaceId,
              original: tx,
              targetTransactionId: backId,
              linkId: link,
            );
        return (backId, operation);
      });
    });
    if (moved == null) return (backId: null, outcome: MoveOutcome.unchanged);
    final outcome = await _finish(home, moved.$2, () => _finishBack(tx));
    return (backId: moved.$1, outcome: outcome);
  }

  /// The source side of [_switchBack]: [tx] gone from here. Safe to run
  /// again.
  Future<void> _finishBack(TransactionRecord tx) =>
      _source.transaction(() async {
        // An own transfer's other half stays here, now on its own.
        await (_source.update(_source.transactions)
              ..where((t) => t.transferPairId.equals(tx.id)))
            .write(const TransactionsCompanion(transferPairId: Value(null)));
        await (_source.delete(
          _source.transactions,
        )..where((t) => t.id.equals(tx.id))).go();
      });

  /// Whether [db]'s space reads [account]: has its institution switched on
  /// (each account is read in one space only), or, for an M-Pesa line's
  /// account, that line.
  static Future<bool> _reads(AppDatabase db, Account account) async {
    final line = lineOfReference(account.reference);
    final institution = line == null
        ? account.institutionId
        : lineSelectionId(line);
    if (institution == null) return false;
    return await (db.select(db.selectedInstitutions)
              ..where((s) => s.institutionId.equals(institution)))
            .getSingleOrNull() !=
        null;
  }

  /// A copy moved into this space before money between spaces (decision
  /// 0027), back to the space that reads its account, onto that account,
  /// with the balance its message printed.
  Future<MoveOutcome> _moveHome(
    TransactionRecord tx,
    Account account,
    String spaceId, {
    int? toCategoryId,
    required String? routeSource,
  }) async {
    final sent = await _sentToFirefly(tx.id);
    var keptInFirefly = false;
    final operation = await _with(spaceId, (target) async {
      return target.transaction(() async {
        final match =
            await (target.select(target.accounts)
                  ..where(
                    (a) =>
                        a.institutionId.equals(account.institutionId!) &
                        a.currency.equals(account.currency) &
                        (account.reference == null
                            ? a.reference.isNull()
                            : a.reference.equals(account.reference!)),
                  )
                  ..limit(1))
                .getSingleOrNull();
        final accountId =
            match?.id ??
            await target
                .into(target.accounts)
                .insert(
                  AccountsCompanion.insert(
                    name: account.name,
                    type: account.type,
                    currency: Value(account.currency),
                    openingDate: tx.occurredAt,
                    institutionId: Value(account.institutionId),
                    reference: Value(account.reference),
                  ),
                );
        final key = tx.dedupeKey;
        final there = key == null
            ? null
            : await (target.select(target.transactions)..where(
                    (t) =>
                        t.accountId.equals(accountId) & t.dedupeKey.equals(key),
                  ))
                  .getSingleOrNull();
        final earlier = await _recordedId(target, tx.id);
        if (there != null || earlier != null) {
          return earlier ??
              await recordMove(
                target,
                source: _source,
                kind: MoveKind.moveHome,
                sourceSpaceId: sourceSpaceId,
                original: tx,
                targetTransactionId: there!.id,
              );
        }
        final movedId = await target
            .into(target.transactions)
            .insert(
              tx
                  .toCompanion(false)
                  .copyWith(
                    id: const Value.absent(),
                    accountId: Value(accountId),
                    payeeId: const Value(null),
                    goalId: const Value(null),
                    debtId: const Value(null),
                    lentLoanId: const Value(null),
                    transferPairId: const Value(null),
                    transferAccountId: const Value(null),
                    categoryOverrideId: Value(
                      toCategoryId ?? await _sameCategory(target, tx),
                    ),
                    autoCategoryId: const Value(null),
                    autoCategorySource: const Value(null),
                    autoCategoryConfidence: const Value(null),
                    routeSource: Value(routeSource),
                  ),
            );
        keptInFirefly = await _keepInFirefly(target, sent, movedId);
        final hashes = [?tx.messageHash, ?tx.twinMessageHash];
        if (hashes.isNotEmpty) {
          await (target.delete(
            target.setAsideMessages,
          )..where((m) => m.messageHash.isIn(hashes))).go();
        }
        if (key != null) {
          await (target.delete(target.movedTransactions)..where(
                (m) => m.accountId.equals(accountId) & m.dedupeKey.equals(key),
              ))
              .go();
        }
        await _carryAlong(target, tx.id, movedId);
        return recordMove(
          target,
          source: _source,
          kind: MoveKind.moveHome,
          sourceSpaceId: sourceSpaceId,
          original: tx,
          targetTransactionId: movedId,
          keptInFirefly: keptInFirefly,
        );
      });
    });
    return _finish(
      spaceId,
      operation,
      () =>
          _source.transaction(() => _remove(tx, keptInFirefly: keptInFirefly)),
    );
  }

  /// One typed by hand on an account no messages are read into: it moves
  /// outright, onto the account of the same name and type there, and
  /// leaves nothing behind.
  Future<MoveOutcome> _moveOutright(
    TransactionRecord tx,
    Account account,
    String spaceId, {
    int? toCategoryId,
  }) async {
    final sent = await _sentToFirefly(tx.id);
    var keptInFirefly = false;
    final operation = await _with(spaceId, (target) async {
      return target.transaction(() async {
        // Copied before, and the app stopped before it left here (HX-2).
        if (await _recordedId(target, tx.id) case final earlier?) {
          return earlier;
        }
        final existing =
            await (target.select(target.accounts)..where(
                  (a) =>
                      a.name.equals(account.name) &
                      a.type.equalsValue(account.type),
                ))
                .get();
        final accountId = existing.isNotEmpty
            ? existing.first.id
            : await target
                  .into(target.accounts)
                  .insert(
                    AccountsCompanion.insert(
                      name: account.name,
                      type: account.type,
                      currency: Value(account.currency),
                      openingDate: tx.occurredAt,
                    ),
                  );
        final movedId = await target
            .into(target.transactions)
            .insert(
              tx
                  .toCompanion(false)
                  .copyWith(
                    id: const Value.absent(),
                    accountId: Value(accountId),
                    payeeId: const Value(null),
                    // Its goal and debt stay in the space it leaves.
                    goalId: const Value(null),
                    debtId: const Value(null),
                    lentLoanId: const Value(null),
                    transferPairId: const Value(null),
                    transferAccountId: const Value(null),
                    categoryOverrideId: Value(
                      toCategoryId ?? await _sameCategory(target, tx),
                    ),
                    autoCategoryId: const Value(null),
                    autoCategorySource: const Value(null),
                    autoCategoryConfidence: const Value(null),
                    linkId: const Value(null),
                    linkedSpaceId: const Value(null),
                  ),
            );
        keptInFirefly = await _keepInFirefly(target, sent, movedId);
        await _carryAlong(target, tx.id, movedId);
        return recordMove(
          target,
          source: _source,
          kind: MoveKind.moveOutright,
          sourceSpaceId: sourceSpaceId,
          original: tx,
          targetTransactionId: movedId,
          keptInFirefly: keptInFirefly,
        );
      });
    });
    return _finish(
      spaceId,
      operation,
      () =>
          _source.transaction(() => _remove(tx, keptInFirefly: keptInFirefly)),
    );
  }

  @override
  Future<MoveOutcome> forMe(int transactionId, {int? personalCategoryId}) =>
      MoveLock.run(
        sourceSpaceId,
        () => _forMe(transactionId, personalCategoryId: personalCategoryId),
      );

  Future<MoveOutcome> _forMe(
    int transactionId, {
    int? personalCategoryId,
  }) async {
    final tx = await (_source.select(
      _source.transactions,
    )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    if (tx == null || tx.direction != TransactionDirection.outflow) {
      return MoveOutcome.unchanged;
    }
    if (sourceSpaceId == personalSpaceId) return MoveOutcome.unchanged;
    final link = 'forMe:$sourceSpaceId:${tx.id}';
    final operation = await _with(personalSpaceId, (personal) async {
      return personal.transaction(() async {
        final paidBy = await ensurePaidByAccount(
          personal,
          spaceId: sourceSpaceId,
          spaceName: await _nameOf(sourceSpaceId),
        );
        final done = await (personal.select(
          personal.transactions,
        )..where((t) => t.linkId.equals(link))).getSingleOrNull();
        if (done != null) {
          return await _recordedId(personal, tx.id) ??
              await recordMove(
                personal,
                source: _source,
                kind: MoveKind.forMe,
                sourceSpaceId: sourceSpaceId,
                original: tx,
                targetTransactionId: done.id,
                linkId: link,
              );
        }
        final purchaseId = await personal
            .into(personal.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: paidBy,
                occurredAt: tx.occurredAt,
                // What was bought; the fee stays the business's.
                amountMinor: tx.amountMinor,
                direction: TransactionDirection.outflow,
                kind: Value(tx.kind),
                currency: Value(tx.currency),
                fxRateMicros: Value(tx.fxRateMicros),
                fxRateNum: Value(tx.fxRateNum),
                fxRateDen: Value(tx.fxRateDen),
                fxRateCurrency: Value(tx.fxRateCurrency),
                counterpartyKind: Value(tx.counterpartyKind),
                counterpartyValue: Value(tx.counterpartyValue),
                counterpartyName: Value(tx.counterpartyName),
                item: Value(tx.item),
                categoryOverrideId: Value(personalCategoryId),
                receiptNo: Value(tx.receiptNo),
                source: TransactionSource.manual,
                linkId: Value(link),
                linkedSpaceId: Value(sourceSpaceId),
              ),
            );
        return recordMove(
          personal,
          source: _source,
          kind: MoveKind.forMe,
          sourceSpaceId: sourceSpaceId,
          original: tx,
          targetTransactionId: purchaseId,
          linkId: link,
        );
      });
    });
    return _finish(personalSpaceId, operation, () => _finishForMe(tx, link));
  }

  /// The business side of [forMe]: Paid yourself, linked to Personal's
  /// purchase. Safe to run again.
  Future<void> _finishForMe(TransactionRecord tx, String link) async {
    await (_source.update(
      _source.transactions,
    )..where((t) => t.id.equals(tx.id))).write(
      TransactionsCompanion(
        categoryOverrideId: Value(await ensureCategory(_source, ownerPaySeed)),
        linkId: Value(link),
        linkedSpaceId: const Value(personalSpaceId),
      ),
    );
  }

  @override
  Future<MoveOutcome> forTheBusiness(
    int transactionId, {
    int? costCategoryId,
  }) => MoveLock.run(sourceSpaceId, () async {
    final tx = await (_source.select(
      _source.transactions,
    )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    final link = tx?.linkId;
    final other = tx?.linkedSpaceId;
    if (tx == null || link == null || other == null) {
      return MoveOutcome.unchanged;
    }
    final account = await _accountOf(_source, tx.accountId);
    {
      final operation = await _with(other, (db) async {
        return db.transaction(() async {
          if (account.type == AccountType.paidBySpace) {
            // From Personal: the business's Paid yourself becomes a cost.
            await (db.update(
              db.transactions,
            )..where((t) => t.linkId.equals(link))).write(
              TransactionsCompanion(
                categoryOverrideId: Value(costCategoryId),
                linkId: const Value(null),
                linkedSpaceId: const Value(null),
              ),
            );
          } else {
            // From the business: Personal's purchase goes.
            await (db.delete(
              db.transactions,
            )..where((t) => t.linkId.equals(link))).go();
          }
          return await _recordedId(db, tx.id) ??
              await recordMove(
                db,
                source: _source,
                kind: MoveKind.forBusiness,
                sourceSpaceId: sourceSpaceId,
                original: tx,
                linkId: link,
              );
        });
      });
      return _finish(
        other,
        operation,
        () => _finishForBusiness(tx, link, costCategoryId: costCategoryId),
      );
    }
  });

  /// This space's side of [forTheBusiness]: Personal's purchase gone, or
  /// the business's payment a cost under [costCategoryId] (not yet sorted
  /// when finished after a restart). Safe to run again.
  Future<void> _finishForBusiness(
    TransactionRecord tx,
    String link, {
    int? costCategoryId,
  }) async {
    final account = await _accountOf(_source, tx.accountId);
    if (account.type == AccountType.paidBySpace) {
      await (_source.delete(
        _source.transactions,
      )..where((t) => t.id.equals(tx.id))).go();
      return;
    }
    await (_source.update(
      _source.transactions,
    )..where((t) => t.id.equals(tx.id) & t.linkId.equals(link))).write(
      TransactionsCompanion(
        categoryOverrideId: Value(costCategoryId),
        linkId: const Value(null),
        linkedSpaceId: const Value(null),
      ),
    );
  }

  /// The unfinished move record in [db] for this space's original
  /// [sourceTransactionId], if any.
  Future<String?> _recordedId(AppDatabase db, int sourceTransactionId) async =>
      (await _unfinishedRecord(db, sourceTransactionId))?.operationId;

  Future<SpaceMoveRow?> _unfinishedRecord(
    AppDatabase db,
    int sourceTransactionId,
  ) =>
      (db.select(db.spaceMoves)
            ..where(
              (m) =>
                  m.sourceSpaceId.equals(sourceSpaceId) &
                  m.sourceTransactionId.equals(sourceTransactionId) &
                  m.state.isNotValue('verified') &
                  m.resolution.isNull(),
            )
            ..limit(1))
          .getSingleOrNull();

  /// The copy in [db] that an unfinished move of [sourceTransactionId]
  /// made, if it is still there.
  Future<int?> _recordedCopy(AppDatabase db, int sourceTransactionId) async {
    final id = (await _unfinishedRecord(
      db,
      sourceTransactionId,
    ))?.targetTransactionId;
    if (id == null) return null;
    return (await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull())?.id;
  }

  /// Carries [fromId]'s tags (by name) and edit history over to [toId] in
  /// [target] (HX-7, HX-8): what the person added or changed moves with it.
  Future<void> _carryAlong(AppDatabase target, int fromId, int toId) async {
    final tags = await _source
        .customSelect(
          'SELECT t.name FROM transaction_tags x JOIN tags t ON t.id = '
          'x.tag_id WHERE x.transaction_id = ?1',
          variables: [Variable.withInt(fromId)],
        )
        .map((r) => r.read<String>('name'))
        .get();
    for (final name in tags) {
      await target.customStatement(
        'INSERT OR IGNORE INTO tags (name) VALUES (?1)',
        [name],
      );
      await target.customStatement(
        'INSERT OR IGNORE INTO transaction_tags (transaction_id, tag_id) '
        'SELECT ?1, id FROM tags WHERE name = ?2',
        [toId, name],
      );
    }
    final versions = await (_source.select(
      _source.transactionVersions,
    )..where((v) => v.transactionId.equals(fromId))).get();
    for (final v in versions) {
      await target
          .into(target.transactionVersions)
          .insert(
            v
                .toCompanion(false)
                .copyWith(id: const Value.absent(), transactionId: Value(toId)),
          );
    }
  }

  /// Finishes this space's side of move [operation] into [spaceId] with
  /// [finish], as [_complete] does.
  Future<MoveOutcome> _finish(
    String spaceId,
    String operation,
    Future<void> Function() finish,
  ) => _with(spaceId, (db) async {
    final row = await (db.select(
      db.spaceMoves,
    )..where((m) => m.operationId.equals(operation))).getSingleOrNull();
    if (row == null) return MoveOutcome.unchanged;
    return _complete(row, db, finish);
  });

  /// Finishes move [row] into [target] (D-29, D-41): checks, BEFORE this
  /// space's side runs ([finish], which removes or relinks the original),
  /// that the original is still what was copied and that the copy is there
  /// and whole; then runs [finish], checks both sides again and marks the
  /// record.
  ///
  /// Nothing is removed on a doubt. An original that changed after it was
  /// copied, or a copy that is missing or holds other money, stops the move
  /// at once as `failed`, for the person to settle ([settleMove]): the
  /// original stays and counts; a copy still there stays too, left out of
  /// totals, so the money is never counted twice. A failure while [finish]
  /// runs is counted on the record, tried again on the next start, and
  /// rethrown.
  Future<MoveOutcome> _complete(
    SpaceMoveRow row,
    AppDatabase target,
    Future<void> Function() finish,
  ) async {
    final tx = await (_source.select(
      _source.transactions,
    )..where((t) => t.id.equals(row.sourceTransactionId))).getSingleOrNull();
    if (tx != null && !await isOriginalOf(row, tx, _source)) {
      await _holdBack(row, target, 'the original changed after it was copied');
      return MoveOutcome.stopped;
    }
    final copyWrong = await copyProblem(row, target);
    if (copyWrong != null && tx != null) {
      await _holdBack(row, target, copyWrong);
      return MoveOutcome.stopped;
    }
    if (copyWrong == 'the copy is missing') {
      // Neither side holds it any more: nothing to remove, nothing to hide.
      await markMoveConflict(
        target,
        row.operationId,
        'the copy is missing and the original is gone',
      );
      return MoveOutcome.stopped;
    }
    // Else the original is gone and the copy was changed after: the move
    // was finished, and what the person changed there is theirs.
    if (tx != null) {
      try {
        await finish();
      } on Object catch (e) {
        // Counted on the record, finished on the next start, and rethrown
        // so the caller stops: what it would do next may need this done.
        await markMoveAttemptFailed(target, row.operationId, e);
        rethrow;
      }
    }
    final problem = await _problemWith(row, target);
    if (problem == null) {
      await markMoveVerified(target, row.operationId);
      return MoveOutcome.moved;
    }
    await markMoveAttemptFailed(target, row.operationId, problem);
    return _stateOf(target, row.operationId);
  }

  /// Stops move [row] as `failed` with [why], keeping both sides: the
  /// original counts here, and the copy, when it is there with the original
  /// still here, is left out of totals in [target] (D-41).
  Future<void> _holdBack(SpaceMoveRow row, AppDatabase target, String why) =>
      target.transaction(() async {
        if (row.targetTransactionId case final copy?) {
          await (target.update(
            target.transactions,
          )..where((t) => t.id.equals(copy))).write(
            const TransactionsCompanion(hiddenFromTotals: Value(true)),
          );
        }
        await markMoveConflict(target, row.operationId, why);
      });

  static Future<MoveOutcome> _stateOf(AppDatabase db, String operation) async {
    final row = await (db.select(
      db.spaceMoves,
    )..where((m) => m.operationId.equals(operation))).getSingleOrNull();
    return switch (row?.state) {
      'verified' => MoveOutcome.moved,
      'failed' => MoveOutcome.stopped,
      null => MoveOutcome.unchanged,
      _ => MoveOutcome.waiting,
    };
  }

  /// What is wrong with move [row] into [target] once its source side ran,
  /// or null when both sides are as they should be.
  Future<String?> _problemWith(SpaceMoveRow row, AppDatabase target) async {
    final original = await (_source.select(
      _source.transactions,
    )..where((t) => t.id.equals(row.sourceTransactionId))).getSingleOrNull();
    if (row.targetTransactionId case final copy?) {
      final there = await (target.select(
        target.transactions,
      )..where((t) => t.id.equals(copy))).getSingleOrNull();
      if (there == null) return 'the copy is missing';
    }
    switch (row.kind) {
      case MoveKind.forMe:
        if (original == null) return 'the original is missing';
        return original.linkId == row.linkId ? null : 'not linked yet';
      case MoveKind.forBusiness:
        if (original == null) return null;
        return original.linkId == null ? null : 'still linked';
      default:
        return original == null ? null : 'the original is still here';
    }
  }

  /// This space's side of move [row], by its kind.
  Future<void> _finishStep(
    SpaceMoveRow row,
    TransactionRecord tx,
    String targetSpaceId,
  ) async {
    switch (row.kind) {
      case MoveKind.switchAway:
        await _finishAway(
          tx,
          await _accountOf(_source, tx.accountId),
          targetSpaceId,
          row.linkId!,
        );
      case MoveKind.switchBack:
        await _finishBack(tx);
      case MoveKind.moveHome || MoveKind.moveOutright:
        await _source.transaction(
          () => _remove(tx, keptInFirefly: row.keptInFirefly),
        );
      case MoveKind.forMe:
        await _finishForMe(tx, row.linkId!);
      case MoveKind.forBusiness:
        await _finishForBusiness(tx, row.linkId!);
    }
  }

  /// Finishes move [row] into [target], the space [targetSpaceId], from
  /// this space's side after the app stopped part way (D-29), as
  /// [_complete] does. Nothing is copied again: the copy is already there.
  /// A failure is counted on the record, not thrown: the next start tries
  /// again.
  Future<MoveOutcome> finishRecorded(
    SpaceMoveRow row,
    AppDatabase target,
    String targetSpaceId,
  ) async {
    try {
      return await _complete(row, target, () async {
        final tx = await (_source.select(
          _source.transactions,
        )..where((t) => t.id.equals(row.sourceTransactionId))).getSingle();
        await _finishStep(row, tx, targetSpaceId);
      });
    } on Object {
      return _stateOf(target, row.operationId);
    }
  }

  /// Settles move [row] into [target], the space [targetSpaceId], which
  /// stopped as `failed` (D-41), the way the person chose:
  ///
  /// * [MoveSettlement.keepHere]: the original stays and counts here, as
  ///   the person placed it (never moved again by a rule or its owner); the
  ///   copy, if there, stays left out of totals in [target] (the person
  ///   can delete it there). Nothing is removed. Moved there again later,
  ///   that copy is used and counts again ([recordMove]).
  /// * [MoveSettlement.useCopy]: the copy counts in [target] and the
  ///   original is removed here, even if it changed after it was copied.
  ///   Refused (false) when the copy is missing.
  /// * [MoveSettlement.tryAgain]: checked and finished again from the
  ///   start, as if new; it stops again if the doubt is still there.
  ///
  /// Returns whether it was settled (for [MoveSettlement.tryAgain]: whether
  /// the move finished).
  Future<bool> settleMove(
    SpaceMoveRow row,
    AppDatabase target,
    String targetSpaceId,
    MoveSettlement settlement,
  ) => MoveLock.run(sourceSpaceId, () async {
    final now = await (target.select(
      target.spaceMoves,
    )..where((m) => m.id.equals(row.id))).getSingle();
    if (now.state != 'failed' || now.resolution != null) return false;
    switch (settlement) {
      case MoveSettlement.keepHere:
        // The person placed it here: an owner's rule or the router never
        // moves it again by itself.
        await (_source.update(
          _source.transactions,
        )..where((t) => t.id.equals(now.sourceTransactionId))).write(
          const TransactionsCompanion(routeSource: Value(routeByUser)),
        );
        await _settled(target, now, 'kept_here');
        return true;
      case MoveSettlement.useCopy:
        final copyId = now.targetTransactionId;
        final copy = copyId == null
            ? null
            : await (target.select(
                target.transactions,
              )..where((t) => t.id.equals(copyId))).getSingleOrNull();
        if (copyId != null && copy == null) return false;
        final tx =
            await (_source.select(_source.transactions)
                  ..where((t) => t.id.equals(now.sourceTransactionId)))
                .getSingleOrNull();
        if (copy != null) {
          await (target.update(
            target.transactions,
          )..where((t) => t.id.equals(copy.id))).write(
            const TransactionsCompanion(hiddenFromTotals: Value(false)),
          );
        }
        if (tx != null) await _finishStep(now, tx, targetSpaceId);
        await _settled(target, now, 'used_copy');
        return true;
      case MoveSettlement.tryAgain:
        if (now.targetTransactionId case final copy?) {
          await (target.update(
            target.transactions,
          )..where((t) => t.id.equals(copy))).write(
            const TransactionsCompanion(hiddenFromTotals: Value(false)),
          );
        }
        await (target.update(
          target.spaceMoves,
        )..where((m) => m.id.equals(now.id))).write(
          SpaceMovesCompanion(
            state: const Value('copied'),
            attempts: const Value(0),
            updatedAt: Value(DateTime.now()),
          ),
        );
        final again = await (target.select(
          target.spaceMoves,
        )..where((m) => m.id.equals(now.id))).getSingle();
        return await finishRecorded(again, target, targetSpaceId) ==
            MoveOutcome.moved;
    }
  });

  static Future<void> _settled(
    AppDatabase target,
    SpaceMoveRow row,
    String resolution,
  ) => (target.update(target.spaceMoves)..where((m) => m.id.equals(row.id)))
      .write(
        SpaceMovesCompanion(
          resolution: Value(resolution),
          updatedAt: Value(DateTime.now()),
        ),
      );
}

/// What holds [transactionId] in [db] where it is (as the delete hold,
/// D-13): a live payment on an invoice, a client's receipt or credit, a
/// reimbursable expense, or its split parts. Such a payment never moves
/// (HX-7, D-41): its record would point at nothing, or its split would be
/// lost. Null when nothing holds it.
Future<String?> heldFromMove(AppDatabase db, int transactionId) async {
  const checks = [
    (
      'an invoice payment',
      'SELECT 1 FROM invoice_payments p WHERE p.transaction_id = ?1 AND '
          'p.reverses_id IS NULL AND NOT EXISTS (SELECT 1 FROM '
          'invoice_payments r WHERE r.reverses_id = p.id) LIMIT 1',
    ),
    (
      "a client's receipt",
      'SELECT 1 FROM client_receipts WHERE transaction_id = ?1 LIMIT 1',
    ),
    (
      "a client's credit",
      'SELECT 1 FROM client_credits k WHERE k.transaction_id = ?1 AND '
          'k.reverses_id IS NULL AND NOT EXISTS (SELECT 1 FROM client_credits '
          'r WHERE r.reverses_id = k.id) LIMIT 1',
    ),
    (
      'a reimbursable expense',
      'SELECT 1 FROM reimbursable_expenses WHERE transaction_id = ?1 LIMIT 1',
    ),
    // Its parts name this space's categories and the spaces each part
    // counts in; a copy could not carry them, so the split would be lost
    // (D-41). Undo the split to move it.
    (
      'a split',
      'SELECT 1 FROM transaction_parts WHERE transaction_id = ?1 LIMIT 1',
    ),
  ];
  for (final (what, sql) in checks) {
    final hit = await db
        .customSelect(sql, variables: [Variable.withInt(transactionId)])
        .getSingleOrNull();
    if (hit != null) return what;
  }
  return null;
}

/// Finishes every move between spaces that the app stopped part way
/// through (D-29), on start: each space's unfinished records, from the
/// space each move came from. A space that will not open is tried again
/// next time; after [moveAttemptLimit] tries the move shows as failed.
class SpaceMoveRecovery {
  SpaceMoveRecovery(this._open, {this.nameOf});

  final Future<(AppDatabase, bool)> Function(String spaceId) _open;

  /// A space's name, for the owner's account a move makes there.
  final Future<String> Function(String)? nameOf;

  /// The moves into [spaceIds] that stopped and wait for the person
  /// (D-41), oldest first.
  Future<List<StoppedMove>> stopped(Iterable<String> spaceIds) async {
    final found = <StoppedMove>[];
    for (final spaceId in spaceIds) {
      final (target, closeTarget) = await _open(spaceId);
      try {
        for (final row in await movesToSettle(target)) {
          final copyId = row.targetTransactionId;
          final copy = copyId == null
              ? null
              : await (target.select(
                  target.transactions,
                )..where((t) => t.id.equals(copyId))).getSingleOrNull();
          TransactionRecord? original;
          try {
            final (source, closeSource) = await _open(row.sourceSpaceId);
            try {
              original =
                  await (source.select(source.transactions)
                        ..where((t) => t.id.equals(row.sourceTransactionId)))
                      .getSingleOrNull();
            } finally {
              if (closeSource) await source.close();
            }
          } on Object {
            original = null;
          }
          final shown = original ?? copy;
          found.add(
            StoppedMove(
              operationId: row.operationId,
              fromSpaceId: row.sourceSpaceId,
              toSpaceId: spaceId,
              amountMinor: shown?.amountMinor ?? row.amountMinor,
              currency: shown?.currency ?? 'KES',
              occurredAt: shown?.occurredAt ?? row.occurredAt,
              name: shown?.counterpartyName,
              reason: row.error ?? 'it could not finish',
              originalThere: original != null,
              copyThere: copy != null,
            ),
          );
        }
      } finally {
        if (closeTarget) await target.close();
      }
    }
    return found;
  }

  /// Settles [move] the way the person chose ([settleMove]). Returns
  /// whether it was settled, or for "Try again" whether it finished.
  Future<bool> settle(StoppedMove move, MoveSettlement settlement) async {
    final (target, closeTarget) = await _open(move.toSpaceId);
    try {
      final row = await (target.select(
        target.spaceMoves,
      )..where((m) => m.operationId.equals(move.operationId))).getSingle();
      final (source, closeSource) = await _open(move.fromSpaceId);
      try {
        return await DriftSpaceMoveRepository(
          source,
          _open,
          sourceSpaceId: move.fromSpaceId,
          nameOf: nameOf,
        ).settleMove(row, target, move.toSpaceId, settlement);
      } finally {
        if (closeSource) await source.close();
      }
    } finally {
      if (closeTarget) await target.close();
    }
  }

  /// Finishes what it can in [spaceIds]; returns how many moves it
  /// finished and checked.
  Future<int> run(Iterable<String> spaceIds) async {
    var finished = 0;
    for (final spaceId in spaceIds) {
      final (target, closeTarget) = await _open(spaceId);
      try {
        for (final row in await unfinishedMoves(target)) {
          try {
            await MoveLock.run(row.sourceSpaceId, () async {
              // Read again in the space's turn: a move that held it may
              // have finished this one meanwhile.
              final now = await (target.select(
                target.spaceMoves,
              )..where((m) => m.id.equals(row.id))).getSingle();
              if (now.state != 'copied') return;
              final (source, closeSource) = await _open(row.sourceSpaceId);
              try {
                await DriftSpaceMoveRepository(
                  source,
                  _open,
                  sourceSpaceId: row.sourceSpaceId,
                  nameOf: nameOf,
                ).finishRecorded(now, target, spaceId);
              } finally {
                if (closeSource) await source.close();
              }
            });
          } on Object catch (e) {
            await markMoveAttemptFailed(target, row.operationId, e);
          }
          final after = await (target.select(
            target.spaceMoves,
          )..where((m) => m.id.equals(row.id))).getSingle();
          if (after.state == 'verified') finished++;
        }
      } finally {
        if (closeTarget) await target.close();
      }
    }
    return finished;
  }
}

/// The owner's account in [db] for [spaceId]'s [account] (decision 0027):
/// where [db]'s money on that account is kept, "Your M-Pesa". Made when
/// first needed.
Future<int> ensureOwnersAccount(
  AppDatabase db, {
  required String spaceId,
  required Account account,
  required String spaceName,
}) async {
  final existing =
      await (db.select(db.accounts)..where(
            (a) =>
                a.type.equalsValue(AccountType.ownersAccount) &
                a.linkedSpaceId.equals(spaceId) &
                a.linkedAccountId.equals(account.id),
          ))
          .getSingleOrNull();
  if (existing != null) return existing.id;
  final name = spaceId == personalSpaceId
      ? 'Your ${account.name}'
      : "$spaceName's ${account.name}";
  return db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name.length > 80 ? name.substring(0, 80) : name,
          type: AccountType.ownersAccount,
          currency: Value(account.currency),
          openingDate: DateTime.utc(1970),
          linkedSpaceId: Value(spaceId),
          linkedAccountId: Value(account.id),
        ),
      );
}

/// Held for [spaceId] on [account] in [db], where the account lives:
/// "Held for Vegetable stall". Made when first needed.
Future<int> ensureHeldForAccount(
  AppDatabase db, {
  required String spaceId,
  required Account account,
  required String spaceName,
}) async {
  final existing =
      await (db.select(db.accounts)..where(
            (a) =>
                a.type.equalsValue(AccountType.heldForSpace) &
                a.linkedSpaceId.equals(spaceId) &
                a.linkedAccountId.equals(account.id),
          ))
          .getSingleOrNull();
  if (existing != null) return existing.id;
  final name = 'Held for $spaceName';
  return db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name.length > 80 ? name.substring(0, 80) : name,
          type: AccountType.heldForSpace,
          currency: Value(account.currency),
          openingDate: DateTime.utc(1970),
          linkedSpaceId: Value(spaceId),
          linkedAccountId: Value(account.id),
        ),
      );
}

/// Paid by [spaceId] in Personal's [db]: where a purchase with that
/// space's money sits, "Paid from Vegetable stall". Made when first needed.
Future<int> ensurePaidByAccount(
  AppDatabase db, {
  required String spaceId,
  required String spaceName,
}) async {
  final existing =
      await (db.select(db.accounts)..where(
            (a) =>
                a.type.equalsValue(AccountType.paidBySpace) &
                a.linkedSpaceId.equals(spaceId),
          ))
          .getSingleOrNull();
  if (existing != null) return existing.id;
  return db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: spaceName.length > 80 ? spaceName.substring(0, 80) : spaceName,
          type: AccountType.paidBySpace,
          openingDate: DateTime.utc(1970),
          linkedSpaceId: Value(spaceId),
        ),
      );
}

final spaceMoveRepositoryProvider = Provider<SpaceMoveRepository>((ref) {
  final spaces = ref.watch(spaceDatabasesProvider);
  return DriftSpaceMoveRepository(
    ref.watch(appDatabaseProvider),
    // Only a space on the list: see [SpaceDatabases.open].
    spaces.open,
    sourceSpaceId: ref.watch(activeSpaceIdProvider),
    nameOf: spaces.nameOf,
  );
});

extension on TransactionsCompanion {
  /// With what else [tx] holds carried whole (HX-9): its rate, who it was
  /// with, what it was for, the line that read it, hidden from totals, the
  /// interest part, the tax in KES, the linked receipt and who added and
  /// recorded it. Its balances and other account name the source
  /// space's accounts, so they stay behind.
  TransactionsCompanion carriedFrom(TransactionRecord tx) => copyWith(
    fxRateMicros: Value(tx.fxRateMicros),
    fxRateNum: Value(tx.fxRateNum),
    fxRateDen: Value(tx.fxRateDen),
    fxRateCurrency: Value(tx.fxRateCurrency),
    counterpartyKind: Value(tx.counterpartyKind),
    counterpartyValue: Value(tx.counterpartyValue),
    counterpartyName: Value(tx.counterpartyName),
    item: Value(tx.item),
    readBy: Value(tx.readBy),
    hiddenFromTotals: Value(tx.hiddenFromTotals),
    interestPartMinor: Value(tx.interestPartMinor),
    taxKesAmountMinor: Value(tx.taxKesAmountMinor),
    taxKesRateMicros: Value(tx.taxKesRateMicros),
    taxKesRateSource: Value(tx.taxKesRateSource),
    linkedReceiptNo: Value(tx.linkedReceiptNo),
    shareUid: Value(tx.shareUid),
    addedBy: Value(tx.addedBy),
    recordedBy: Value(tx.recordedBy),
  );
}
