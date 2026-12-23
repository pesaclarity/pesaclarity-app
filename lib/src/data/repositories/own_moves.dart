import 'package:drift/drift.dart';

import '../../domain/accounts/mpesa_lines.dart';
import '../../domain/ledger/cross_currency_transfers.dart';
import '../../domain/ledger/ledger_entry.dart';
import '../../domain/ledger/own_accounts.dart';
import '../../domain/ledger/own_move_question.dart';
import '../../domain/ledger/own_transfers.dart';
import '../database/app_database.dart';
import 'app_settings_repository.dart';
import 'savings_links.dart';

export '../../domain/ledger/own_move_question.dart';

/// Where a space's settings kept the person's answers to "Was this a move
/// between your accounts?", by sender ([moveSenderKey]): true for Yes.
/// Still written for one release; read from [OwnMoveAnswers] since
/// version 102 (DB-43).
const ownMoveAnswersKey = 'ledger.ownMoveAnswers';

/// The person's own numbers and accounts, from [accounts] (decision 0030,
/// rule 4). The accounts money between spaces keeps (decision 0027) are no
/// account a message can name: a payment on one is never an own transfer.
///
/// [linePhones] are the numbers the person typed for their M-Pesa lines,
/// by line id: a line's account has that number, so a send to it from
/// another line is a move between own accounts.
OwnAccounts ownAccountsOf(
  Iterable<Account> accounts, {
  Map<String, String> linePhones = const {},
}) => OwnAccounts([
  for (final a in accounts)
    if (!a.type.isBetweenSpaces)
      OwnAccount(
        id: a.id,
        reference: a.reference,
        institutionId: a.institutionId,
        phone: switch (lineOfReference(a.reference)) {
          final id? => linePhones[id],
          null => null,
        },
      ),
]);

/// Where each space's settings keep the numbers typed for M-Pesa lines,
/// by line id, copied from `mpesa.lines` so every space can match moves.
const linePhonesKey = 'mpesa.linePhones';

/// The line numbers [db]'s space keeps (see [linePhonesKey]).
Future<Map<String, String>> readLinePhones(AppDatabase db) async {
  final json = await DriftAppSettingsRepository(db).readJson(linePhonesKey);
  return {
    for (final MapEntry(:key, :value) in (json ?? const {}).entries)
      if (value is String) key: value,
  };
}

/// The answers the person gave, by sender: from [OwnMoveAnswers] (version
/// 102, DB-43), no longer the setting.
Future<Map<String, bool>> readOwnMoveAnswers(AppDatabase db) async => {
  for (final r in await db.select(db.ownMoveAnswers).get()) r.senderKey: r.yes,
};

/// Remembers [yes] as the answer for every move with [senderKey], in
/// [OwnMoveAnswers] and, for one release, the [ownMoveAnswersKey] setting
/// as before, so a file taken back to version 101 still has it.
Future<void> rememberOwnMoveAnswer(
  AppDatabase db,
  String senderKey, {
  required bool yes,
  DateTime? at,
}) => db.transaction(() async {
  await db
      .into(db.ownMoveAnswers)
      .insertOnConflictUpdate(
        OwnMoveAnswersCompanion.insert(
          senderKey: senderKey,
          yes: yes,
          answeredAt: Value(at ?? DateTime.now()),
        ),
      );
  final settings = DriftAppSettingsRepository(db);
  final kept = await settings.readJson(ownMoveAnswersKey);
  await settings.writeJson(ownMoveAnswersKey, {
    for (final MapEntry(:key, :value) in (kept ?? const {}).entries)
      if (value is bool) key: value,
    senderKey: yes,
  });
});

/// How each pair in [db] was proven ([PairEvidence]), by its two sides.
/// A row may outlive its pair; readers check the sides still point at each
/// other.
Future<Map<TransferPair, PairEvidence>> readPairEvidence(AppDatabase db) async {
  final e = db.transferEvidence;
  return {
    for (final row in await db.select(e).get())
      TransferPair(row.outflowId, row.inflowId): row.evidence,
  };
}

/// [record] as matching sees it: amounts as stored, no category.
LedgerEntry moveEntryOf(TransactionRecord record) => LedgerEntry(
  id: record.id,
  accountId: record.accountId,
  occurredAt: record.occurredAt,
  amountMinor: record.amountMinor,
  direction: record.direction,
  kind: record.kind ?? TransactionKind.bank,
  currency: record.currency,
  feeMinor: record.feeMinor,
  transferPairId: record.transferPairId,
  transferAccountId: record.transferAccountId,
  source: record.source,
  counterpartyName: record.counterpartyName,
  counterpartyKind: record.counterpartyKind,
  counterpartyValue: record.counterpartyValue,
);

/// The paired own transfers in the space that are guesses
/// ([MoveCertainty.guess]) the person has not answered for, by each
/// side's id. Pairing makes none now (audits C1, C8); these are pairs
/// kept from before ([PairEvidence.legacy]), never unpaired without the
/// person. A pair the person made or that a code or number proves is never
/// asked about, nor one with a savings account the app keeps. A pair across
/// currencies is asked about when only its time and rate tied it.
Future<Map<int, OwnMoveQuestion>> ownMoveQuestions(AppDatabase db) async {
  final t = db.transactions;
  return _questions(
    db,
    await (db.select(t)..where((t) => t.transferPairId.isNotNull())).get(),
  );
}

/// The sides of every pair whose only proof is that it was kept from
/// before the app kept how ([PairEvidence.legacy]) and that is still an
/// unanswered guess ([ownMoveQuestions]), by id (audit C1). Until the
/// person says Yes, such a pair is two ordinary transactions to every
/// figure: `TransactionsRepository.ledgerEntries` reads it apart, and the
/// stored link stays, so the question is still asked. Cheap when no pair
/// is legacy: one query.
Future<Set<int>> unconfirmedGuessIds(AppDatabase db) async {
  final sides = await db
      .customSelect(
        'SELECT o.id AS o, i.id AS i FROM transfer_evidence e '
        'JOIN transactions o ON o.id = e.outflow_id '
        'AND o.transfer_pair_id = e.inflow_id '
        'JOIN transactions i ON i.id = e.inflow_id '
        'AND i.transfer_pair_id = e.outflow_id '
        'WHERE e.evidence = ?',
        variables: [Variable<String>(PairEvidence.legacy.name)],
        readsFrom: {db.transferEvidence, db.transactions},
      )
      .get();
  if (sides.isEmpty) return const {};
  final ids = {
    for (final r in sides) ...[r.read<int>('o'), r.read<int>('i')],
  };
  final t = db.transactions;
  final rows = <TransactionRecord>[];
  final list = ids.toList();
  for (var i = 0; i < list.length; i += 500) {
    final chunk = list.sublist(
      i,
      i + 500 > list.length ? list.length : i + 500,
    );
    rows.addAll(await (db.select(t)..where((t) => t.id.isIn(chunk))).get());
  }
  return (await _questions(db, rows, legacyOnly: true)).keys.toSet();
}

/// [ownMoveQuestions] among [rows]; with [legacyOnly], only pairs whose
/// stored proof is [PairEvidence.legacy].
Future<Map<int, OwnMoveQuestion>> _questions(
  AppDatabase db,
  List<TransactionRecord> rows, {
  bool legacyOnly = false,
}) async {
  if (rows.isEmpty) return const {};
  final byId = {for (final r in rows) r.id: r};
  final accounts = await db.select(db.accounts).get();
  final own = ownAccountsOf(accounts, linePhones: await readLinePhones(db));
  final references = {for (final a in accounts) a.id: a.reference};
  final answers = await readOwnMoveAnswers(db);
  final evidence = await readPairEvidence(db);
  final transferAccounts = {
    for (final a in accounts)
      a.id: TransferAccount(
        currency: a.currency,
        reference: a.reference,
        institutionId: a.institutionId,
      ),
  };
  final asked = <int, OwnMoveQuestion>{};
  for (final r in rows) {
    if (r.direction != TransactionDirection.outflow) continue;
    final partner = byId[r.transferPairId];
    if (partner == null || partner.transferPairId != r.id) continue;
    final proof = evidence[TransferPair(r.id, partner.id)];
    if (proof != null && proof != PairEvidence.legacy) continue;
    if (legacyOnly && proof != PairEvidence.legacy) continue;
    final out = moveEntryOf(r);
    final into = moveEntryOf(partner);
    if (isCrossCurrencyPair(out, into)) {
      if (proof != PairEvidence.legacy) continue;
      final tie = crossCurrencyTie(out, into, transferAccounts);
      if (tie == CrossCurrencyTie.accountNumber ||
          tie == CrossCurrencyTie.named) {
        continue;
      }
    }
    final certainty = moveCertainty(
      out,
      into,
      references: references,
      receipts: {r.id: r.receiptNo, partner.id: partner.receiptNo},
      linked: {r.id: r.linkedReceiptNo, partner.id: partner.linkedReceiptNo},
      own: own,
      answers: answers,
    );
    if (certainty != MoveCertainty.guess) continue;
    if (await isSavingsLinked(db, r.id)) continue;
    final question = OwnMoveQuestion(
      outflowId: r.id,
      inflowId: partner.id,
      senderKey: moveSenderKey(out, into),
      senderName: moveSenderName(out, into),
    );
    asked[r.id] = question;
    asked[partner.id] = question;
  }
  return asked;
}

/// Unmatches every own transfer paired automatically that decision 0030's
/// rules now rule out ([movesApart]): a side names someone else's number,
/// prints a code the other side does not have, or the person said No for
/// its sender. Pairs the person made (matched, an account they named, or a
/// sender they said Yes for), pairs with a savings account the app keeps and
/// pairs across currencies stay. They are not declined: they count as they
/// were, and can pair again with their right other side. Returns how many
/// were unmatched.
Future<int> unpairRuledOutMoves(AppDatabase db) async {
  final t = db.transactions;
  final rows = await (db.select(
    t,
  )..where((t) => t.transferPairId.isNotNull())).get();
  final byId = {for (final r in rows) r.id: r};
  final accounts = await db.select(db.accounts).get();
  final own = ownAccountsOf(accounts, linePhones: await readLinePhones(db));
  final references = {for (final a in accounts) a.id: a.reference};
  final answers = await readOwnMoveAnswers(db);
  final evidence = await readPairEvidence(db);
  var unpaired = 0;
  for (final r in rows) {
    if (r.direction != TransactionDirection.outflow) continue;
    final partner = byId[r.transferPairId];
    if (partner == null || partner.transferPairId != r.id) continue;
    if (r.transferAccountId != null || partner.transferAccountId != null) {
      continue;
    }
    if (evidence[TransferPair(r.id, partner.id)] == PairEvidence.person) {
      continue;
    }
    final out = moveEntryOf(r);
    final into = moveEntryOf(partner);
    if (isCrossCurrencyPair(out, into)) continue;
    if (answers[moveSenderKey(out, into)] == true) continue;
    final receipts = {r.id: r.receiptNo, partner.id: partner.receiptNo};
    final linked = {
      r.id: r.linkedReceiptNo,
      partner.id: partner.linkedReceiptNo,
    };
    if (moveCertainty(
          out,
          into,
          references: references,
          receipts: receipts,
          linked: linked,
          own: own,
        ) ==
        MoveCertainty.code) {
      continue;
    }
    if (!movesApart(
      out,
      into,
      references: references,
      receipts: receipts,
      linked: linked,
      own: own,
      answers: answers,
    )) {
      continue;
    }
    if (await isSavingsLinked(db, r.id)) continue;
    await (db.update(t)..where((t) => t.id.isIn([r.id, partner.id]))).write(
      const TransactionsCompanion(transferPairId: Value(null)),
    );
    await (db.delete(db.transferEvidence)..where(
          (e) => e.outflowId.equals(r.id) & e.inflowId.equals(partner.id),
        ))
        .go();
    unpaired++;
  }
  return unpaired;
}

/// Every change in [db] that can change [ownMoveQuestions]: to the
/// transactions, the accounts, what proves each pair or the settings,
/// where answers are kept.
Stream<void> ownMoveTableUpdates(AppDatabase db) => db.tableUpdates(
  TableUpdateQuery.onAllTables([
    db.transactions,
    db.accounts,
    db.transferEvidence,
    db.appSettings,
  ]),
);
