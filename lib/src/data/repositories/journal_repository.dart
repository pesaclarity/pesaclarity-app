import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;

import '../../core/money/exact_rate.dart';
import '../../core/money/exchange_rates.dart';
import '../../core/providers/provider_reader.dart';
import '../../domain/books/adjustment_postings.dart';
import '../../domain/books/book_account.dart';
import '../../domain/books/books.dart';
import '../../domain/books/journal.dart';
import '../../domain/books/journal_balances.dart';
import '../../domain/consulting/billing/books_journal.dart';
import '../../domain/ledger/balances.dart';
import '../../domain/ledger/cross_currency_transfers.dart';
import '../../domain/ledger/fuliza_terms.dart';
import '../../domain/ledger/ledger_entry.dart';
import '../../domain/ledger/ledger_queries.dart';
import '../../domain/ledger/period_close.dart';
import '../../domain/money/convert_lines.dart';
import '../../domain/split/split_payment.dart';
import '../../domain/time/calendar.dart';
import '../currency/currency_service.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import '../database/financial_tables.dart';
import 'accounts_repository.dart';
import 'app_settings_repository.dart';
import 'balance_records_repository.dart';
import 'books_adjustments_journal.dart';
import 'consulting_journal.dart';
import 'fuliza_tracking.dart';
import 'loan_ledger.dart';
import 'own_moves.dart' show unconfirmedGuessIds;
import 'split_repository.dart';
import 'transactions_repository.dart';

/// What one [JournalRepository.sync] or [JournalRepository.rebuild] did.
class JournalSync {
  const JournalSync({required this.posted, required this.reversed});

  static const none = JournalSync(posted: 0, reversed: 0);

  /// New entries posted, replacements included.
  final int posted;

  /// Entries reversed: their source changed or is gone.
  final int reversed;

  bool get changed => posted > 0 || reversed > 0;

  JournalSync operator +(JournalSync o) =>
      JournalSync(posted: posted + o.posted, reversed: reversed + o.reversed);

  @override
  String toString() => 'JournalSync(posted: $posted, reversed: $reversed)';
}

/// The journal at one moment ([JournalRepository.snapshot]).
class JournalSnapshot {
  const JournalSnapshot({
    required this.balances,
    required this.live,
    required this.openItems,
  });

  /// Its balances: the whole journal (DB-16).
  final JournalBalances balances;

  /// Its live entries, as the books read them.
  final List<JournalEntry> live;

  /// The gaps reported balances left that nobody sorted.
  final List<OpenGapItem> openItems;
}

/// A gap a reported balance left unexplained (see
/// [JournalRepository.openItems]): the account, the transaction whose
/// balance it is in, when, in which currency, and how much (positive when
/// the account held more than the records explain).
typedef OpenGapItem = ({
  int accountId,
  int checkpointId,
  DateTime at,
  String currency,
  int gapMinor,
});

/// The open space's double-entry journal (decision 0018), kept in the
/// space's own database. Balances, On hand and everything that shows money
/// held read it through [read].
///
/// Entries are worked out with [postJournal]. [sync] reposts only the
/// accounts the database's triggers marked as changed (see `JournalDirty`);
/// [rebuild] reposts every account, for the upgrade and for repair. Either
/// way an entry whose source changed (a recategorise, a move, an own
/// transfer matched or unmatched) or is gone gets a reversal and then the
/// new entry. Nothing is edited or deleted, and running either again
/// changes nothing.
///
/// An own transfer's money out clears what the transfer lost on the way,
/// and a transfer across currencies posts an exchange entry for each side,
/// so a side's entries depend on the other side too: when one side's
/// entry changes and the other is on an account not being reposted,
/// [sync] reposts that account as well. Exchange entries cost the exchange
/// at the rates kept with the space; when those change, the accounts of
/// transfers across currencies are reposted.
class JournalRepository {
  JournalRepository(
    this._db, {
    DateTime Function()? clock,
    this._changes,
    this._fulizaRules,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Fuliza's price list, versioned; the app's own ([fulizaRules]) when
  /// null. Tests give a verified one to check how charges post (D2).
  final FulizaRules? _fulizaRules;

  /// The ledger's changes, the same updates `ledgerChangesProvider` counts.
  final Stream<void>? _changes;
  StreamSubscription<void>? _counting;
  int _generation = 0;

  /// How many changes the ledger has seen since this was first asked, so
  /// [readJournal] can share one read per change. A plain counter fed by
  /// the database rather than provider state: touching
  /// `ledgerChangesProvider` (or a provider that depends on the ledger)
  /// part-way through a provider would rebuild one that is only read, not
  /// listened to, mid-computation, and it would then wait for good.
  int get generation {
    _counting ??= _changes?.listen((_) => _generation++);
    return _generation;
  }

  /// Stops counting changes.
  void dispose() => _counting?.cancel();

  /// The records of [accountIds], or of every account, read as balances
  /// read them but in their accounts' own currencies, and the other sides
  /// of their own transfers where those are on another account, by id.
  ///
  /// A transaction in another currency than its account, such as a card
  /// payment abroad, reads as what it moved the account by: at the rate the
  /// bank took for it (the rate the person got) or else [converter]'s rates
  /// of its day, and is in `moved` as it moved, by id (see [postJournal]).
  /// Without a rate it keeps its own currency and posts alone.
  Future<
    ({
      List<AccountOpening> accounts,
      List<LedgerEntry> history,
      Map<int, BookCategory> categories,
      Map<int, LedgerEntry> partners,
      Map<int, LedgerEntry> moved,
    })
  >
  _records(Set<int>? accountIds, CurrencyConverter converter) async {
    final transactions = DriftTransactionsRepository(
      _db,
      converter: converter,
      inAccountCurrency: true,
    );
    final history = [
      ...await transactions.ledgerEntries(
        from: DateTime.utc(1970),
        to: DateTime.utc(9999),
        accountIds: accountIds,
      ),
      // What switched payments left where their account lives: they move
      // the account and Held for that space (decision 0027).
      ...await BalanceRecordsReader(_db).ledgerEntries(accountIds: accountIds),
    ];
    final partners = <int, LedgerEntry>{};
    if (accountIds != null) {
      final here = {for (final e in history) e.id};
      final away = [
        for (final e in history)
          if (e.transferPairId case final id? when !here.contains(id)) id,
      ];
      // A few at a time, well inside SQLite's limit on variables.
      for (var i = 0; i < away.length; i += 500) {
        final ids = away.sublist(i, min(i + 500, away.length)).toSet();
        for (final e in await transactions.ledgerEntries(
          from: DateTime.utc(1970),
          to: DateTime.utc(9999),
          ids: ids,
        )) {
          partners[e.id] = e;
        }
      }
    }
    final abroad = [
      for (final e in history)
        if (e.originalCurrency != null) e.id,
    ];
    final moved = <int, LedgerEntry>{};
    for (var i = 0; i < abroad.length; i += 500) {
      for (final e in await DriftTransactionsRepository(_db).ledgerEntries(
        from: DateTime.utc(1970),
        to: DateTime.utc(9999),
        ids: abroad.sublist(i, min(i + 500, abroad.length)).toSet(),
      )) {
        moved[e.id] = e;
      }
    }
    return (
      accounts: [
        for (final a in await DriftAccountsRepository(
          _db,
        ).openings(betweenSpaces: true))
          if (accountIds == null || accountIds.contains(a.id)) a,
      ],
      history: await _withParts(history),
      categories: {
        for (final c in await _db.select(_db.categories).get())
          c.id: (key: c.key, type: c.type),
      },
      partners: partners,
      moved: {for (final e in await _withParts(moved.values.toList())) e.id: e},
    );
  }

  /// [entries] with each split payment carrying its parts, so the journal
  /// posts one line per part.
  Future<List<LedgerEntry>> _withParts(List<LedgerEntry> entries) async {
    final ids = {
      for (final e in entries)
        if (!e.isBalanceRecord) e.id,
    };
    if (ids.isEmpty) return entries;
    final parts = <int, List<TransactionPart>>{};
    final list = ids.toList();
    for (var i = 0; i < list.length; i += 500) {
      parts.addAll(
        await SplitRepository(_db)
            .partsOf(list.sublist(i, min(i + 500, list.length)).toSet()),
      );
    }
    if (parts.isEmpty) return entries;
    final split = <int, List<LedgerEntry>>{};
    for (final p in await withSplitParts(_db, entries, parts: parts)) {
      if (p.isSplitPart) (split[p.id] ??= []).add(p);
    }
    return [
      for (final e in entries)
        if (split[e.id] case final ps? when !e.isBalanceRecord)
          e.withSplitParts(ps)
        else
          e,
    ];
  }

  /// Reposts the accounts marked as changed since the last sync, and the
  /// accounts of own transfers across currencies and of transactions in
  /// another currency than their account when the rates they were posted
  /// at changed.
  ///
  /// Reading the journal ([entries], [balances], [read]) syncs first, and
  /// that is the one write a read may make, by design (doc 20, DB-17): the
  /// journal is a cache derived from the records, rebuildable at any time
  /// ([rebuild]), and a sync only brings it up to date with them. It
  /// never changes a record, a balance the person set or anything they
  /// decided. Every other job that writes runs in `LedgerJobs`, never
  /// while a screen reads.
  Future<JournalSync> sync() => _db.transaction(() async {
    await _markExchangesIfRatesChanged();
    await _markGuessesIfChanged();
    final consulting = await _consultingChanged();
    final dirty = {
      for (final d in await _db.select(_db.journalDirty).get()) d.accountId,
    };
    var done = JournalSync.none;
    if (dirty.isNotEmpty) {
      done = await _repost(dirty.contains(_rebuildAll) ? null : dirty);
      await (_db.delete(
        _db.journalDirty,
      )..where((d) => d.accountId.isIn(dirty))).go();
      done = done + await _postBorrowedBefore();
    }
    if (consulting) done = done + await _postConsulting();
    final adjusted = await _adjustmentsChanged();
    if (adjusted) {
      done = done + await _postAdjustments();
      // Which loans open on their own follows the debts and their links
      // (D14), which the adjustments are read from.
      if (dirty.isEmpty) done = done + await _postBorrowedBefore();
    }
    if (dirty.isNotEmpty || adjusted) await _keepDebtItems();
    return done;
  });

  /// Each debt's open items against its stated balances, from the journal
  /// as just posted (D2): derived, as the journal is.
  Future<void> _keepDebtItems() async {
    final ledgers = await readLoanSubLedgers(_db, sync: false);
    if (ledgers != null) await keepDebtItems(_db, ledgers);
  }

  /// Reposts every account, and reverses entries that belong to none.
  Future<JournalSync> rebuild() => _db.transaction(() async {
    await _markExchangesIfRatesChanged();
    await _markGuessesIfChanged();
    await _consultingChanged();
    final done = await _repost(null);
    await _db.delete(_db.journalDirty).go();
    await _adjustmentsChanged();
    final out =
        done +
        await _postBorrowedBefore() +
        await _postConsulting() +
        await _postAdjustments();
    await _keepDebtItems();
    return out;
  });

  /// The fingerprint of what the adjustment entries are read from, as last
  /// posted in this repository.
  String? _seenAdjustments;

  /// Whether the records behind the adjustment entries changed since they
  /// were last posted here.
  Future<bool> _adjustmentsChanged() async {
    final signature = await BooksAdjustmentsJournal(_db).signature();
    if (signature == _seenAdjustments) return false;
    _seenAdjustments = signature;
    return true;
  }

  /// Posts the credit sales, credit purchases, stock, withheld tax and
  /// interest adjustments once each, by identity (see [_postKeyed]).
  Future<JournalSync> _postAdjustments() async =>
      _postKeyed(adjustmentSources, [
        for (final e in await BooksAdjustmentsJournal(_db).wanted())
          (e, List<int?>.filled(e.lines.length, null), null),
      ]);

  /// Posts the Borrowed owed from before the records (audit D16), one
  /// entry per currency ([borrowedBeforeRecords]), from the live entries
  /// that open an account or touch Borrowed, across every account: posting
  /// one account at a time cannot see a loan that came into another.
  Future<JournalSync> _postBorrowedBefore() async {
    final read = [
      for (final (row, lines) in await _withPostings(
        "$_liveOnly AND (j.source_kind = 'opening' OR j.id IN "
        '(SELECT entry_id FROM postings WHERE account = ?))',
        [Variable(BookAccount.borrowed.key)],
      ))
        if (lines.isNotEmpty)
          JournalEntry(
            source: row.sourceKind,
            sourceId: row.sourceId,
            at: _logicalAt(row),
            currency: lines.first.currency,
            accountId: row.accountId,
            memo: row.memo,
            lines: [
              for (final p in lines)
                if (BookAccount.parse(p.account) case final account?)
                  JournalLine(account, p.amountMinor),
            ],
          ),
    ];
    // A loan with a sub-ledger opens on its own (D14): its transactions
    // are left out of Borrowed before the records.
    final onLoans = await subLedgerTransactions(_db);
    return _postKeyed(
      {JournalSource.borrowedBefore},
      [
        for (final e in borrowedBeforeRecords(read, onLoans: onLoans))
          (e, List<int?>.filled(e.lines.length, null), null),
      ],
    );
  }

  /// The consulting rows' fingerprint as last posted, in this repository.
  String? _seenConsulting;

  /// Transactions whose income linked receipts replace, as last posted:
  /// what [_repostOnce] applies (doc 18 §7.3).
  Map<int, (int, String)> _linked = const {};

  static const _linkedPostedKey = 'journal.consultingLinked';

  /// The rule the linked receipts were posted by: 2 takes the allocated
  /// part off whatever the receipt's category posted against, not its
  /// income only (DB-4). A change reposts each linked receipt once, by
  /// reversal and a new entry; nothing is deleted.
  static const _linkedRule = 2;

  /// Whether consulting billing changed since it was last posted here.
  /// Marks the accounts of transactions whose linked receipts changed, so
  /// their income is replaced, or given back, once.
  Future<bool> _consultingChanged() async {
    final books = ConsultingJournal(_db);
    final signature = await books.signature();
    if (signature == _seenConsulting) return false;
    final eligible = await books.eligible();
    final linked = eligible ? await books.linked() : <int, (int, String)>{};
    final settings = DriftAppSettingsRepository(_db);
    final before = <int, String>{
      for (final MapEntry(:key, :value)
          in ((await settings.readJson(_linkedPostedKey)) ?? const {}).entries)
        int.parse(key): '$value',
    };
    final now = <int, String>{
      for (final MapEntry(:key, value: (m, c)) in linked.entries)
        key: '$m $c $_linkedRule',
    };
    final changed = {
      for (final id in {...before.keys, ...now.keys})
        if (before[id] != now[id]) id,
    };
    if (changed.isNotEmpty) {
      final t = _db.transactions;
      final accounts =
          await (_db.selectOnly(t, distinct: true)
                ..addColumns([t.accountId])
                ..where(t.id.isIn(changed)))
              .map((row) => row.read(t.accountId)!)
              .get();
      for (final id in accounts) {
        await _db
            .into(_db.journalDirty)
            .insertOnConflictUpdate(
              JournalDirtyCompanion(accountId: Value(id)),
            );
      }
      await settings.writeJson(_linkedPostedKey, {
        for (final MapEntry(:key, :value) in now.entries) '$key': value,
      });
    }
    _linked = linked;
    _seenConsulting = signature;
    return true;
  }

  /// Posts the consulting Books (doc 18) once each: an entry whose
  /// identity and shape are already live is kept; one that changed is
  /// reversed and posted again, dated as its event; one no longer wanted
  /// is reversed. Nothing is deleted.
  Future<JournalSync> _postConsulting() async {
    final books = ConsultingJournal(_db);
    final wanted = await books.eligible()
        ? await books.wanted()
        : const <ConsultingJournalEntry>[];
    return _postKeyed(
      {JournalSource.consulting},
      [for (final w in wanted) (w.entry, w.rates, w.functionals)],
    );
  }

  /// Posts [wanted] (each entry with its lines' own rates), keyed by memo
  /// (the entry's identity), against the live entries of [sources]: an
  /// entry whose identity and shape are already live is kept; one that
  /// changed is reversed and posted again, dated as its event (forward
  /// when its month is closed); one no longer wanted is reversed. Nothing
  /// is deleted.
  Future<JournalSync> _postKeyed(
    Set<JournalSource> sources,
    List<(JournalEntry, List<int?>, List<int?>?)> wanted,
  ) async {
    final live = <String, List<_Stored>>{};
    for (final s in await _liveKeyed(sources)) {
      (live[s.row.memo ?? ''] ??= []).add(s);
    }
    var posted = 0;
    var reversed = 0;
    final now = _clock();
    final writes = _JournalWrites(await _closedPeriods(), now);
    // The memo is the entry's identity (it names the currency), and the
    // journal refuses a second live entry with it (v82 guard): the same
    // entry wanted twice is posted once.
    final handled = <String?, String>{};
    // The functional values are not part of the shape: entries posted
    // before version 106 have none and are not posted again for it (FX-3).
    for (final (e, rates, functionals) in wanted) {
      final shape = _ratedShape(e.at, e.memo, [
        for (final (i, l) in e.lines.indexed)
          (l.account.key, l.amountMinor, e.currency, rates[i]),
      ]);
      if (handled[e.memo] == shape) continue;
      handled[e.memo] = shape;
      final stored = live.remove(e.memo) ?? const [];
      var kept = false;
      for (final s in stored) {
        if (!kept && s.shape == shape) {
          kept = true;
        } else {
          writes.reverse(s, now);
          reversed++;
        }
      }
      if (kept) continue;
      writes.postRated(e, rates, now, functionals: functionals);
      posted++;
    }
    for (final gone in live.values.expand((s) => s)) {
      writes.reverse(gone, now);
      reversed++;
    }
    await writes.flush(_db);
    return JournalSync(posted: posted, reversed: reversed);
  }

  /// Live entries of [sources], each shaped with its postings' own rates.
  Future<List<_Stored>> _liveKeyed(Set<JournalSource> sources) async => [
    for (final (row, lines) in await _withPostings(
      '$_liveOnly AND j.source_kind IN '
      "(${[for (final s in sources) "'${s.name}'"].join(', ')})",
    ))
      _Stored(
        row,
        lines,
        _ratedShape(_logicalAt(row), row.memo, [
          for (final p in lines)
            (p.account, p.amountMinor, p.currency, p.rateMicros),
        ]),
      ),
  ];

  /// What the rates the exchange entries use were last posted at (see
  /// [CurrencyService.storedRatesSignature]), as this repository last
  /// saw it.
  String? _seenRates;

  static const _ratesPostedKey = 'journal.exchangeRates';

  /// What the rates are read for when posting, kept with the rates they
  /// were posted at: version 2 also moves an account by what a payment in
  /// another currency took from it, so the accounts of such payments are
  /// posted again once after the update.
  static const _ratesUse = 2;

  static const _guessesPostedKey = 'journal.unconfirmedGuesses';

  /// Marks for reposting the accounts of every transaction that became, or
  /// stopped being, a side of an unconfirmed guess from before pairs kept
  /// their proof ([unconfirmedGuessIds], audit C1) since it was last
  /// posted. Such a pair posts as two ordinary transactions until the
  /// person says Yes; an answer for one sender can settle other pairs
  /// without touching their rows, so the set itself is compared. The first
  /// sync after the update reposts every guess once.
  Future<void> _markGuessesIfChanged() async {
    final now = await unconfirmedGuessIds(_db);
    final seen = _seenGuesses;
    if (seen != null && seen.length == now.length && seen.containsAll(now)) {
      return;
    }
    final settings = DriftAppSettingsRepository(_db);
    final before = {
      for (final id
          in ((await settings.readJson(_guessesPostedKey))?['ids'] as List?) ??
              const [])
        if (id is int) id,
    };
    final changed = {
      ...now.difference(before),
      ...before.difference(now),
    }.toList();
    if (changed.isEmpty) {
      _seenGuesses = now;
      return;
    }
    for (var i = 0; i < changed.length; i += 500) {
      final chunk = changed.sublist(i, min(i + 500, changed.length));
      final accounts =
          await (_db.selectOnly(_db.transactions, distinct: true)
                ..addColumns([_db.transactions.accountId])
                ..where(_db.transactions.id.isIn(chunk)))
              .map((row) => row.read(_db.transactions.accountId)!)
              .get();
      for (final id in accounts) {
        await _db
            .into(_db.journalDirty)
            .insertOnConflictUpdate(
              JournalDirtyCompanion(accountId: Value(id)),
            );
      }
    }
    await settings.writeJson(_guessesPostedKey, {
      'ids': (now.toList()..sort()),
    });
    _seenGuesses = now;
  }

  /// The guessed pairs last posted from this repository, so an unchanged
  /// set is not read from the settings again.
  Set<int>? _seenGuesses;

  /// Marks the accounts of own transfers across currencies, and of
  /// transactions in another currency than their account, for reposting
  /// when the rates have changed since they were posted: a day's rate kept
  /// later, or a rate the person set, changes what an exchange cost and
  /// what a card payment abroad took from its account.
  Future<void> _markExchangesIfRatesChanged() async {
    final signature = await CurrencyService.storedRatesSignature(_db);
    if (signature == _seenRates) return;
    final settings = DriftAppSettingsRepository(_db);
    final posted = await settings.readJson(_ratesPostedKey);
    if (posted?['signature'] != signature || posted?['use'] != _ratesUse) {
      final accounts = await _db
          .customSelect(
            'SELECT DISTINCT t.account_id AS id FROM transactions t '
            'INNER JOIN transactions p ON p.id = t.transfer_pair_id '
            'WHERE p.currency <> t.currency '
            'UNION SELECT t.account_id AS id FROM transactions t '
            'INNER JOIN accounts a ON a.id = t.account_id '
            'WHERE t.currency <> a.currency',
            readsFrom: {_db.transactions, _db.accounts},
          )
          .map((row) => row.read<int>('id'))
          .get();
      for (final id in accounts) {
        await _db
            .into(_db.journalDirty)
            .insertOnConflictUpdate(
              JournalDirtyCompanion(accountId: Value(id)),
            );
      }
      await settings.writeJson(_ratesPostedKey, {
        'signature': signature,
        'use': _ratesUse,
      });
    }
    _seenRates = signature;
  }

  /// Reposts [accountIds], or everything, and then the accounts of the
  /// other sides of own transfers whose entry changed.
  Future<JournalSync> _repost(Set<int>? accountIds) async {
    var posted = 0;
    var reversed = 0;
    final done = {...?accountIds};
    var next = accountIds;
    while (true) {
      final (sync, others) = await _repostOnce(next);
      posted += sync.posted;
      reversed += sync.reversed;
      if (next == null) break;
      next = others.difference(done);
      if (next.isEmpty) break;
      done.addAll(next);
    }
    return JournalSync(posted: posted, reversed: reversed);
  }

  /// Reposts [accountIds], or everything. Also says which other accounts
  /// hold the other sides of own transfers whose entry changed.
  Future<(JournalSync, Set<int>)> _repostOnce(Set<int>? accountIds) async {
    final converter = await CurrencyService.storedConverter(_db);
    final r = await _records(accountIds, converter);
    final byId = {for (final e in r.history) e.id: e};
    // Day rates are read only for a transfer across currencies.
    final acrossCurrencies = r.history.any(
      (e) => switch (e.transferPairId) {
        final id? => switch (byId[id] ?? r.partners[id]) {
          final other? => other.currency != e.currency,
          null => false,
        },
        null => false,
      },
    );
    final wanted =
        postJournal(
          accounts: r.accounts,
          history: r.history,
          categories: r.categories,
          partners: r.partners,
          moved: r.moved,
          rateOn: acrossCurrencies ? dayRatesOf(converter) : null,
          borrowedBefore: false,
          fulizaRules: _fulizaRules,
        ).map((e) {
          // A receipt linked to a consulting invoice settles the receivable;
          // its own income is replaced, never counted again (doc 18 §7.3).
          if (e.source != JournalSource.transaction) return e;
          return switch (_linked[e.sourceId]) {
            (final minor, final currency) when currency == e.currency =>
              replaceLinkedIncome(e, minor),
            _ => e,
          };
        }).toList();
    final rates = {
      for (final t in await (_db.select(
        _db.transactions,
      )..where((t) => t.fxRateMicros.isNotNull())).get())
        t.id: t.fxRateMicros!,
    };
    // An exchange entry converts as its side's transaction does.
    int? rateOf(JournalEntry e) =>
        e.source == JournalSource.transaction ||
            e.source == JournalSource.exchange
        ? rates[e.sourceId]
        : null;

    // A transaction's daily Fuliza charges are one entry a day: the day
    // (its memo) tells them apart.
    (JournalSource, int, String?) keyOf(
      JournalSource source,
      int id,
      String? memo,
    ) => (source, id, source == JournalSource.fulizaCharge ? memo : null);
    final byKey = <(JournalSource, int, String?), List<_Stored>>{};
    for (final s in await _live(accountIds)) {
      // Consulting, adjustment and Borrowed-before entries are posted
      // apart ([_postKeyed]).
      if (s.row.sourceKind == JournalSource.consulting ||
          s.row.sourceKind == JournalSource.borrowedBefore ||
          adjustmentSources.contains(s.row.sourceKind)) {
        continue;
      }
      (byKey[keyOf(s.row.sourceKind, s.row.sourceId, s.row.memo)] ??= []).add(
        s,
      );
    }
    var posted = 0;
    var reversed = 0;
    // Transactions whose entries were posted or reversed.
    final changed = <int>{};
    final now = _clock();
    final writes = _JournalWrites(await _closedPeriods(), now);
    for (final e in wanted) {
      final shape = _shape(e.at, e.memo, e.accountId, [
        for (final l in e.lines) (l.account.key, l.amountMinor, e.currency),
      ], rateOf(e));
      final stored =
          byKey.remove(keyOf(e.source, e.sourceId, e.memo)) ?? const [];
      var kept = false;
      for (final s in stored) {
        if (!kept && s.shape == shape) {
          kept = true;
        } else {
          writes.reverse(s, now);
          reversed++;
          if (e.source == JournalSource.transaction) changed.add(e.sourceId);
        }
      }
      if (kept) continue;
      writes.post(e, rateOf(e), now);
      posted++;
      if (e.source == JournalSource.transaction) changed.add(e.sourceId);
    }
    for (final gone in byKey.values.expand((s) => s)) {
      writes.reverse(gone, now);
      reversed++;
    }
    await writes.flush(_db);
    final here = {for (final e in r.history) e.id};
    final away = [
      for (final e in r.history)
        if (changed.contains(e.id))
          if (e.transferPairId case final id? when !here.contains(id)) id,
    ];
    final others = <int>{};
    for (var i = 0; accountIds != null && i < away.length; i += 500) {
      final ids = away.sublist(i, min(i + 500, away.length));
      final t = _db.transactions;
      others.addAll(
        await (_db.selectOnly(t, distinct: true)
              ..addColumns([t.accountId])
              ..where(t.id.isIn(ids)))
            .map((row) => row.read(t.accountId)!)
            .get(),
      );
    }
    return (JournalSync(posted: posted, reversed: reversed), others);
  }

  /// The months closed (doc 15 §A.2.2): their entries are never written
  /// into; changes post forward.
  Future<ClosedPeriods> _closedPeriods() async => ClosedPeriods({
    for (final c in await (_db.select(
      _db.periodCloses,
    )..where((c) => c.reopenedAt.isNull())).get())
      c.period,
  });

  /// What the journal says now, from [all] its entries: those neither
  /// reversed nor reversals, except that a reversal posted forward out of
  /// a closed month keeps the entry it reverses, so the closed month still
  /// reads as it was closed and the change lands where it was posted.
  static List<(JournalEntryRow, List<Posting>)> _currentOf(
    List<(JournalEntryRow, List<Posting>)> all,
  ) {
    final at = {for (final (row, _) in all) row.id: row.occurredAt};
    final reversedAt = <int, DateTime>{
      for (final (row, _) in all) ?row.reverses: row.occurredAt,
    };
    return [
      for (final e in all)
        if (switch (e.$1) {
          JournalEntryRow(reverses: final id?) =>
            at[id] != null && !at[id]!.isAtSameMomentAs(e.$1.occurredAt),
          final row => switch (reversedAt[row.id]) {
            null => true,
            final r => !r.isAtSameMomentAs(row.occurredAt),
          },
        })
          e,
    ];
  }

  /// Entries (`j`) that are neither reversed nor reversals.
  static const _liveOnly =
      'j.reverses IS NULL AND j.id NOT IN '
      '(SELECT reverses FROM journal_entries WHERE reverses IS NOT NULL)';

  /// Entries that are neither reversed nor reversals, with their postings:
  /// those of [accountIds], or all of them.
  Future<List<_Stored>> _live(Set<int>? accountIds) async {
    final ids = accountIds?.toList();
    final rows = await _withPostings(
      '$_liveOnly'
      '${ids == null ? '' : ' AND j.account_id IN (${List.filled(ids.length, '?').join(', ')})'}',
      [for (final id in ids ?? const <int>[]) Variable(id)],
    );
    return [
      for (final (row, lines) in rows)
        _Stored(
          row,
          lines,
          _shape(_logicalAt(row), row.memo, row.accountId, [
            for (final p in lines) (p.account, p.amountMinor, p.currency),
          ], lines.firstOrNull?.rateMicros),
        ),
    ];
  }

  /// The journal entries matching [where] (on `j`, the entries table) with
  /// their postings, in the order they were posted.
  ///
  /// One query read column by column: the typed join drift builds reads
  /// every column of both tables through a map per row, which took most of
  /// a journal read.
  Future<List<(JournalEntryRow, List<Posting>)>> _withPostings(
    String? where, [
    List<Variable<Object>> variables = const [],
  ]) async {
    final j = _db.journalEntries;
    final p = _db.postings;
    final types = _db.typeMapping;
    final rows = await _db
        .customSelect(
          'SELECT j.id, j.occurred_at, j.source_kind, j.source_id, j.memo, '
          'j.reason, j.reverses, j.recorded_at, j.account_id, p.id AS posting_id, '
          'p.account, p.amount_minor, p.currency, p.rate_micros, '
          'p.functional_minor '
          'FROM journal_entries j LEFT JOIN postings p ON p.entry_id = j.id'
          '${where == null ? '' : ' WHERE $where'} ORDER BY j.id, p.id',
          variables: variables,
          readsFrom: {j, p},
        )
        .get();
    final out = <(JournalEntryRow, List<Posting>)>[];
    final sources = <String, JournalSource>{};
    for (final row in rows) {
      final data = row.data;
      final id = data['id']! as int;
      if (out.isEmpty || out.last.$1.id != id) {
        final kind = data['source_kind']! as String;
        out.add((
          JournalEntryRow(
            id: id,
            occurredAt: types.read(DriftSqlType.dateTime, data['occurred_at'])!,
            sourceKind: sources[kind] ??= $JournalEntriesTable
                .$convertersourceKind
                .fromSql(kind),
            sourceId: data['source_id']! as int,
            memo: data['memo'] as String?,
            reason: data['reason'] as String?,
            reverses: data['reverses'] as int?,
            recordedAt: types.read(DriftSqlType.dateTime, data['recorded_at'])!,
            accountId: data['account_id'] as int?,
          ),
          [],
        ));
      }
      final postingId = data['posting_id'] as int?;
      if (postingId == null) continue;
      out.last.$2.add(
        Posting(
          id: postingId,
          entryId: id,
          account: data['account']! as String,
          amountMinor: data['amount_minor']! as int,
          currency: data['currency']! as String,
          rateMicros: data['rate_micros'] as int?,
          functionalMinor: data['functional_minor'] as int?,
        ),
      );
    }
    return out;
  }

  /// Every stored entry, reversals and the entries they cancel included (so
  /// they net out), after a [sync]. With [converter], postings in another
  /// currency count in its base, at the rate the person got for their
  /// transaction or else the rates of the day, as transactions do; without
  /// a rate they keep their own currency.
  ///
  /// What an account holds or owes in another currency than the base is
  /// worth what it holds, each amount at the rates of the day it came in,
  /// so later moves of the rate do not change it; what leaves takes the
  /// oldest money first. Summing every posting at the rate of its own day
  /// instead, money that came in at one rate and left at another would
  /// leave a balance the account does not hold. Entries made here, never
  /// stored, keep it so ([_revalued]), against Currency exchange.
  ///
  /// With [live], only what the journal says now: entries that are neither
  /// reversed nor reversals, which add up to the same balances. The books
  /// read it, so each source has one entry.
  Future<List<JournalEntry>> entries({
    CurrencyConverter? converter,
    bool live = false,
  }) async {
    await sync();
    final all = await _withPostings(null);
    return _entriesOf(
      live ? _currentOf(all) : all,
      converter: converter,
      rated: await _rated(converter),
    );
  }

  /// The entries of [source] for [ids], live as the books hold them
  /// ([_currentOf]), each in its own currency: what the tax figures count
  /// at a statutory rate rather than the day's (Phase 1, FX-5). Reads what
  /// is posted; does not sync.
  Future<List<JournalEntry>> ownCurrencyEntriesOf(
    JournalSource source,
    Set<int> ids,
  ) async {
    if (ids.isEmpty) return const [];
    final list = ids.toList()..sort();
    final rows = await _withPostings(
      'j.source_kind = ? AND j.source_id IN '
      '(${List.filled(list.length, '?').join(', ')})',
      [
        Variable.withString(source.name),
        for (final id in list) Variable.withInt(id),
      ],
    );
    return _entriesOf(_currentOf(rows), converter: null, rated: const {});
  }

  /// The transactions with the rate the person got, by id, which an entry
  /// in another currency converts at ([entries]); none without [converter].
  Future<Map<int, TransactionRecord>> _rated(
    CurrencyConverter? converter,
  ) async => converter == null
      ? const <int, TransactionRecord>{}
      : {
          for (final t in await (_db.select(
            _db.transactions,
          )..where((t) => t.fxRateMicros.isNotNull())).get())
            t.id: t,
        };

  /// [rows] as [entries] reads them.
  List<JournalEntry> _entriesOf(
    List<(JournalEntryRow, List<Posting>)> rows, {
    required CurrencyConverter? converter,
    required Map<int, TransactionRecord> rated,
  }) {
    final byEntry = [
      for (final (row, postings) in rows)
        if (postings.isNotEmpty) (row, postings),
    ];
    final got = rated;
    final out = <JournalEntry>[];
    // Each account's own postings in another currency than the base: when,
    // the amount in that currency, and in the base.
    final held = <(BookAccount, String), List<(DateTime, int, int)>>{};
    for (final (row, postings) in byEntry) {
      // An entry's postings share one currency.
      final currency = postings.first.currency;
      // An exchange entry converts as its side's transaction does, so
      // Money in transit clears in the base as well. The rate the person
      // got is against the transaction's own currency: a card payment's
      // side in its account's currency converts at the day's rates.
      final record = switch (row.sourceKind) {
        JournalSource.transaction ||
        JournalSource.exchange ||
        JournalSource.restock => switch (got[row.sourceId]) {
          final t? when t.currency == currency => t,
          _ => null,
        },
        _ => null,
      };
      // Adjustment entries keep their own currency, as the books always
      // read them; stock bought to sell converts as its transaction does.
      final own =
          adjustmentSources.contains(row.sourceKind) &&
          row.sourceKind != JournalSource.restock;
      int? inBase(int minor) {
        if (converter == null || currency == converter.base) return minor;
        if (own) return null;
        return converter
            .convert(
              minor,
              currency,
              row.occurredAt,
              gotCurrency: record?.fxRateCurrency,
              gotRate: record?.fxRateMicros == null
                  ? null
                  : record!.fxRateMicros! / 1e6,
              gotExact: ExactRate.kept(
                micros: record?.fxRateMicros,
                numerator: record?.fxRateNum,
                denominator: record?.fxRateDen,
              ),
            )
            ?.baseMinor;
      }

      final rated = row.sourceKind == JournalSource.consulting;
      final parsed = [
        for (final l in postings)
          if (BookAccount.parse(l.account) case final account?) (account, l),
      ];
      final List<(BookAccount, int?)> converted;
      if (rated) {
        converted = [
          for (final (account, l) in parsed)
            (
              account,
              // A consulting posting keeps the functional value it was
              // posted at (doc 18 §3): never a later day's rate. Kept
              // exactly since version 106 (FX-3); older postings rebuild
              // it from their rate in millionths.
              converter != null && l.functionalMinor != null
                  ? l.functionalMinor
                  : converter != null && l.rateMicros != null
                  ? (l.amountMinor * l.rateMicros! / 1e6).round()
                  : inBase(l.amountMinor),
            ),
        ];
      } else {
        // One rate for the whole entry: the lines add up to the converted
        // total exactly (FX-4).
        final lines = convertLines([
          for (final (_, l) in parsed) l.amountMinor,
        ], inBase);
        converted = [
          for (var k = 0; k < parsed.length; k++) (parsed[k].$1, lines?[k]),
        ];
      }
      final allConverted = converted.every((c) => c.$2 != null);
      final lines = allConverted
          ? [for (final (a, m) in converted) JournalLine(a, m!)]
          : [
              for (final l in postings)
                if (BookAccount.parse(l.account) case final account?)
                  JournalLine(account, l.amountMinor),
            ];
      // Consulting lines, each at its own rate, are rounded one by one and
      // can leave a unit over: the largest line takes it, so the entry
      // still balances. Other entries already add up (FX-4).
      if (allConverted && lines.length > 1) {
        final over = lines.fold(0, (s, l) => s + l.amountMinor);
        if (over != 0) {
          var big = 0;
          for (var i = 1; i < lines.length; i++) {
            if (lines[i].amountMinor.abs() > lines[big].amountMinor.abs()) {
              big = i;
            }
          }
          lines[big] = JournalLine(
            lines[big].account,
            lines[big].amountMinor - over,
          );
        }
      }
      if (allConverted && converter != null && currency != converter.base) {
        // [lines] follow the postings whose accounts parse.
        var i = 0;
        for (final l in postings) {
          if (BookAccount.parse(l.account) == null) continue;
          final line = lines[i++];
          if (!_heldByAnAccount(line.account)) continue;
          (held[(line.account, currency)] ??= []).add((
            row.occurredAt,
            l.amountMinor,
            line.amountMinor,
          ));
        }
      }
      out.add(
        JournalEntry(
          source: row.sourceKind,
          sourceId: row.sourceId,
          at: row.occurredAt,
          currency: allConverted && converter != null
              ? converter.base
              : currency,
          accountId: row.accountId,
          memo: row.memo,
          lines: lines,
        ),
      );
    }
    if (converter != null) out.addAll(_revalued(held, converter));
    return out;
  }

  /// The journal's balances, after a [sync] (see [entries]), and what each
  /// transaction posted ([JournalBalances.partsOf]), including those that
  /// posted nothing.
  ///
  /// The whole journal, adjustment entries included (DB-16): interest a
  /// lender added, interest paid by hand, bills paid from outside the app,
  /// credit sales and purchases, stock and withheld tax are in its
  /// balances as they are in the books', and in what they posted in a
  /// period ([JournalBalances.adjustmentsIn]). No money account moves in
  /// any of them, and a transaction's own parts ([JournalBalances.partsOf])
  /// are its own entry's alone, so what pages read of the accounts and of
  /// each transaction is as before.
  Future<JournalBalances> read({CurrencyConverter? converter}) async {
    final all = await entries(converter: converter);
    return JournalBalances(all, posted: await _postedTransactions());
  }

  /// The transactions the journal has an entry for, lines or not.
  Future<Set<int>> _postedTransactions() async {
    final j = _db.journalEntries;
    final posted =
        await (_db.selectOnly(j, distinct: true)
              ..addColumns([j.sourceId])
              ..where(j.sourceKind.equalsValue(JournalSource.transaction)))
            .map((row) => row.read(j.sourceId)!)
            .get();
    return posted.toSet();
  }

  /// The journal at one moment, read once after one [sync] (doc 20 §7.3):
  /// its balances ([read]), its live entries ([entries] with `live`), as
  /// the books read them, and the gaps nobody sorted ([openItems]).
  Future<JournalSnapshot> snapshot({CurrencyConverter? converter}) async {
    await sync();
    final all = await _withPostings(null);
    final rated = await _rated(converter);
    final balances = JournalBalances(
      _entriesOf(all, converter: converter, rated: rated),
      posted: await _postedTransactions(),
    );
    final current = _currentOf(all);
    return JournalSnapshot(
      balances: balances,
      live: _entriesOf(current, converter: converter, rated: rated),
      // In each account's own currency, as [openItems] reads them.
      openItems: _openItemsOf(
        _entriesOf(
          [
            for (final r in current)
              if (r.$1.sourceKind == JournalSource.balanceDifference) r,
          ],
          converter: null,
          rated: const {},
        ),
        await _ignoredGaps(),
      ),
    );
  }

  /// Each account's stored balance in each currency from entries dated
  /// before [at] (all of them without), positive in the account's normal
  /// direction. Reversals and the entries they cancel both count, so they
  /// net out. What is stored, without a [sync]: a reader that needs what
  /// was just written posted syncs first, as `closeMonth` does (DB-13).
  Future<Map<(BookAccount, String), int>> balances({DateTime? at}) async {
    final j = _db.journalEntries;
    final p = _db.postings;
    final query = _db.select(p).join([innerJoin(j, j.id.equalsExp(p.entryId))]);
    if (at != null) query.where(j.occurredAt.isSmallerThanValue(at));
    final sums = <(String, String), int>{};
    for (final row in await query.get()) {
      final posting = row.readTable(p);
      final key = (posting.account, posting.currency);
      sums[key] = (sums[key] ?? 0) + posting.amountMinor;
    }
    return {
      for (final MapEntry(key: (key, currency), :value) in sums.entries)
        if (BookAccount.parse(key) case final account?)
          (account, currency): account.debitNormal ? value : -value,
    };
  }

  /// Entries whose postings do not sum to zero in each currency. Empty
  /// unless something is wrong.
  Future<List<int>> unbalanced() async {
    final sums = <(int, String), int>{};
    for (final p in await _db.select(_db.postings).get()) {
      final key = (p.entryId, p.currency);
      sums[key] = (sums[key] ?? 0) + p.amountMinor;
    }
    return {
      for (final MapEntry(key: (id, _), :value) in sums.entries)
        if (value != 0) id,
    }.toList()..sort();
  }

  /// Each gap a reported balance left in Not yet sorted, as its own item
  /// (audit B1): never netted with another, and none for a gap the person
  /// confirmed as a correction (Balance corrections takes it) or chose to
  /// ignore (an answer kept for the item as written off, B13). In date
  /// order.
  Future<List<OpenGapItem>> openItems() async =>
      _openItemsOf(await entries(live: true), await _ignoredGaps());

  /// The checkpoints whose gap the person chose to ignore.
  Future<Set<int>> _ignoredGaps() async => {
    for (final e in await _db.select(_db.reconciliationExceptions).get())
      if (e.status == 'written_off' && e.checkpointId != null) e.checkpointId!,
  };

  /// [openItems] of the [live] entries, but those [ignored].
  static List<OpenGapItem> _openItemsOf(
    List<JournalEntry> live,
    Set<int> ignored,
  ) {
    final out = <OpenGapItem>[];
    for (final e in live) {
      if (e.source != JournalSource.balanceDifference) continue;
      final id = e.accountId;
      if (id == null || ignored.contains(e.sourceId)) continue;
      if (!e.lines.any((l) => l.account == BookAccount.notYetSorted)) continue;
      final gap = e.lines
          .where((l) => l.account == BookAccount.money(id))
          .fold(0, (sum, l) => sum + l.amountMinor);
      if (gap == 0) continue;
      out.add((
        accountId: id,
        checkpointId: e.sourceId,
        at: e.at,
        currency: e.currency,
        gapMinor: gap,
      ));
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }

  /// The accounts with open gaps ([openItems]), each with what its gaps
  /// come to. An account stays listed while it has an open gap, even when
  /// two of them come to zero together: +5,000 and -5,000 are two things
  /// to sort, not a reconciled account. Accounts whose balances all
  /// reconcile are left out.
  Future<Map<int, int>> openGaps() async {
    final out = <int, int>{};
    for (final item in await openItems()) {
      out[item.accountId] = (out[item.accountId] ?? 0) + item.gapMinor;
    }
    return out;
  }

  /// Fills in the account of entries posted before entries carried one
  /// (version 34): the money account they post to, or their transaction's.
  static Future<void> tagAccounts(AppDatabase db) async {
    await db.customStatement(
      'UPDATE journal_entries SET account_id = source_id '
      "WHERE account_id IS NULL AND source_kind = 'opening'",
    );
    await db.customStatement(
      'UPDATE journal_entries SET account_id = (SELECT CAST(substr(p.account, '
      '7) AS INTEGER) FROM postings p WHERE p.entry_id = journal_entries.id '
      "AND p.account LIKE 'money:%' LIMIT 1) WHERE account_id IS NULL",
    );
    await db.customStatement(
      'UPDATE journal_entries SET account_id = (SELECT t.account_id FROM '
      'transactions t WHERE t.id = journal_entries.source_id) '
      'WHERE account_id IS NULL',
    );
  }

  /// Rebuilds the journal from the records after an upgrade that changed
  /// it, and logs accounts whose reported balances do not reconcile. A
  /// failure leaves the journal to the next [rebuild] from the app (see
  /// [JournalKeeper]): the space still opens.
  static Future<void> backfill(AppDatabase db) async {
    try {
      final journal = JournalRepository(db);
      await journal.rebuild();
      final open = await journal.openGaps();
      if (open.isNotEmpty && kDebugMode) {
        debugPrint('Journal accounts with balances that do not add up: $open');
      }
      // Entries stored before posting refused unbalanced ones: kept, and
      // left out of the books as before, but flagged.
      final unbalanced = await journal.unbalanced();
      if (unbalanced.isNotEmpty && kDebugMode) {
        debugPrint('Journal entries that do not balance: $unbalanced');
      }
    } on Object catch (error) {
      if (kDebugMode) debugPrint('Building the journal failed: $error');
      await markForRebuild(db);
    }
  }

  /// Marks [db]'s whole journal to be posted again from the records at the
  /// next [sync]. Clearing a space's data removes its journal with its
  /// records; this starts it again from the accounts the space keeps.
  static Future<void> markForRebuild(AppDatabase db) => db
      .into(db.journalDirty)
      .insertOnConflictUpdate(
        const JournalDirtyCompanion(accountId: Value(_rebuildAll)),
      );

  /// Marks the whole journal for a rebuild, when an account id cannot.
  static const _rebuildAll = -1;
}

/// Adds the triggers that mark accounts for [JournalRepository.sync]: any
/// change to an account's transactions or to the account, and any change
/// to a payee or category, which can change what its transactions mean.
/// Safe to run again.
Future<void> createJournalTriggers(AppDatabase db) async {
  // Each mark skips accounts already marked rather than relying on a
  // conflict clause: in a trigger, the conflict handling of the statement
  // that fired it wins, so OR IGNORE would not hold under an upsert.
  String mark(String id) =>
      'INSERT INTO journal_dirty (account_id) SELECT $id WHERE NOT EXISTS '
      '(SELECT 1 FROM journal_dirty WHERE account_id = $id);';
  String markAll(String column, String from) =>
      'INSERT INTO journal_dirty (account_id) SELECT DISTINCT $column $from '
      'AND $column NOT IN (SELECT account_id FROM journal_dirty);';
  final everyAccount = markAll('id', 'FROM accounts WHERE 1');
  final payeeAccounts = markAll(
    'account_id',
    'FROM transactions WHERE payee_id = OLD.id',
  );
  final triggers = {
    'journal_dirty_transaction_insert':
        'AFTER INSERT ON transactions BEGIN ${mark('NEW.account_id')} END',
    'journal_dirty_transaction_update':
        'AFTER UPDATE ON transactions BEGIN ${mark('OLD.account_id')} '
        '${mark('NEW.account_id')} END',
    'journal_dirty_transaction_delete':
        'AFTER DELETE ON transactions BEGIN ${mark('OLD.account_id')} END',
    'journal_dirty_account_insert':
        'AFTER INSERT ON accounts BEGIN ${mark('NEW.id')} END',
    'journal_dirty_account_update':
        'AFTER UPDATE ON accounts BEGIN ${mark('OLD.id')} END',
    'journal_dirty_account_delete':
        'AFTER DELETE ON accounts BEGIN ${mark('OLD.id')} END',
    'journal_dirty_category_update':
        'AFTER UPDATE ON categories BEGIN $everyAccount END',
    'journal_dirty_category_delete':
        'AFTER DELETE ON categories BEGIN $everyAccount END',
    'journal_dirty_payee_update':
        'AFTER UPDATE ON payees BEGIN $payeeAccounts END',
    'journal_dirty_payee_delete':
        'AFTER DELETE ON payees BEGIN $payeeAccounts END',
  };
  // A balance record moves its account as a transaction does (decision
  // 0027). Older upgrade steps run before its table exists.
  final records = await db
      .customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' "
        "AND name = 'balance_records'",
      )
      .get();
  if (records.isNotEmpty) {
    triggers.addAll({
      'journal_dirty_balance_record_insert':
          'AFTER INSERT ON balance_records BEGIN ${mark('NEW.account_id')} END',
      'journal_dirty_balance_record_update':
          'AFTER UPDATE ON balance_records BEGIN ${mark('OLD.account_id')} '
          '${mark('NEW.account_id')} END',
      'journal_dirty_balance_record_delete':
          'AFTER DELETE ON balance_records BEGIN ${mark('OLD.account_id')} END',
    });
  }
  for (final MapEntry(key: name, value: body) in triggers.entries) {
    await db.customStatement('CREATE TRIGGER IF NOT EXISTS $name $body');
  }
}

/// The entries and postings one repost adds, written in one batch: a
/// round trip per row took most of a large sync, more so on a phone, where
/// the database runs in its own isolate. Rows go in the order they were
/// added, with the ids the database would have given them one at a time.
class _JournalWrites {
  _JournalWrites(this._closed, this._now);

  final ClosedPeriods _closed;
  final DateTime _now;
  final _rows = <(JournalEntriesCompanion, List<PostingsCompanion>)>[];

  /// Where an entry dated [at] goes (post-forward, owner policy
  /// 2026-12-14): [at] itself while its month is open; otherwise a dated
  /// correction in the open period, with a reason that names the closed
  /// month, [reference] and the original date.
  (DateTime, String?) _place(DateTime at, String reference) {
    final day = CalendarDate.local(at);
    if (!_closed.isClosed(day)) return (at, null);
    final today = CalendarDate.local(_now);
    final to = _closed.postingDay(day, today);
    return (
      to == today ? _now : to.startInstant,
      '${ClosedPeriods.correctionReason(day, reference)} '
          '[at ${at.toUtc().toIso8601String()}]',
    );
  }

  /// Adds [e], refusing it ([UnbalancedJournalEntry]) unless it balances:
  /// the whole repost rolls back rather than store half a mistake.
  void post(JournalEntry e, int? rate, DateTime now) {
    e.checkBalanced();
    _add(e, rate, now);
  }

  /// Adds [e] with each line's own rate ([rates], in line order).
  void postRated(
    JournalEntry e,
    List<int?> rates,
    DateTime now, {
    List<int?>? functionals,
  }) {
    e.checkBalanced();
    _addWith(e, rates, now, functionals: functionals);
  }

  void _add(JournalEntry e, int? rate, DateTime now) =>
      _addWith(e, List.filled(e.lines.length, rate), now);

  void _addWith(
    JournalEntry e,
    List<int?> rates,
    DateTime now, {
    List<int?>? functionals,
  }) {
    final (at, reason) = _place(e.at, '${e.source.name} ${e.sourceId}');
    _rows.add((
      JournalEntriesCompanion.insert(
        occurredAt: at,
        reason: Value(reason),
        sourceKind: e.source,
        sourceId: e.sourceId,
        memo: Value(e.memo),
        recordedAt: now,
        accountId: Value(e.accountId),
      ),
      [
        for (final (i, l) in e.lines.indexed)
          _posting(
            l.account.key,
            l.amountMinor,
            e.currency,
            rates[i],
            functionals?[i],
          ),
      ],
    ));
  }

  void reverse(_Stored s, DateTime now) {
    final (at, reason) = _place(s.row.occurredAt, 'reverses entry ${s.row.id}');
    _rows.add((
      JournalEntriesCompanion.insert(
        occurredAt: at,
        reason: Value(reason),
        sourceKind: s.row.sourceKind,
        sourceId: s.row.sourceId,
        memo: Value(s.row.memo),
        reverses: Value(s.row.id),
        recordedAt: now,
        accountId: Value(s.row.accountId),
      ),
      [
        for (final p in s.postings)
          _posting(
            p.account,
            -p.amountMinor,
            p.currency,
            p.rateMicros,
            p.functionalMinor == null ? null : -p.functionalMinor!,
          ),
      ],
    ));
  }

  static PostingsCompanion _posting(
    String account,
    int amountMinor,
    String currency,
    int? rateMicros, [
    int? functionalMinor,
  ]) => PostingsCompanion.insert(
    // Filled in by [flush], once the entry's id is known.
    entryId: 0,
    account: account,
    amountMinor: amountMinor,
    currency: currency,
    rateMicros: Value(rateMicros),
    functionalMinor: Value(functionalMinor),
  );

  /// Writes everything added, inside the caller's transaction.
  Future<void> flush(AppDatabase db) async {
    if (_rows.isEmpty) return;
    // The id AUTOINCREMENT would give next: past every id ever used.
    final next = await db
        .customSelect(
          'SELECT MAX(COALESCE((SELECT seq FROM sqlite_sequence '
          "WHERE name = 'journal_entries'), 0), "
          'COALESCE((SELECT MAX(id) FROM journal_entries), 0)) + 1 AS next',
          readsFrom: {db.journalEntries},
        )
        .map((row) => row.read<int>('next'))
        .getSingle();
    await db.batch((b) {
      for (final (i, (entry, postings)) in _rows.indexed) {
        final id = next + i;
        b.insert(db.journalEntries, entry.copyWith(id: Value(id)));
        b.insertAll(db.postings, [
          for (final p in postings) p.copyWith(entryId: Value(id)),
        ]);
      }
    });
    _rows.clear();
  }
}

/// When [row] belongs: the date a forwarded correction stands for (kept in
/// its reason), else its own date. Shapes compare by it, so an unchanged
/// entry forwarded once is not reposted again.
DateTime _logicalAt(JournalEntryRow row) =>
    journalLogicalAt(row.occurredAt, row.reason);

/// When an entry stored at [occurredAt] with [reason] happened: the date a
/// change to a closed month was first posted for (its reason ends
/// `[at <date>]`), or [occurredAt].
DateTime journalLogicalAt(DateTime occurredAt, String? reason) {
  final m = RegExp(r'\[at ([^\]]+)\]$').firstMatch(reason ?? '');
  return m == null ? occurredAt : DateTime.parse(m.group(1)!);
}

/// A stored live entry, with its postings and their shape for comparing.
class _Stored {
  _Stored(this.row, this.postings, this.shape);

  final JournalEntryRow row;
  final List<Posting> postings;
  final String shape;
}

/// Whether [account] is what one of the space's accounts holds or owes in
/// its own currency: its money, Fuliza owed on it, or money between spaces
/// kept on it (decision 0027).
bool _heldByAnAccount(BookAccount account) => switch (account.kind) {
  BookAccountKind.money ||
  BookAccountKind.fulizaOwed ||
  BookAccountKind.heldForSpace ||
  BookAccountKind.ownersAccount => true,
  _ => false,
};

/// Entries, in [converter]'s base, that keep each account in [held] worth
/// what it holds or owes in another currency at the rates that money came
/// in at: what leaves takes the oldest first, at the rate it came in at.
/// What left counts at the rate of its own day (decision 0014), so the
/// difference, what that money gained or lost in value while the account
/// held it, moves against Currency exchange and every entry still balances.
/// Without this, money that came in at one rate and left at another would
/// leave a balance the account does not hold. [held] has each account's
/// postings in its currency: when, the amount in that currency, and in the
/// base.
List<JournalEntry> _revalued(
  Map<(BookAccount, String), List<(DateTime, int, int)>> held,
  CurrencyConverter converter,
) {
  final out = <JournalEntry>[];
  for (final MapEntry(key: (account, _), value: postings) in held.entries) {
    postings.sort((a, b) => a.$1.compareTo(b.$1));
    // What it holds, oldest first: each amount in its currency and what it
    // was worth in the base when it came.
    final lots = <(int, int)>[];
    var worth = 0;
    var inBase = 0;
    var i = 0;
    while (i < postings.length) {
      // Everything that moved it at one time, netted: a reversal and the
      // entry it reverses, dated alike, cancel out.
      final at = postings[i].$1;
      var minor = 0;
      var baseMinor = 0;
      for (; i < postings.length && postings[i].$1.isAtSameMomentAs(at); i++) {
        minor += postings[i].$2;
        baseMinor += postings[i].$3;
      }
      inBase += baseMinor;
      var left = minor;
      while (left != 0 && lots.isNotEmpty && lots.first.$1.sign != left.sign) {
        final (lot, lotInBase) = lots.first;
        if (lot.abs() <= left.abs()) {
          lots.removeAt(0);
          worth -= lotInBase;
          left += lot;
        } else {
          final taken = (lotInBase * left.abs() / lot.abs()).round();
          lots[0] = (lot + left, lotInBase - taken);
          worth -= taken;
          left = 0;
        }
      }
      if (left != 0) {
        // More left than it held, or more came in: the rest at this rate.
        final rest = left == minor
            ? baseMinor
            : (baseMinor * left / minor).round();
        lots.add((left, rest));
        worth += rest;
      }
      if (worth == inBase) continue;
      out.add(
        JournalEntry(
          source: JournalSource.exchange,
          sourceId: account.id!,
          at: at,
          currency: converter.base,
          accountId: account.id,
          lines: [
            JournalLine(account, worth - inBase),
            JournalLine(BookAccount.currencyExchange, inBase - worth),
          ],
        ),
      );
      inBase = worth;
    }
  }
  return out;
}

/// A comparable form of a consulting entry: its date to the second, its
/// identity, and its postings with their own rates in a fixed order.
String _ratedShape(
  DateTime at,
  String? memo,
  List<(String, int, String, int?)> lines,
) {
  final sorted = [for (final (a, m, c, r) in lines) '$a=$m $c@${r ?? ''}']
    ..sort();
  return '${at.millisecondsSinceEpoch ~/ 1000}|${memo ?? ''}|'
      '${sorted.join(',')}';
}

/// A comparable form of an entry: its date to the second (as stored), memo,
/// account, rate and postings in a fixed order.
String _shape(
  DateTime at,
  String? memo,
  int? accountId,
  List<(String, int, String)> lines,
  int? rate,
) {
  final sorted = [for (final (a, m, c) in lines) '$a=$m $c']..sort();
  return '${at.millisecondsSinceEpoch ~/ 1000}|${memo ?? ''}|'
      '${accountId ?? ''}|${rate ?? ''}|${sorted.join(',')}';
}

/// Keeps a space database's journal posted as its records change: every
/// write to a table the journal posts from ([FinancialTables.journalTables]),
/// from anywhere in the app, runs a [JournalRepository.sync].
/// Syncs never overlap; changes during one run another after it.
class JournalKeeper {
  JournalKeeper(this._db, {JournalRepository? journal})
    : _journal = journal ?? JournalRepository(_db);

  final AppDatabase _db;
  final JournalRepository _journal;
  StreamSubscription<void>? _changes;
  Future<void>? _running;
  var _again = false;
  var _stopped = false;

  /// Starts following changes. It never opens the database itself, which
  /// must wait for app lock: the first change after it opens syncs what
  /// changed, including what was written while no keeper followed, such as
  /// from another space's screens.
  void start() {
    // What the journal posts from, as the one list of money tables names
    // it ([FinancialTables.journalUpdates]): the consulting and adjustment
    // entries' tables, the rates and the currency setting too, so balances
    // and month closes read stored postings that are up to date.
    _changes ??= FinancialTables.journalUpdates(_db).listen((_) => poke());
  }

  /// Syncs now, or once more after the sync under way.
  void poke() {
    if (_stopped) return;
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      try {
        await _journal.sync();
      } on Object catch (error) {
        // Best effort: reading the journal syncs again.
        if (kDebugMode) debugPrint('Posting the journal failed: $error');
      }
    } while (_again && !_stopped);
  }

  /// Completes once no sync is running or due.
  Future<void> get idle async {
    while (_running != null) {
      await _running;
    }
  }

  /// Stops following changes and waits for a sync under way.
  Future<void> stop() async {
    _stopped = true;
    await _changes?.cancel();
    _changes = null;
    await idle;
  }
}

final journalRepositoryProvider = Provider<JournalRepository>((ref) {
  final repository = JournalRepository(
    ref.watch(appDatabaseProvider),
    // From the database, not from a provider: see [generation].
    changes: ledgerTableUpdates(ref.watch(appDatabaseProvider)),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

/// The open space's journal balances at one ledger generation (how many
/// changes the ledger has seen), read through one repository (which holds
/// the space's database) with one currency converter. Every provider that
/// reads the journal at that generation shares this one read.
///
/// The repository is part of the key because each space's generation
/// starts at zero: keyed by generation and converter alone, a space opened
/// after another was handed that space's balances once their counts met.
///
/// It depends on nothing that changes: a change to the ledger or to the
/// rates makes a new key rather than invalidating this one while its readers
/// are still computing. The newest key is kept alive, so a reader that is
/// only read (not listened to) still gets its value; older keys are let go
/// once the next one is read and nothing watches them. A key of another
/// repository (another space) is always the newest.
final journalAtGenerationProvider = FutureProvider.autoDispose
    .family<JournalBalances, (int, CurrencyConverter, JournalRepository)>(
      (ref, key) async =>
          (await ref.watch(journalSnapshotAtGenerationProvider(key).future))
              .balances,
    );

/// The open space's journal at one ledger generation, read once
/// ([JournalRepository.snapshot]): the balances [journalAtGenerationProvider]
/// gives, the live entries the books read and the gaps nobody sorted, so
/// every money figure at that generation comes from this one read (doc 20
/// §7.3). Kept alive as [journalAtGenerationProvider] describes.
final journalSnapshotAtGenerationProvider = FutureProvider.autoDispose
    .family<JournalSnapshot, (int, CurrencyConverter, JournalRepository)>((
      ref,
      key,
    ) {
      final (generation, converter, journal) = key;
      final latest = ref.read(_latestJournalProvider);
      final link = ref.keepAlive();
      final newest = latest.generation;
      if (newest == null ||
          !identical(latest.journal, journal) ||
          generation >= newest) {
        final older = latest.link;
        latest
          ..link = link
          ..generation = generation
          ..journal = journal;
        older?.close();
      } else {
        link.close();
      }
      return journal.snapshot(converter: converter);
    });

/// The newest journal generation read, kept alive until the next.
class _LatestJournal {
  KeepAliveLink? link;
  int? generation;
  JournalRepository? journal;
}

final _latestJournalProvider = Provider<_LatestJournal>(
  (ref) => _LatestJournal(),
);

/// The open space's balances, read from its journal once per change to the
/// ledger and shared by every provider that calls this. Providers that call
/// it watch `ledgerChangesProvider` themselves, so they follow every change.
///
/// Fuliza owed reads as nothing on the screens and in On hand while the
/// space does not show Fuliza (see [FulizaTracking]). Net worth counts it
/// while a recent Fuliza message is stored, even with "Track Fuliza" off
/// (D12); with none, Fuliza is not tracked in any way. The postings are
/// the same either way.
Future<JournalBalances> readJournal(Ref ref) => _readJournal(ref.watch);

/// As [readJournal], for a job that runs outside any provider's build
/// (`LedgerJobs`): it reads the same balances and follows nothing.
Future<JournalBalances> readJournalNow(ProviderReader read) =>
    _readJournal(read);

Future<JournalBalances> _readJournal(ProviderReader get) async =>
    (await readLedgerSnapshotWith(get)).journal;

/// The open space's journal at the generation the ledger is at, read once
/// and shared ([journalSnapshotAtGenerationProvider]): what `LedgerQueries`
/// reads. Its balances show Fuliza as [readJournal]'s do. Providers that
/// call this watch `ledgerChangesProvider` themselves.
Future<LedgerSnapshot> readLedgerSnapshot(Ref ref) =>
    readLedgerSnapshotWith(ref.watch);

/// As [readLedgerSnapshot], through [get]: `ref.watch` in a provider's
/// build, `read` in a job.
Future<LedgerSnapshot> readLedgerSnapshotWith(ProviderReader get) async {
  final journal = get(journalRepositoryProvider);
  final converter = get(currencyConverterProvider);
  final tracked = get(fulizaTrackedProvider.future);
  final db = get(appDatabaseProvider);
  final generation = journal.generation;
  final snapshot = await get(
    journalSnapshotAtGenerationProvider((generation, converter, journal))
        .future,
  );
  // Looked for at each read, as the journal is read again after each
  // change to the ledger: the first Fuliza message shows Fuliza. The
  // three-month rule decides only whether Fuliza's rows show; what is owed
  // always counts (owner's decision D-1, audit FZ-1): a debt does not end
  // because its messages stopped.
  final seen = await fulizaSeenIn(db);
  return LedgerSnapshot(
    generation: generation,
    journal: snapshot.balances.withFuliza(shown: await tracked && seen),
    books: snapshot.live,
    openItems: [
      for (final i in snapshot.openItems)
        (accountId: i.accountId, at: i.at, currency: i.currency),
    ],
  );
}
