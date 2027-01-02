import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/accounts/mpesa_family.dart' show pochiLineOf;
import '../../domain/accounts/mpesa_lines.dart' show lineOfReference;
import '../../domain/categories/default_categories.dart';
import '../../domain/ledger/ledger_entry.dart';
import '../../domain/ledger/own_transfers.dart';
import '../../domain/savings/savings_lines.dart';
import '../../domain/savings/savings_pockets.dart';
import '../../domain/savings/savings_product.dart';
import '../../domain/savings/savings_prompt.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import 'category_seeds.dart';

// Savings accounts the app keeps (an account with a `product`, such as
// Chumz) have no messages of their own. Every payment into one stays on the
// account it was paid from, as its message has it, and gets a mirror entry
// on the savings account, paired with it as an own transfer: money out of
// M-Pesa, money into Chumz, counted once and never as spending. The
// functions here keep the mirrors in step with the payments, and work out
// interest from the balances the person types.

/// What bringing savings accounts in step with the payments did.
class SavingsSync {
  const SavingsSync({
    this.linked = const {},
    this.refreshed = 0,
    this.removed = 0,
    this.skipped = 0,
  });

  /// Payments and money back newly counted as transfers, by transaction id.
  final Set<int> linked;

  /// Mirror entries brought back in line with a payment that changed.
  final int refreshed;

  /// Mirror entries removed: their payment is gone, or no longer the
  /// product's.
  final int removed;

  /// Payments that name the product but were left as they are: in another
  /// currency than the account, or matched by hand to another account.
  final int skipped;

  bool get changed => linked.isNotEmpty || refreshed > 0 || removed > 0;

  SavingsSync operator +(SavingsSync other) => SavingsSync(
    linked: {...linked, ...other.linked},
    refreshed: refreshed + other.refreshed,
    removed: removed + other.removed,
    skipped: skipped + other.skipped,
  );
}

/// A payment that names a savings product, as [findSavingsPayments] reads
/// it.
class SavingsPayment {
  const SavingsPayment(this.record, this.move, {required this.skipped});

  final TransactionRecord record;
  final SavingsMove move;

  /// Whether adding the product would leave it as it is (see
  /// [SavingsSync.skipped]).
  final bool skipped;
}

/// Whether transaction [id] is an entry on a savings account the app keeps,
/// or the payment such an entry mirrors. These are kept in step by the app:
/// they are not unmatched, moved to another account or to another space.
Future<bool> isSavingsLinked(AppDatabase db, int id) async {
  final rows = await db
      .customSelect(
        'SELECT 1 FROM savings_entries e WHERE e.transaction_id = ?1 '
        'OR e.transaction_id = '
        '(SELECT transfer_pair_id FROM transactions WHERE id = ?1) LIMIT 1',
        variables: [Variable.withInt(id)],
        readsFrom: {db.savingsEntries, db.transactions},
      )
      .get();
  return rows.isNotEmpty;
}

/// Whether transaction [id] is itself an entry on a savings account the app
/// keeps.
Future<bool> isSavingsEntry(AppDatabase db, int id) async =>
    await (db.select(
      db.savingsEntries,
    )..where((e) => e.transactionId.equals(id))).getSingleOrNull() !=
    null;

/// Links the new or changed transactions [transactionIds] to the savings
/// accounts the app keeps: a payment to a product's paybill, or money it
/// paid back, gets its mirror entry at once, and so does money the person
/// said moved to or from such an account. A transaction typed on a savings
/// account itself joins its entries.
///
/// Its first query asks whether any account is a savings product, so with
/// none this costs one small query.
Future<SavingsSync> linkSavingsPayments(
  AppDatabase db,
  Iterable<int> transactionIds, {
  List<SavingsProduct> products = savingsProducts,
}) => db.transaction(() async {
  var kept = await _keptAccounts(db, products);
  if (kept.isEmpty) return const SavingsSync();
  final rows = await _rowsById(db, transactionIds);
  final partners = await _rowsById(db, [
    for (final r in rows.values) ?r.transferPairId,
  ]);
  // A move on a line whose account of the product is not made yet (D-31).
  if (await _openLineAccounts(db, rows.values, kept, partners)) {
    kept = await _keptAccounts(db, products);
  }
  var done = const SavingsSync();
  for (final account in kept) {
    final id = account.account.id;
    // On the account, naming it or its product, or matched with an entry
    // on it: a payment that stopped being the account's loses its mirror.
    final mine = [
      for (final r in rows.values)
        if (r.accountId == id ||
            account.concerns(
              r,
              pairedOn: partners[r.transferPairId]?.accountId,
            ) ||
            partners[r.transferPairId]?.accountId == id)
          r,
    ];
    if (mine.isEmpty) continue;
    done += await _sync(db, account, only: mine);
  }
  return done;
});

/// Brings the savings accounts the app keeps (or only [accountId]) in step
/// with the payments, in one database transaction. Safe to run at any time:
/// run again, it changes nothing.
///
/// For each account it finds every payment to its product and all money
/// back from it, makes a pocket for each account code, writes the mirror
/// entries that are missing and brings those of a changed payment back in
/// line, removes mirrors whose payment is gone or is no longer the
/// product's, moves the account's opening date back to its first entry, and
/// works out interest again from the typed balances.
///
/// A payment that pairing had matched with an unrelated transaction is
/// unmatched (and the pair remembered, so pairing does not make it again)
/// and linked; one the person matched by hand or said went to another
/// account, and one in another currency than the account, is left alone and
/// counted as skipped.
///
/// A product kept per M-Pesa line (D-31) gets an account for a line whose
/// moves have none yet, and [accountId] then brings its other lines'
/// accounts in step too: a payment leaves one only for another.
Future<SavingsSync> syncSavingsAccounts(
  AppDatabase db, {
  int? accountId,
  List<SavingsProduct> products = savingsProducts,
}) => db.transaction(() async {
  var kept = await _keptAccounts(db, products);
  String? productOf(int? id) => id == null
      ? null
      : kept.where((k) => k.account.id == id).firstOrNull?.account.product;
  final perLine = <SavingsProduct>{
    for (final k in kept)
      if (keptPerLine(k.product) &&
          (accountId == null || k.account.product == productOf(accountId)))
        k.product!,
  };
  if (perLine.isNotEmpty) {
    final rows = [for (final p in perLine) ...await _named(db, p).get()];
    final partners = await _rowsById(db, [
      for (final r in rows) ?r.transferPairId,
    ]);
    if (await _openLineAccounts(db, rows, kept, partners)) {
      kept = await _keptAccounts(db, products);
    }
  }
  final lineProduct = keptPerLine(savingsProductById(productOf(accountId)))
      ? productOf(accountId)
      : null;
  var done = const SavingsSync();
  for (final account in kept) {
    if (accountId != null &&
        account.account.id != accountId &&
        (lineProduct == null || account.account.product != lineProduct)) {
      continue;
    }
    done += await _sync(db, account);
  }
  return done;
});

/// The payments on the person's accounts that name [product]: what adding
/// it would link, and what it would skip. Oldest first.
Future<List<SavingsPayment>> findSavingsPayments(
  AppDatabase db,
  SavingsProduct product,
) async {
  final kept = {
    for (final a in await (db.select(
      db.accounts,
    )..where((a) => a.product.isNotNull())).get())
      a.id,
  };
  final rows = [
    for (final r in await _named(db, product).get())
      if (!kept.contains(r.accountId)) r,
  ];
  final partners = await _rowsById(db, [
    for (final r in rows) ?r.transferPairId,
  ]);
  return [
    for (final r in rows)
      if (_moveOf(r, product) case final move?)
        SavingsPayment(
          r,
          move,
          skipped:
              r.currency != product.currency ||
              r.transferAccountId != null ||
              (partners[r.transferPairId] != null &&
                  _pairedByHand(r, partners[r.transferPairId]!)),
        ),
  ];
}

/// Removes the typed balances in `[from, to)` after the records of that
/// range were cleared, then brings every savings account back in step: the
/// entries of the range went with its transactions.
Future<void> clearSavingsRange(AppDatabase db, DateTime from, DateTime to) =>
    db.transaction(() async {
      await (db.delete(db.savingsReadings)..where(
            (r) =>
                r.at.isBiggerOrEqualValue(from) & r.at.isSmallerThanValue(to),
          ))
          .go();
      await syncSavingsAccounts(db);
    });

/// Undoes the update of [accountId]'s balances typed at [at]: the balances
/// go, and with them the interest and correction they showed.
Future<void> undoSavingsUpdate(AppDatabase db, int accountId, DateTime at) =>
    db.transaction(() async {
      final second = wholeSecond(at);
      await (db.delete(db.savingsReadings)..where(
            (r) =>
                r.at.isBiggerOrEqualValue(second) &
                r.at.isSmallerThanValue(
                  second.add(const Duration(seconds: 1)),
                ) &
                r.pocketId.isInQuery(
                  db.selectOnly(db.savingsPockets)
                    ..addColumns([db.savingsPockets.id])
                    ..where(db.savingsPockets.accountId.equals(accountId)),
                ),
          ))
          .go();
      await settleSavingsReadings(db, accountId);
    });

/// [at] to the second, as the database keeps times.
DateTime wholeSecond(DateTime at) => DateTime.fromMillisecondsSinceEpoch(
  at.millisecondsSinceEpoch ~/ 1000 * 1000,
  isUtc: true,
);

/// Works out [accountId]'s interest and corrections again from its pockets'
/// typed balances and the money in and out (see [settleAccount]). For each
/// time balances were typed it keeps at most one interest entry, income
/// under the Interest category, and one correction, which is never income
/// or spending; it changes their amounts when older payments turn up, and
/// removes them when their balances are gone.
Future<void> settleSavingsReadings(
  AppDatabase db,
  int accountId, {
  List<SavingsProduct> products = savingsProducts,
}) => db.transaction(() async {
  final account = await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(accountId))).getSingleOrNull();
  if (account == null || account.product == null) return;
  await _settle(
    db,
    _Kept(account, savingsProductById(account.product, products: products)),
  );
});

/// A savings account the app keeps, with the product it is when this app
/// knows it.
class _Kept {
  _Kept(this.account, this.product, {this.primary = true, this.lines});

  final Account account;
  final SavingsProduct? product;

  /// Whether payments naming the product are mirrored here: on the first
  /// account of the product only, so a second fund account that its own
  /// messages made (two Etica accounts, say) never takes them twice.
  final bool primary;

  /// Which line's account takes a move of a product kept per line (D-31).
  final _Lines? lines;

  /// What [row], on another account, is to this one's product. A product
  /// kept per line takes it here only when this is the account for its
  /// line (see [_Lines.targetOf]); [pairedOn] is the account its other
  /// side is on, if any.
  SavingsMove? moveOf(TransactionRecord row, {int? pairedOn}) {
    final product = this.product;
    if (product == null) return null;
    final lines = this.lines;
    if (lines != null && keptPerLine(product)) {
      return lines.targetOf(product.id, row, pairedOn: pairedOn) == account.id
          ? _moveOf(row, product)
          : null;
    }
    return primary ? _moveOf(row, product) : null;
  }

  /// Whether [row], on another account, may belong here: it names the
  /// product, or the person said it moved to or from this account.
  bool concerns(TransactionRecord row, {int? pairedOn}) =>
      row.accountId != account.id &&
      (row.transferAccountId == account.id ||
          moveOf(row, pairedOn: pairedOn) != null);
}

SavingsMove? _moveOf(
  TransactionRecord row,
  SavingsProduct? product, {
  List<SavingsProduct>? products,
}) => savingsMoveOf(
  kind: row.kind,
  direction: row.direction,
  counterpartyKind: row.counterpartyKind,
  counterpartyValue: row.counterpartyValue,
  counterpartyName: row.counterpartyName,
  products: products ?? [?product],
);

Future<List<_Kept>> _keptAccounts(
  AppDatabase db,
  List<SavingsProduct> products,
) async {
  final seen = <String>{};
  final accounts =
      await (db.select(db.accounts)
            ..where((a) => a.product.isNotNull())
            ..orderBy([(a) => OrderingTerm.asc(a.id)]))
          .get();
  final lines =
      accounts.any(
        (a) => keptPerLine(savingsProductById(a.product, products: products)),
      )
      ? await _linesOf(db, accounts, products)
      : null;
  return [
    for (final a in accounts)
      _Kept(
        a,
        savingsProductById(a.product, products: products),
        primary: seen.add(a.product!),
        lines: lines,
      ),
  ];
}

/// The account [product] is kept on once the person said Add (decision
/// 0026 item 5), made or taken on in one step, and its id. A product with
/// messages of its own (Etica MMF) takes on the account those messages
/// landed on; otherwise a new account is made, named [name] or after the
/// product, opened at [at] and, for an M-Pesa family member, under the
/// wallet its first move was on. A product kept already keeps its account.
///
/// A product kept per M-Pesa line (D-31) gets an account for each line its
/// moves were on, each under its line's wallet; the id returned is the
/// one for the line of [transactionId], the payment the question was asked
/// under, else for the line of its first move.
Future<int> keepSavingsAccount(
  AppDatabase db,
  SavingsProduct product, {
  required DateTime at,
  String? name,
  int? transactionId,
}) => db.transaction(() async {
  final accounts = await (db.select(
    db.accounts,
  )..orderBy([(a) => OrderingTerm.asc(a.id)])).get();
  for (final a in accounts) {
    if (a.product == product.id) return a.id;
  }
  if (keptPerLine(product)) {
    return _keepOnLines(
      db,
      product,
      accounts,
      at: at,
      name: name,
      transactionId: transactionId,
    );
  }
  if (product.institutionId case final institution?) {
    for (final a in accounts) {
      if (a.institutionId != institution ||
          a.product != null ||
          a.type.isBetweenSpaces) {
        continue;
      }
      await (db.update(db.accounts)..where((t) => t.id.equals(a.id))).write(
        AccountsCompanion(
          product: Value(product.id),
          type: Value(product.type),
          // Named after the fund rather than the company its messages are
          // from, unless the person named it.
          name: name != null
              ? Value(name)
              : a.name == product.provider
              ? Value(product.name)
              : const Value.absent(),
        ),
      );
      return a.id;
    }
  }
  final byId = {for (final a in accounts) a.id: a};
  TransactionRecord? first;
  for (final r in await _named(db, product).get()) {
    final on = byId[r.accountId];
    if (on == null || on.product != null || on.type.isBetweenSpaces) continue;
    if (_moveOf(r, product) != null) {
      first = r;
      break;
    }
  }
  final from = first == null ? null : byId[first.accountId];
  return db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name ?? product.name,
          type: product.type,
          currency: Value(product.currency),
          openingDate: first != null && first.occurredAt.isBefore(at)
              ? first.occurredAt
              : at,
          product: Value(product.id),
          institutionId: Value(product.institutionId),
          familyOf: Value(
            product.inMpesaFamily && from?.type == AccountType.mpesa
                ? from!.id
                : null,
          ),
        ),
      );
});

// One account per M-Pesa line (D-31). M-Shwari and Ziidi are known by
// their product and the line whose wallet moves money to and from them: a
// move on line 2 goes to line 2's account, made under line 2's wallet,
// never into line 1's. Where one account already holds moves from two
// lines, nothing is split or merged: the person is asked
// ([savingsLineQuestions]) and their answer kept ([answerSavingsLines]).

/// The line an account is on: an M-Pesa line's, a Pochi la Biashara's, or
/// `1` for M-Pesa not split into lines and any other account.
String _lineOfAccount(Account account) =>
    lineOfReference(account.reference) ?? pochiLineOf(account.reference) ?? '1';

/// Which account of a product kept per line (D-31) takes each move, from
/// the accounts as they are and the person's answers.
class _Lines {
  _Lines({
    required this.accounts,
    required this.byLine,
    required this.lineOfKept,
    required this.plain,
    required this.seen,
    required this.together,
    required this.answers,
  });

  /// Every account, by id.
  final Map<int, Account> accounts;

  /// Each product's accounts by the line they are for.
  final Map<String, Map<String, int>> byLine;

  /// The line each of those accounts is for.
  final Map<int, String> lineOfKept;

  /// Each product's account with no line in its reference, as every such
  /// account was before D-31.
  final Map<String, int> plain;

  /// The lines the moves in each of those accounts came on.
  final Map<int, Set<String>> seen;

  /// Products whose account with no line takes the moves of a line that
  /// has no account of its own: the person said "Same account", or it
  /// holds two lines' moves already and they have not answered yet, so
  /// nothing changes until they do.
  final Set<String> together;

  /// The answers kept, by product id.
  final Map<String, String> answers;

  String lineOf(int accountId) {
    final account = accounts[accountId];
    return account == null ? '1' : _lineOfAccount(account);
  }

  /// The account of [productId] that takes [row]: the one it is already
  /// mirrored on or matched with ([pairedOn]), so nothing kept moves; else
  /// its line's; else, while the product's lines are [together], the one
  /// with no line. Null when its line needs an account of its own.
  int? targetOf(String productId, TransactionRecord row, {int? pairedOn}) {
    final mine = byLine[productId]?.values.toSet() ?? const <int>{};
    final all = {...mine, ?plain[productId]};
    for (final a in accounts.values) {
      if (a.product == productId) all.add(a.id);
    }
    if (pairedOn != null && all.contains(pairedOn)) return pairedOn;
    final named = row.transferAccountId;
    if (named != null && all.contains(named)) return named;
    final line = lineOf(row.accountId);
    if (byLine[productId]?[line] case final id?) return id;
    if (together.contains(productId)) return plain[productId];
    return null;
  }
}

/// [_Lines] for the savings accounts [kept].
Future<_Lines> _linesOf(
  AppDatabase db,
  List<Account> kept,
  List<SavingsProduct> products,
) async {
  final accounts = {
    for (final a in await db.select(db.accounts).get()) a.id: a,
  };
  final plain = <String, int>{};
  for (final a in kept) {
    final product = savingsProductById(a.product, products: products);
    if (!keptPerLine(product)) continue;
    if (savingsLineOfReference(product!.id, a.reference) == null) {
      plain.putIfAbsent(product.id, () => a.id);
    }
  }
  final seen = await _linesSeen(db, plain.values, accounts);
  final answers = await savingsLineAnswers(db);
  final byLine = <String, Map<String, int>>{};
  final lineOfKept = <int, String>{};
  for (final a in kept) {
    final product = savingsProductById(a.product, products: products);
    if (!keptPerLine(product)) continue;
    final String line;
    if (savingsLineOfReference(product!.id, a.reference) case final named?) {
      line = named;
    } else if (plain[product.id] != a.id) {
      continue;
    } else {
      // The account with no line is the line its moves came on; with two
      // or none, the line of the wallet it is under.
      final lines = seen[a.id] ?? const <String>{};
      final wallet = accounts[a.familyOf];
      line = lines.length == 1
          ? lines.single
          : wallet == null
          ? '1'
          : _lineOfAccount(wallet);
    }
    lineOfKept[a.id] = line;
    (byLine[product.id] ??= {}).putIfAbsent(line, () => a.id);
  }
  return _Lines(
    accounts: accounts,
    byLine: byLine,
    lineOfKept: lineOfKept,
    plain: plain,
    seen: seen,
    together: {
      for (final MapEntry(key: product, value: id) in plain.entries)
        if (answers[product] == linesTogether ||
            (answers[product] == null && (seen[id]?.length ?? 0) > 1))
          product,
    },
    answers: answers,
  );
}

/// The lines the money moved in and out of each of [accountIds] came on,
/// by the account each mirror names.
Future<Map<int, Set<String>>> _linesSeen(
  AppDatabase db,
  Iterable<int> accountIds,
  Map<int, Account> accounts,
) async {
  final ids = accountIds.toList();
  if (ids.isEmpty) return const {};
  final t = db.transactions;
  final e = db.savingsEntries;
  final rows =
      await (db.selectOnly(t, distinct: true).join([
              innerJoin(e, e.transactionId.equalsExp(t.id)),
            ])
            ..addColumns([t.accountId, t.transferAccountId])
            ..where(
              t.accountId.isIn(ids) &
                  t.transferAccountId.isNotNull() &
                  e.kind.isInValues([
                    SavingsEntryKind.paidIn,
                    SavingsEntryKind.takenOut,
                  ]),
            ))
          .get();
  final out = <int, Set<String>>{};
  for (final r in rows) {
    final from = accounts[r.read(t.transferAccountId)];
    final on = r.read(t.accountId);
    if (from == null || on == null) continue;
    (out[on] ??= <String>{}).add(_lineOfAccount(from));
  }
  return out;
}

/// The wallet of line [line] among [accounts]: its line account, else the
/// M-Pesa account not split into lines for the first line.
Account? _walletOn(Iterable<Account> accounts, String line) {
  final wallets = [
    for (final a in accounts)
      if (a.type == AccountType.mpesa) a,
  ];
  return wallets
          .where((a) => lineOfReference(a.reference) == line)
          .firstOrNull ??
      wallets.where((a) => _lineOfAccount(a) == line).firstOrNull;
}

/// Opens the accounts [rows] need: a move of a product kept per line, on a
/// line with no account of the product yet, while the product is kept and
/// not declined (D-31). Each opens at its line's first move, under its
/// line's wallet. Returns whether any was opened.
Future<bool> _openLineAccounts(
  AppDatabase db,
  Iterable<TransactionRecord> rows,
  List<_Kept> kept,
  Map<int, TransactionRecord> partners,
) async {
  final lines = kept.firstOrNull?.lines;
  if (lines == null) return false;
  final perLine = {
    for (final k in kept)
      if (keptPerLine(k.product)) k.product!.id: k.product!,
  };
  if (perLine.isEmpty) return false;
  final declined = await declinedSavingsProducts(db);
  final firstAt = <(String, String), DateTime>{};
  for (final r in rows) {
    final on = lines.accounts[r.accountId];
    if (on == null || on.product != null || on.type.isBetweenSpaces) continue;
    // Matched with, or said to be, a move to another account: left alone.
    final partner = partners[r.transferPairId];
    if (r.transferAccountId != null && partner == null) continue;
    for (final product in perLine.values) {
      if (declined.contains(product.id)) continue;
      if (r.currency != product.currency) continue;
      if (_moveOf(r, product) == null) continue;
      final pairedOn = partner?.accountId;
      if (lines.targetOf(product.id, r, pairedOn: pairedOn) != null) continue;
      if (partner != null &&
          lines.accounts[pairedOn]?.product == null &&
          _pairedByHand(r, partner)) {
        continue;
      }
      final key = (product.id, lines.lineOf(r.accountId));
      final had = firstAt[key];
      if (had == null || r.occurredAt.isBefore(had)) {
        firstAt[key] = r.occurredAt;
      }
    }
  }
  for (final MapEntry(key: (productId, line), value: at) in firstAt.entries) {
    await _openOnLine(
      db,
      perLine[productId]!,
      line,
      at: at,
      lines: await _linesOf(
        db,
        await (db.select(db.accounts)
              ..where((a) => a.product.isNotNull())
              ..orderBy([(a) => OrderingTerm.asc(a.id)]))
            .get(),
        [...perLine.values],
      ),
    );
  }
  return firstAt.isNotEmpty;
}

/// Opens [product]'s account on line [line] at [at], under that line's
/// wallet, and returns its id. Its reference keys the line
/// ([savingsReferenceOn]). Once the product has an account on another line,
/// each is named after its line, unless the person named it.
Future<int> _openOnLine(
  AppDatabase db,
  SavingsProduct product,
  String line, {
  required DateTime at,
  required _Lines lines,
}) async {
  final siblings = [
    for (final a in lines.accounts.values)
      if (a.product == product.id) a,
  ]..sort((a, b) => a.id.compareTo(b.id));
  final wallet = _walletOn(lines.accounts.values, line);
  final id = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: siblings.isEmpty
              ? product.name
              : savingsNameOnLine(product.name, line),
          type: product.type,
          currency: Value(product.currency),
          openingDate: at,
          product: Value(product.id),
          institutionId: Value(product.institutionId),
          reference: Value(
            savingsReferenceOn(
              product.id,
              line,
              plainTaken: lines.plain.containsKey(product.id),
            ),
          ),
          familyOf: Value(wallet?.id),
        ),
      );
  // The account already there now shares its product: named apart too.
  for (final other in siblings) {
    final theirs = lines.lineOfKept[other.id];
    if (theirs == null || other.name != product.name) continue;
    await (db.update(db.accounts)..where((a) => a.id.equals(other.id))).write(
      AccountsCompanion(name: Value(savingsNameOnLine(product.name, theirs))),
    );
  }
  return id;
}

/// [keepSavingsAccount] for a product kept per line: an account for each
/// line its moves were on, opened at that line's first move (or [at],
/// when earlier) under the wallet that move was on. With no move, one
/// account with no line, as before.
Future<int> _keepOnLines(
  AppDatabase db,
  SavingsProduct product,
  List<Account> accounts, {
  required DateTime at,
  String? name,
  int? transactionId,
}) async {
  final byId = {for (final a in accounts) a.id: a};
  final first = <String, TransactionRecord>{};
  String? asked;
  for (final r in await _named(db, product).get()) {
    final on = byId[r.accountId];
    if (on == null || on.product != null || on.type.isBetweenSpaces) continue;
    if (_moveOf(r, product) == null) continue;
    final line = _lineOfAccount(on);
    first.putIfAbsent(line, () => r);
    if (r.id == transactionId) asked = line;
  }
  if (first.isEmpty) {
    return db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name ?? product.name,
            type: product.type,
            currency: Value(product.currency),
            openingDate: at,
            product: Value(product.id),
            institutionId: Value(product.institutionId),
          ),
        );
  }
  final mine = asked ?? first.keys.first;
  final ids = <String, int>{};
  for (final MapEntry(key: line, value: r) in first.entries) {
    final from = byId[r.accountId]!;
    ids[line] = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: first.length == 1 || (line == mine && name != null)
                ? name ?? product.name
                : savingsNameOnLine(product.name, line),
            type: product.type,
            currency: Value(product.currency),
            openingDate: r.occurredAt.isBefore(at) ? r.occurredAt : at,
            product: Value(product.id),
            institutionId: Value(product.institutionId),
            reference: Value(savingsReferenceOn(product.id, line)),
            familyOf: Value(from.type == AccountType.mpesa ? from.id : null),
          ),
        );
  }
  return ids[mine]!;
}

/// The answers to "Are they two accounts?" (D-31), by product id:
/// [linesTogether] or [linesApart].
Future<Map<String, String>> savingsLineAnswers(AppDatabase db) async {
  final row = await (db.select(
    db.appSettings,
  )..where((s) => s.key.equals(savingsLinesKey))).getSingleOrNull();
  if (row == null) return {};
  try {
    final decoded = jsonDecode(row.value);
    return {
      if (decoded is Map)
        for (final MapEntry(:key, :value) in decoded.entries)
          if (key is String && (value == linesTogether || value == linesApart))
            key: value as String,
    };
  } on FormatException {
    return {};
  }
}

/// The questions to ask (D-31): each product kept per line whose one
/// account holds moves from two lines or more, not answered yet. Each line
/// shows the last balance its messages printed of the account, if any did.
Future<List<SavingsLineQuestion>> savingsLineQuestions(
  AppDatabase db, {
  List<SavingsProduct> products = savingsProducts,
}) async {
  final lines = (await _keptAccounts(db, products)).firstOrNull?.lines;
  if (lines == null) return const [];
  final out = <SavingsLineQuestion>[];
  for (final MapEntry(key: productId, value: accountId)
      in lines.plain.entries) {
    if (lines.answers.containsKey(productId)) continue;
    final seen = lines.seen[accountId] ?? const <String>{};
    if (seen.length < 2) continue;
    final mirrors = [
      for (final e in await savingsEntriesOf(db, accountId))
        if (isSavingsMirror(e)) e.row,
    ];
    final paid = await _rowsById(db, [
      for (final m in mirrors) ?m.transferPairId,
    ]);
    final reported = <String, TransactionRecord>{};
    for (final m in mirrors) {
      final row = paid[m.transferPairId];
      if (row == null || row.otherBalanceMinor == null) continue;
      final line = lines.lineOf(m.transferAccountId!);
      final had = reported[line];
      if (had == null || !row.occurredAt.isBefore(had.occurredAt)) {
        reported[line] = row;
      }
    }
    out.add(
      SavingsLineQuestion(
        product: savingsProductById(productId, products: products)!,
        accountId: accountId,
        currency: lines.accounts[accountId]!.currency,
        lines: [
          for (final line in seen.toList()..sort(_byLineId))
            SavingsLineSeen(
              lineId: line,
              reportedMinor: reported[line]?.otherBalanceMinor,
              at: reported[line]?.occurredAt,
            ),
        ],
      ),
    );
  }
  return out;
}

int _byLineId(String a, String b) {
  final byNumber = (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0);
  return byNumber != 0 ? byNumber : a.compareTo(b);
}

/// The person's answer to "Are they two accounts?" for [productId] (D-31),
/// kept so it is not asked again. "Same account" ([together]) keeps every
/// line's moves going to the one account. "Keep two" opens an account for
/// each other line its moves came on, at [at], under that line's wallet,
/// and that line's moves go there from now on. Moves already in the one
/// account stay there: nothing kept is split or moved.
Future<void> answerSavingsLines(
  AppDatabase db,
  String productId, {
  required bool together,
  required DateTime at,
  List<SavingsProduct> products = savingsProducts,
}) => db.transaction(() async {
  final answers = {
    ...await savingsLineAnswers(db),
    productId: together ? linesTogether : linesApart,
  };
  await db
      .into(db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: savingsLinesKey,
          value: jsonEncode(answers),
        ),
      );
  final product = savingsProductById(productId, products: products);
  final lines = (await _keptAccounts(db, products)).firstOrNull?.lines;
  final plain = lines?.plain[productId];
  if (product == null || lines == null || plain == null) return;
  if (!together) {
    final seen = (lines.seen[plain] ?? const <String>{}).toList()
      ..sort(_byLineId);
    var now = lines;
    for (final line in seen) {
      if (now.byLine[productId]?[line] != null) continue;
      await _openOnLine(db, product, line, at: at, lines: now);
      now = (await _keptAccounts(db, products)).first.lines!;
    }
  }
  await syncSavingsAccounts(db, accountId: plain, products: products);
});

/// The M-Pesa family members (decision 0026: M-Shwari, Ziidi, Etica MMF)
/// whose question is still open: neither added nor answered "Not now".
/// While it is, each of their moves waits as an own transfer, never income
/// or spending (0026 item 5), and the M-Pesa side keeps its message's
/// amount, so the wallet's balance stays as its messages print it. Nothing
/// is written for it: once the person answers, the moves are linked to the
/// account they added, or count again as they did before the family was
/// read (a send to M-Shwari as saving, money back as money received).
class FamilyHold {
  FamilyHold._(this.products, this._kept, this._ownProduct);

  /// The members waiting for an answer.
  final List<SavingsProduct> products;

  /// Accounts a moving payment is never on: savings accounts the app keeps
  /// and accounts kept for money between spaces.
  final Set<int> _kept;

  /// Accounts a waiting member's own messages landed on (Etica's): the
  /// member's product id, by account id.
  final Map<int, String> _ownProduct;

  Iterable<int> get _own => _ownProduct.keys;

  /// Whether [record] is a move of a member waiting for an answer: on the
  /// account its own messages landed on, or between a day-to-day account
  /// and the member, by the name it prints. Moves the person matched or
  /// said went elsewhere are theirs, and do not wait.
  bool holds(TransactionRecord record) {
    if (record.transferPairId != null || record.transferAccountId != null) {
      return false;
    }
    if (record.kind == TransactionKind.correction) return false;
    if (_ownProduct.containsKey(record.accountId)) return true;
    if (_kept.contains(record.accountId)) return false;
    return _moveOf(record, null, products: products) != null;
  }

  /// The products still waiting for an answer in [db], and what each holds;
  /// null when none is, which costs the ledger nothing.
  static Future<FamilyHold?> of(
    AppDatabase db, {
    List<SavingsProduct> products = savingsProducts,
  }) async {
    final family = [
      for (final p in products)
        if (p.keptOnItsOwn) p,
    ];
    if (family.isEmpty) return null;
    final accounts = await db.select(db.accounts).get();
    final declined = await declinedSavingsProducts(db);
    final waiting = [
      for (final p in family)
        if (!declined.contains(p.id) && !accounts.any((a) => a.product == p.id))
          p,
    ];
    if (waiting.isEmpty) return null;
    final institutions = {for (final p in waiting) ?p.institutionId: p.id};
    return FamilyHold._(
      waiting,
      {
        for (final a in accounts)
          if (a.product != null || a.type.isBetweenSpaces) a.id,
      },
      {
        for (final a in accounts)
          if (a.product == null &&
              !a.type.isBetweenSpaces &&
              institutions.containsKey(a.institutionId))
            a.id: institutions[a.institutionId]!,
      },
    );
  }
}

/// Writes the moves [hold] holds (of [product] only, when given) again as
/// they are, so the journal posts them again and every screen reads them
/// afresh: an answer changes how they count without changing them.
Future<void> touchHeldMoves(
  AppDatabase db,
  FamilyHold hold, {
  SavingsProduct? product,
}) async {
  final ids = <int>{};
  for (final p in hold.products) {
    if (product != null && p.id != product.id) continue;
    for (final r in await _named(db, p).get()) {
      if (hold.holds(r)) ids.add(r.id);
    }
  }
  final own = [
    for (final id in hold._own)
      if (product == null || hold._ownProduct[id] == product.id) id,
  ];
  if (own.isNotEmpty) {
    for (final r in await (db.select(
      db.transactions,
    )..where((t) => t.accountId.isIn(own))).get()) {
      if (hold.holds(r)) ids.add(r.id);
    }
  }
  final list = ids.toList();
  for (var i = 0; i < list.length; i += 500) {
    final chunk = list.sublist(
      i,
      i + 500 > list.length ? list.length : i + 500,
    );
    await db.customUpdate(
      'UPDATE transactions SET account_id = account_id '
      'WHERE id IN (${List.filled(chunk.length, '?').join(', ')})',
      variables: [for (final id in chunk) Variable.withInt(id)],
      updates: {db.transactions},
      updateKind: UpdateKind.update,
    );
  }
}

/// The products the person said are not theirs, removed, or answered "Not
/// now" about (see [savingsDeclinedKey]).
Future<Set<String>> declinedSavingsProducts(AppDatabase db) async {
  final row = await (db.select(
    db.appSettings,
  )..where((s) => s.key.equals(savingsDeclinedKey))).getSingleOrNull();
  if (row == null) return {};
  try {
    final decoded = jsonDecode(row.value);
    return declinedProductsFromJson(
      decoded is Map<String, Object?> ? decoded : null,
    );
  } on FormatException {
    return {};
  }
}

Future<Map<int, TransactionRecord>> _rowsById(
  AppDatabase db,
  Iterable<int> ids,
) async {
  final list = ids.toSet().toList();
  final found = <int, TransactionRecord>{};
  // SQLite caps the number of values in one query.
  for (var i = 0; i < list.length; i += 500) {
    final chunk = list.sublist(
      i,
      i + 500 > list.length ? list.length : i + 500,
    );
    for (final r in await (db.select(
      db.transactions,
    )..where((t) => t.id.isIn(chunk))).get()) {
      found[r.id] = r;
    }
  }
  return found;
}

/// Transactions whose printed name may be [product]'s, oldest first: a
/// loose match in the database, which [savingsMoveOf] then decides.
SimpleSelectStatement<$TransactionsTable, TransactionRecord> _named(
  AppDatabase db,
  SavingsProduct product,
) {
  final words = {
    for (final name in [...product.payeeNames, ...?product.moneyBackNames])
      name.split(' ').first,
  };
  return db.select(db.transactions)
    ..where((t) {
      Expression<bool> names = const Constant(false);
      for (final word in words) {
        names =
            names |
            t.counterpartyName.like('%$word%') |
            t.counterpartyValue.like('%$word%');
      }
      return names &
          ((t.kind.isInValues([TransactionKind.paybill, TransactionKind.sent]) &
                  t.direction.equalsValue(TransactionDirection.outflow)) |
              (t.kind.equalsValue(TransactionKind.received) &
                  t.direction.equalsValue(TransactionDirection.inflow)));
    })
    ..orderBy([
      (t) => OrderingTerm.asc(t.occurredAt),
      (t) => OrderingTerm.asc(t.id),
    ]);
}

/// Whether the pair [row] and [partner] is one the person made: either side
/// names its other account, was typed by hand, or the two are not a pair
/// that pairing makes by itself (see `findOwnTransfers`).
bool _pairedByHand(TransactionRecord row, TransactionRecord partner) {
  if (row.transferAccountId != null || partner.transferAccountId != null) {
    return true;
  }
  if (row.source == TransactionSource.manual ||
      partner.source == TransactionSource.manual ||
      row.direction == partner.direction) {
    return true;
  }
  if (row.occurredAt.difference(partner.occurredAt).abs() >
      defaultTransferWindow) {
    return true;
  }
  final out = row.direction == TransactionDirection.outflow ? row : partner;
  final into = identical(out, row) ? partner : row;
  LedgerEntry entry(TransactionRecord r) => LedgerEntry(
    id: r.id,
    accountId: r.accountId,
    occurredAt: r.occurredAt,
    amountMinor: r.amountMinor,
    direction: r.direction,
    kind: r.kind ?? TransactionKind.bank,
    currency: r.currency,
    feeMinor: r.feeMinor,
  );
  final fit = transferFit(entry(out), entry(into));
  return fit == null || fit == TransferFit.loose;
}

bool _sameSecond(DateTime a, DateTime b) =>
    a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;

/// An entry on a savings account: its transaction and its record.
typedef SavingsEntryRecord = ({TransactionRecord row, SavingsEntryRow entry});

/// The entries on savings account [accountId], oldest first.
Future<List<SavingsEntryRecord>> savingsEntriesOf(
  AppDatabase db,
  int accountId,
) async {
  final t = db.transactions;
  final e = db.savingsEntries;
  final rows =
      await (db.select(t).join([innerJoin(e, e.transactionId.equalsExp(t.id))])
            ..where(t.accountId.equals(accountId))
            ..orderBy([OrderingTerm.asc(t.occurredAt), OrderingTerm.asc(t.id)]))
          .get();
  return [for (final r in rows) (row: r.readTable(t), entry: r.readTable(e))];
}

/// The times (seconds since the epoch) of the interest entries among
/// [entries] that no longer count as income because the person filed them
/// as something else: under a category that is not income or none, as a
/// move of their own, or left out of totals. The Savings screen then shows
/// that interest as another change, as Home and Insights do.
Future<Set<int>> interestFiledElsewhere(
  AppDatabase db,
  Iterable<SavingsEntryRecord> entries,
) async {
  final interest = [
    for (final e in entries)
      if (e.entry.kind == SavingsEntryKind.interest) e.row,
  ];
  if (interest.isEmpty) return const {};
  final ids = {for (final r in interest) ?r.categoryOverrideId};
  final income = ids.isEmpty
      ? const <int>{}
      : {
          for (final c in await (db.select(
            db.categories,
          )..where((c) => c.id.isIn(ids))).get())
            if (c.type == CategoryType.income) c.id,
        };
  return {
    for (final r in interest)
      if (!income.contains(r.categoryOverrideId) ||
          r.hiddenFromTotals ||
          r.transferPairId != null ||
          r.transferAccountId != null)
        r.occurredAt.millisecondsSinceEpoch ~/ 1000,
  };
}

/// Whether an entry is a mirror the app wrote: money in or out that names
/// the account its other side is on. Money the person typed on the savings
/// account names none.
bool isSavingsMirror(SavingsEntryRecord e) =>
    (e.entry.kind == SavingsEntryKind.paidIn ||
        e.entry.kind == SavingsEntryKind.takenOut) &&
    e.row.transferAccountId != null;

/// Brings [kept] in step with the payments: every one, or [only] those,
/// which may also be transactions on the account itself.
Future<SavingsSync> _sync(
  AppDatabase db,
  _Kept kept, {
  List<TransactionRecord>? only,
}) async {
  final account = kept.account;
  final t = db.transactions;
  var pockets = await savingsPocketsOf(db, account.id);

  // The payments to look at, oldest first.
  final List<TransactionRecord> candidates;
  if (only != null) {
    candidates = [
      for (final r in only)
        if (r.accountId != account.id) r,
    ];
    // A message of the account's own (Etica's notice) is the other side of
    // the payment that prints its code: that payment is looked at again,
    // so the notice takes its mirror's place.
    final codes = {
      for (final r in only)
        if (r.accountId == account.id) ...[?r.receiptNo, ?r.linkedReceiptNo],
    };
    if (codes.isNotEmpty) {
      final have = {for (final r in candidates) r.id};
      for (final r
          in await (db.select(t)..where(
                (t) =>
                    t.accountId.equals(account.id).not() &
                    (t.receiptNo.isIn(codes) | t.linkedReceiptNo.isIn(codes)),
              ))
              .get()) {
        if (have.add(r.id)) candidates.add(r);
      }
    }
  } else {
    final own = db.alias(t, 'own');
    final found = <int, TransactionRecord>{
      if (kept.product != null)
        for (final r in await _named(db, kept.product!).get()) r.id: r,
      for (final r
          in await (db.select(t)..where(
                (t) =>
                    t.transferAccountId.equals(account.id) |
                    t.id.isInQuery(
                      db.selectOnly(own)
                        ..addColumns([own.transferPairId])
                        ..where(
                          own.accountId.equals(account.id) &
                              own.transferPairId.isNotNull(),
                        ),
                    ),
              ))
              .get())
        r.id: r,
    };
    candidates = [
      for (final r in found.values)
        if (r.accountId != account.id) r,
    ];
  }
  candidates.sort((a, b) {
    final byTime = a.occurredAt.compareTo(b.occurredAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
  final partners = await _rowsById(db, [
    for (final r in candidates) ?r.transferPairId,
  ]);

  // Transactions on the account that are not entries yet: typed there, or
  // moved there. Corrections the person made stay as they are.
  final strays =
      await (db.select(t)..where(
            (t) =>
                t.accountId.equals(account.id) &
                (only == null
                    ? const Constant(true)
                    : t.id.isIn([for (final r in only) r.id])) &
                t.id.isNotInQuery(
                  db.selectOnly(db.savingsEntries)
                    ..addColumns([db.savingsEntries.transactionId]),
                ),
          ))
          .get();
  for (final row in strays) {
    if (row.kind == TransactionKind.correction) continue;
    await db
        .into(db.savingsEntries)
        .insert(
          SavingsEntriesCompanion.insert(
            transactionId: Value(row.id),
            kind: row.direction == TransactionDirection.inflow
                ? SavingsEntryKind.paidIn
                : SavingsEntryKind.takenOut,
          ),
        );
    // Money typed here has no message to wait for on another account.
    if (row.transferAccountId != null && row.transferPairId == null) {
      await (db.update(t)..where((t) => t.id.equals(row.id))).write(
        const TransactionsCompanion(transferAccountId: Value(null)),
      );
    }
  }

  final entries = {
    for (final e in await savingsEntriesOf(db, account.id)) e.row.id: e,
  };
  final mirrorOf = {
    for (final e in entries.values)
      if (isSavingsMirror(e) && e.row.transferPairId != null)
        e.row.transferPairId!: e,
  };

  final linked = <int>{};
  var refreshed = 0;
  var removed = 0;
  var skipped = 0;
  final wanted = <int>{};

  Future<SavingsPocketRow> pocketFor(String code) async {
    for (final p in pockets) {
      if (p.code == code) return p;
    }
    final live = [
      for (final p in pockets)
        if (!p.ignored) p,
    ];
    // The account's one pocket had no code until its first payment gave it.
    if (code.isNotEmpty && live.length == 1 && live.single.code.isEmpty) {
      await (db.update(db.savingsPockets)
            ..where((p) => p.id.equals(live.single.id)))
          .write(SavingsPocketsCompanion(code: Value(code)));
    } else {
      await db
          .into(db.savingsPockets)
          .insert(
            SavingsPocketsCompanion.insert(
              accountId: account.id,
              code: code,
              name: code.isEmpty ? account.name : code,
            ),
          );
    }
    pockets = await savingsPocketsOf(db, account.id);
    return pockets.firstWhere((p) => p.code == code);
  }

  for (var row in candidates) {
    final named = row.transferAccountId == account.id;
    final partner = partners[row.transferPairId];
    final mirror = mirrorOf[row.id];
    final move = kept.moveOf(
      row,
      pairedOn: mirror != null ? account.id : partner?.accountId,
    );
    if (move == null && !named) continue;
    if (row.currency != account.currency) {
      if (move != null) skipped++;
      continue;
    }
    if (partner != null && partner.id != mirror?.row.id) {
      // Its other side is already on this account, as the person matched
      // it there.
      if (partner.accountId == account.id) continue;
      // Matched with a transaction on another account.
      if (named || mirror != null || _pairedByHand(row, partner)) {
        if (move != null) skipped++;
        continue;
      }
      // Pairing matched it with something unrelated: undo that, for good.
      final out = row.direction == TransactionDirection.outflow;
      await db
          .into(db.declinedTransfers)
          .insertOnConflictUpdate(
            DeclinedTransfersCompanion.insert(
              outflowId: out ? row.id : partner.id,
              inflowId: out ? partner.id : row.id,
            ),
          );
      await (db.update(t)..where((t) => t.id.isIn([row.id, partner.id]))).write(
        const TransactionsCompanion(transferPairId: Value(null)),
      );
      row = row.copyWith(transferPairId: const Value(null));
    } else if (!named && mirror == null && row.transferAccountId != null) {
      // The person, or its account number, says it went to another account.
      skipped++;
      continue;
    }

    final paidIn = row.direction == TransactionDirection.outflow;

    // The account's own message for this money (decision 0030: the same
    // code on both sides): it is the other side, and no mirror is needed.
    final real = await _ownSideOf(db, account, row);
    if (real != null) {
      await (db.update(t)..where((t) => t.id.equals(row.id))).write(
        TransactionsCompanion(
          transferPairId: Value(real.id),
          transferAccountId: const Value(null),
        ),
      );
      if (mirror != null) {
        await (db.update(t)
              ..where((t) => t.transferPairId.equals(mirror.row.id)))
            .write(const TransactionsCompanion(transferPairId: Value(null)));
        await (db.delete(t)..where((t) => t.id.equals(mirror.row.id))).go();
        mirrorOf.remove(row.id);
      }
      await (db.update(t)..where((t) => t.id.equals(real.id))).write(
        TransactionsCompanion(transferPairId: Value(row.id)),
      );
      await db
          .into(db.savingsEntries)
          .insertOnConflictUpdate(
            SavingsEntriesCompanion.insert(
              transactionId: Value(real.id),
              kind: paidIn
                  ? SavingsEntryKind.paidIn
                  : SavingsEntryKind.takenOut,
            ),
          );
      wanted.add(row.id);
      if (row.transferPairId != real.id) linked.add(row.id);
      continue;
    }

    int? pocketId;
    var coded = false;
    if (move is SavingsPayIn &&
        move.code.isNotEmpty &&
        kept.product?.goalsByCode != false) {
      final pocket = await pocketFor(move.code);
      // Not the person's own goal: its payments stay as they were.
      if (pocket.ignored) continue;
      pocketId = pocket.id;
      coded = true;
    }
    wanted.add(row.id);

    if (mirror == null) {
      final mirrorId = await db
          .into(t)
          .insert(
            TransactionsCompanion.insert(
              accountId: account.id,
              occurredAt: row.occurredAt,
              amountMinor: row.amountMinor,
              direction: paidIn
                  ? TransactionDirection.inflow
                  : TransactionDirection.outflow,
              currency: Value(row.currency),
              source: TransactionSource.manual,
              transferPairId: Value(row.id),
              transferAccountId: Value(row.accountId),
            ),
          );
      await db
          .into(db.savingsEntries)
          .insert(
            SavingsEntriesCompanion.insert(
              transactionId: Value(mirrorId),
              pocketId: Value(pocketId),
              kind: paidIn
                  ? SavingsEntryKind.paidIn
                  : SavingsEntryKind.takenOut,
            ),
          );
      await (db.update(t)..where((t) => t.id.equals(row.id))).write(
        TransactionsCompanion(
          transferPairId: Value(mirrorId),
          transferAccountId: Value(account.id),
        ),
      );
      linked.add(row.id);
      continue;
    }

    // An existing mirror follows its payment.
    final m = mirror.row;
    final direction = paidIn
        ? TransactionDirection.inflow
        : TransactionDirection.outflow;
    var changed = false;
    if (!_sameSecond(m.occurredAt, row.occurredAt) ||
        m.amountMinor != row.amountMinor ||
        m.currency != row.currency ||
        m.direction != direction ||
        m.transferAccountId != row.accountId) {
      await (db.update(t)..where((t) => t.id.equals(m.id))).write(
        TransactionsCompanion(
          occurredAt: Value(row.occurredAt),
          amountMinor: Value(row.amountMinor),
          currency: Value(row.currency),
          direction: Value(direction),
          transferAccountId: Value(row.accountId),
        ),
      );
      changed = true;
    }
    if (row.transferPairId != m.id || row.transferAccountId != account.id) {
      await (db.update(t)..where((t) => t.id.equals(row.id))).write(
        TransactionsCompanion(
          transferPairId: Value(m.id),
          transferAccountId: Value(account.id),
        ),
      );
      changed = true;
    }
    final kind = paidIn ? SavingsEntryKind.paidIn : SavingsEntryKind.takenOut;
    if (mirror.entry.kind != kind ||
        (coded && mirror.entry.pocketId != pocketId)) {
      await (db.update(
        db.savingsEntries,
      )..where((e) => e.transactionId.equals(m.id))).write(
        SavingsEntriesCompanion(
          kind: Value(kind),
          pocketId: coded ? Value(pocketId) : const Value.absent(),
        ),
      );
      changed = true;
    }
    if (changed) refreshed++;
  }

  // Mirrors whose payment is gone, or is no longer this account's.
  final looked = {for (final r in candidates) r.id};
  for (final e in entries.values) {
    if (!isSavingsMirror(e)) continue;
    final pairId = e.row.transferPairId;
    if (pairId != null && wanted.contains(pairId)) continue;
    // Looking at some payments only says nothing about the others.
    if (only != null && (pairId == null || !looked.contains(pairId))) continue;
    // Its payment, when still here, goes back to how it was counted.
    if (pairId != null) {
      await (db.update(t)..where(
            (t) => t.id.equals(pairId) & t.transferAccountId.equals(account.id),
          ))
          .write(const TransactionsCompanion(transferAccountId: Value(null)));
    }
    await (db.update(t)..where((t) => t.transferPairId.equals(e.row.id))).write(
      const TransactionsCompanion(transferPairId: Value(null)),
    );
    await (db.delete(t)..where((t) => t.id.equals(e.row.id))).go();
    removed++;
  }

  await _assignPockets(db, account);
  if (kept.product?.balanceInMessages ?? false) {
    await _readingsFromMessages(db, account, wanted, full: only == null);
  }
  await _settle(db, kept);
  return SavingsSync(
    linked: linked,
    refreshed: refreshed,
    removed: removed,
    skipped: skipped,
  );
}

/// The message on [account] itself that is the other side of [row], a
/// payment on another account: the opposite way, the same amount and
/// currency, and the same code printed on both (decision 0030), not paired
/// with anything else. Null when there is none, as for money paid in from
/// M-Pesa, which only M-Pesa's message tells of.
Future<TransactionRecord?> _ownSideOf(
  AppDatabase db,
  Account account,
  TransactionRecord row,
) async {
  final codes = {?row.receiptNo, ?row.linkedReceiptNo};
  if (codes.isEmpty) return null;
  final t = db.transactions;
  final found =
      await (db.select(t)
            ..where(
              (t) =>
                  t.accountId.equals(account.id) &
                  t.source.equalsValue(TransactionSource.manual).not() &
                  t.direction.equalsValue(row.direction).not() &
                  t.amountMinor.equals(row.amountMinor) &
                  t.currency.equals(row.currency) &
                  (t.receiptNo.isIn(codes) | t.linkedReceiptNo.isIn(codes)) &
                  (t.transferPairId.isNull() | t.transferPairId.equals(row.id)),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.id)])
            ..limit(1))
          .getSingleOrNull();
  return found;
}

/// Sets [account]'s balance from the messages that print it (M-Shwari's,
/// in M-Pesa's message moving money to or from it): one reading of its
/// one pocket at the time of each linked payment in [linked] that prints
/// one. With [full], readings from messages whose payment is no longer
/// linked go. What the person typed stays as it is.
Future<void> _readingsFromMessages(
  AppDatabase db,
  Account account,
  Set<int> linked, {
  required bool full,
}) async {
  final pocket = (await savingsPocketsOf(
    db,
    account.id,
  )).where((p) => !p.ignored).firstOrNull;
  if (pocket == null) return;
  final printed = <int, (DateTime, int)>{};
  for (final r in (await _rowsById(db, linked)).values) {
    final balance = r.otherBalanceMinor;
    if (balance == null) continue;
    printed[r.occurredAt.millisecondsSinceEpoch ~/ 1000] = (
      r.occurredAt,
      balance,
    );
  }
  final readings = db.savingsReadings;
  final existing = await (db.select(
    readings,
  )..where((r) => r.pocketId.equals(pocket.id))).get();
  final byTime = {
    for (final r in existing) r.at.millisecondsSinceEpoch ~/ 1000: r,
  };
  for (final MapEntry(key: second, value: (at, balance)) in printed.entries) {
    final had = byTime[second];
    if (had == null) {
      await db
          .into(readings)
          .insert(
            SavingsReadingsCompanion.insert(
              pocketId: pocket.id,
              at: at,
              balanceMinor: balance,
              fromMessage: const Value(true),
            ),
          );
    } else if (had.fromMessage && had.balanceMinor != balance) {
      await (db.update(readings)..where((r) => r.id.equals(had.id))).write(
        SavingsReadingsCompanion(balanceMinor: Value(balance)),
      );
    }
  }
  if (!full) return;
  for (final r in existing) {
    if (!r.fromMessage) continue;
    if (printed.containsKey(r.at.millisecondsSinceEpoch ~/ 1000)) continue;
    await (db.delete(readings)..where((x) => x.id.equals(r.id))).go();
  }
}

/// [accountId]'s pockets, in the order they were first seen.
Future<List<SavingsPocketRow>> savingsPocketsOf(
  AppDatabase db,
  int accountId,
) =>
    (db.select(db.savingsPockets)
          ..where((p) => p.accountId.equals(accountId))
          ..orderBy([(p) => OrderingTerm.asc(p.id)]))
        .get();

/// Gives every account at least one pocket to type a balance for, and puts
/// money in or out that is in no pocket where the records can say: the only
/// pocket, or for money taken out, the only pocket open that day (see
/// [pocketForMoneyBack]). An entry leaves a pocket the person said is not
/// theirs. A pocket the person chose stays.
Future<void> _assignPockets(AppDatabase db, Account account) async {
  var pockets = await savingsPocketsOf(db, account.id);
  if (pockets.every((p) => p.ignored)) {
    final spare = pockets.where((p) => p.code.isEmpty).firstOrNull;
    if (spare != null) {
      await (db.update(db.savingsPockets)..where((p) => p.id.equals(spare.id)))
          .write(const SavingsPocketsCompanion(ignored: Value(false)));
    } else {
      await db
          .into(db.savingsPockets)
          .insert(
            SavingsPocketsCompanion.insert(
              accountId: account.id,
              code: '',
              name: account.name,
            ),
          );
    }
    pockets = await savingsPocketsOf(db, account.id);
  }
  final live = [
    for (final p in pockets)
      if (!p.ignored) p,
  ];
  final liveIds = {for (final p in live) p.id};
  final locks = [
    for (final p in live)
      (
        id: p.id,
        lockedUntil: p.lockedUntil == null
            ? null
            : CalendarDate.local(p.lockedUntil!),
      ),
  ];
  for (final e in await savingsEntriesOf(db, account.id)) {
    final kind = e.entry.kind;
    if (kind != SavingsEntryKind.paidIn && kind != SavingsEntryKind.takenOut) {
      continue;
    }
    if (liveIds.contains(e.entry.pocketId)) continue;
    final pocketId = kind == SavingsEntryKind.takenOut
        ? pocketForMoneyBack(locks, CalendarDate.local(e.row.occurredAt))
        : live.length == 1
        ? live.single.id
        : null;
    if (pocketId == e.entry.pocketId) continue;
    await (db.update(db.savingsEntries)
          ..where((s) => s.transactionId.equals(e.row.id)))
        .write(SavingsEntriesCompanion(pocketId: Value(pocketId)));
  }
}

/// What each of [accountId]'s pockets holds, by pocket id: its last typed
/// balance and the money in and out since (see [settlePocket]). Pockets
/// the person said are not theirs are left out.
Future<Map<int, int>> savingsPocketBalances(
  AppDatabase db,
  int accountId,
) async {
  final (:settled, entries: _) = await _settled(db, accountId);
  return {
    for (final MapEntry(key: id, value: pocket) in settled.pockets.entries)
      id: pocket.balanceMinor,
  };
}

/// [accountId]'s pockets worked out from its entries and typed balances,
/// with the entries read for it.
Future<({AccountSettlement settled, List<SavingsEntryRecord> entries})>
_settled(AppDatabase db, int accountId) async {
  final live = {
    for (final p in await savingsPocketsOf(db, accountId))
      if (!p.ignored) p.id,
  };
  final entries = await savingsEntriesOf(db, accountId);
  final flows = <int, List<PocketFlow>>{for (final id in live) id: []};
  for (final e in entries) {
    final sign = switch (e.entry.kind) {
      SavingsEntryKind.paidIn => 1,
      SavingsEntryKind.takenOut => -1,
      SavingsEntryKind.interest || SavingsEntryKind.correction => 0,
    };
    final pocketId = e.entry.pocketId;
    if (sign == 0 || pocketId == null || !live.contains(pocketId)) continue;
    flows[pocketId]!.add(
      PocketFlow(e.row.occurredAt, sign * e.row.amountMinor),
    );
  }
  final readings = <int, List<PocketReading>>{for (final id in live) id: []};
  if (live.isNotEmpty) {
    for (final r in await (db.select(
      db.savingsReadings,
    )..where((r) => r.pocketId.isIn(live))).get()) {
      readings[r.pocketId]!.add(
        PocketReading(
          at: r.at,
          balanceMinor: r.balanceMinor,
          gapIsInterest: r.gapIsInterest,
          fromMessage: r.fromMessage,
        ),
      );
    }
  }
  return (
    settled: settleAccount(flows: flows, readings: readings),
    entries: entries,
  );
}

/// The income category interest is filed under, made on first use. A
/// category of the person's own called Interest that is not income, such as
/// interest paid on a loan, is left as it is.
Future<int> _interestCategory(AppDatabase db) async {
  final keyed = await (db.select(
    db.categories,
  )..where((c) => c.key.equals(interestSeed.key))).getSingleOrNull();
  if (keyed != null) return keyed.id;
  final named =
      await (db.select(db.categories)..where(
            (c) => c.name.lower().equals(interestSeed.name.toLowerCase()),
          ))
          .getSingleOrNull();
  if (named == null || named.type == interestSeed.type) {
    return ensureCategory(db, interestSeed);
  }
  return ensureCategory(db, interestEarnedSeed);
}

/// The kind of transaction an interest or correction entry of [minor]
/// (signed) is: interest taken back goes out as a reversal, so it takes
/// income back rather than counting as spending.
TransactionKind? _entryKind(SavingsEntryKind kind, int minor) =>
    kind != SavingsEntryKind.interest
    ? TransactionKind.correction
    : minor < 0
    ? TransactionKind.reversal
    : null;

Future<void> _settle(AppDatabase db, _Kept kept) async {
  final account = kept.account;
  final t = db.transactions;
  final (:settled, :entries) = await _settled(db, account.id);

  // What each update should have recorded, by kind and time.
  final want = <(SavingsEntryKind, int), (DateTime, int)>{};
  for (final u in settled.updates) {
    final second = u.at.millisecondsSinceEpoch ~/ 1000;
    // Below zero, interest shown before taken back (E2).
    if (u.interestMinor != 0) {
      want[(SavingsEntryKind.interest, second)] = (u.at, u.interestMinor);
    }
    if (u.correctionMinor != 0) {
      want[(SavingsEntryKind.correction, second)] = (u.at, u.correctionMinor);
    }
  }
  for (final e in entries) {
    final kind = e.entry.kind;
    if (kind != SavingsEntryKind.interest &&
        kind != SavingsEntryKind.correction) {
      continue;
    }
    final key = (kind, e.row.occurredAt.millisecondsSinceEpoch ~/ 1000);
    final wanted = want.remove(key);
    if (wanted == null) {
      await (db.delete(t)..where((t) => t.id.equals(e.row.id))).go();
      continue;
    }
    final (_, minor) = wanted;
    final direction = minor < 0
        ? TransactionDirection.outflow
        : TransactionDirection.inflow;
    final rowKind = _entryKind(kind, minor);
    if (e.row.amountMinor != minor.abs() ||
        e.row.direction != direction ||
        e.row.kind != rowKind) {
      await (db.update(t)..where((t) => t.id.equals(e.row.id))).write(
        TransactionsCompanion(
          amountMinor: Value(minor.abs()),
          direction: Value(direction),
          kind: Value(rowKind),
        ),
      );
    }
  }
  int? interestCategory;
  for (final MapEntry(key: (kind, _), value: (at, minor)) in want.entries) {
    final interest = kind == SavingsEntryKind.interest;
    if (interest) interestCategory ??= await _interestCategory(db);
    final id = await db
        .into(t)
        .insert(
          TransactionsCompanion.insert(
            accountId: account.id,
            occurredAt: at,
            amountMinor: minor.abs(),
            direction: minor < 0
                ? TransactionDirection.outflow
                : TransactionDirection.inflow,
            kind: Value(_entryKind(kind, minor)),
            currency: Value(account.currency),
            source: TransactionSource.manual,
            counterpartyName: Value(
              interest
                  ? '${kept.product?.name ?? account.name} '
                        '${kept.product?.invested ?? false ? 'returns' : 'interest'}'
                  : null,
            ),
            categoryOverrideId: Value(interest ? interestCategory : null),
          ),
        );
    await db
        .into(db.savingsEntries)
        .insert(
          SavingsEntriesCompanion.insert(transactionId: Value(id), kind: kind),
        );
  }

  await _keepSavingsItems(db, account.id, account.currency, settled);

  // The account opens with its first entry: balances leave out anything
  // dated before an account's opening. An opening someone gave (the
  // person, the bank or a statement) is a known balance at a known time
  // and never moves (audit I4, B2): an entry dated before it posts on its
  // own day, and the opening entry, which already holds it, nets it out,
  // so the opening balance still reads as given.
  if (_givenOpening(account.openingBalanceSource)) return;
  final first =
      await (db.selectOnly(t)
            ..addColumns([t.occurredAt.min()])
            ..where(t.accountId.equals(account.id)))
          .map((row) => row.read(t.occurredAt.min()))
          .getSingle();
  if (first != null && first.isBefore(account.openingDate)) {
    await (db.update(db.accounts)..where((a) => a.id.equals(account.id))).write(
      AccountsCompanion(openingDate: Value(first)),
    );
  }
}

/// Whether an opening from [source] was given rather than guessed: typed
/// by the person, reported by the bank or read from a statement.
bool _givenOpening(BalanceSource? source) => switch (source) {
  BalanceSource.userSet ||
  BalanceSource.bankReported ||
  BalanceSource.statementImported => true,
  BalanceSource.unknown || null => false,
};

/// The reconciliation items of [accountId]'s savings pockets (version 102,
/// D5, DB-25): one per typed balance that showed something the records do
/// not, oldest first.
Future<List<ReconciliationItemRow>> savingsItemsOf(
  AppDatabase db,
  int accountId,
) async {
  final ids = [for (final p in await savingsPocketsOf(db, accountId)) p.id];
  if (ids.isEmpty) return const [];
  return (db.select(db.reconciliationItems)
        ..where(
          (r) =>
              r.subjectKind.equals(savingsPocketSubject) &
              r.subjectId.isIn(ids),
        )
        ..orderBy([
          (r) => OrderingTerm.asc(r.toAt),
          (r) => OrderingTerm.asc(r.subjectId),
        ]))
      .get();
}

/// [ReconciliationItems.subjectKind] of a savings pocket.
const savingsPocketSubject = 'savings_pocket';

/// Version 102's backfill (D5): every savings account's items, from its
/// pockets as they are worked out now. The interest and correction
/// entries are not touched, so no figure moves. Safe to run again.
Future<void> backfillSavingsItems(AppDatabase db) async {
  // Read plainly: an account row the app cannot read in full (an old kind,
  // say) still gets its items.
  for (final a
      in await db
          .customSelect(
            'SELECT id, currency FROM accounts WHERE product IS NOT NULL '
            'ORDER BY id',
          )
          .get()) {
    final id = a.read<int>('id');
    final (:settled, entries: _) = await _settled(db, id);
    await _keepSavingsItems(db, id, a.read<String>('currency'), settled);
  }
}

/// Keeps [accountId]'s savings items in step with what its typed balances
/// show ([settled]), D5 (DB-25): for each pocket's typed balance with a
/// gap, one item for the stretch since the balance before it, for the
/// whole gap, signed.
///
/// - The first balance: resolved as an `opening` (it was there before the
///   records), by `evidence`.
/// - A rise nobody has said anything about (`gap_is_interest` null): open,
///   never income, until the person answers (E1, E2).
/// - Otherwise resolved: `interest` where the settlement made interest of
///   it, else `correction`; by the `person` when they answered, else by
///   `evidence` (a message's balance, a mixed update, or a fall taking back
///   interest shown before). Where one balance is both, the reason says
///   how much of each.
///
/// The interest and correction entries still carry the postings; an item
/// is the record of what the balance showed and who explained it. An item
/// that no longer stands (its balance gone, or the gap closed by a payment
/// found later) is dismissed with a reason, never deleted.
Future<void> _keepSavingsItems(
  AppDatabase db,
  int accountId,
  String currency,
  AccountSettlement settled,
) async {
  final ids = settled.pockets.keys.toList();
  final answers = <(int, int), SavingsReadingRow>{};
  if (ids.isNotEmpty) {
    for (final r in await (db.select(
      db.savingsReadings,
    )..where((r) => r.pocketId.isIn(ids))).get()) {
      answers[(r.pocketId, r.at.millisecondsSinceEpoch ~/ 1000)] = r;
    }
  }
  final kept = <(int, int), ReconciliationItemRow>{
    for (final r in await savingsItemsOf(db, accountId))
      (r.subjectId, r.toAt.millisecondsSinceEpoch ~/ 1000): r,
  };
  final now = DateTime.now();
  final wanted = <(int, int)>{};
  for (final MapEntry(key: pocketId, value: pocket)
      in settled.pockets.entries) {
    DateTime? from;
    for (final o in pocket.outcomes) {
      final at = from;
      from = o.at;
      if (o.gapMinor == 0) continue;
      final key = (pocketId, o.at.millisecondsSinceEpoch ~/ 1000);
      wanted.add(key);
      final reading = answers[key];
      final open = o.unansweredRiseMinor > 0;
      final String? resolution = open
          ? null
          : o.isFirst
          ? 'opening'
          : o.interestMinor != 0
          ? 'interest'
          : 'correction';
      final String? by = open
          ? null
          : !o.isFirst && reading?.gapIsInterest != null
          ? 'person'
          : 'evidence';
      final reason = open
          ? 'Was the ${o.unansweredRiseMinor} rise interest? Not answered'
          : o.interestMinor != 0 && o.correctionMinor != 0
          ? 'interest ${o.interestMinor}, correction ${o.correctionMinor}'
          : null;
      final row = ReconciliationItemsCompanion(
        subjectKind: const Value(savingsPocketSubject),
        subjectId: Value(pocketId),
        fromAt: Value(at),
        toAt: Value(o.at),
        amountMinor: Value(o.gapMinor),
        currency: Value(currency),
        status: Value(open ? 'open' : 'resolved'),
        resolution: Value(resolution),
        resolvedBy: Value(by),
        reason: Value(reason),
        journalEntryId: const Value(null),
      );
      final was = kept[key];
      if (was == null) {
        await db
            .into(db.reconciliationItems)
            .insert(
              row.copyWith(
                createdAt: Value(now),
                resolvedAt: Value(open ? null : now),
              ),
            );
        continue;
      }
      if (was.fromAt == at &&
          was.amountMinor == o.gapMinor &&
          was.currency == currency &&
          was.status == (open ? 'open' : 'resolved') &&
          was.resolution == resolution &&
          was.resolvedBy == by &&
          was.reason == reason) {
        continue;
      }
      await (db.update(
        db.reconciliationItems,
      )..where((r) => r.id.equals(was.id))).write(
        row.copyWith(resolvedAt: Value(open ? null : (was.resolvedAt ?? now))),
      );
    }
  }
  for (final MapEntry(:key, value: was) in kept.entries) {
    if (wanted.contains(key) || was.status == 'dismissed') continue;
    await (db.update(
      db.reconciliationItems,
    )..where((r) => r.id.equals(was.id))).write(
      ReconciliationItemsCompanion(
        status: const Value('dismissed'),
        resolution: const Value(null),
        resolvedBy: const Value(null),
        journalEntryId: const Value(null),
        reason: const Value(
          'No longer a difference: the balance or '
          'the records behind it changed',
        ),
        resolvedAt: Value(now),
      ),
    );
  }
}
