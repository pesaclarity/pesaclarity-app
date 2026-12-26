import 'package:drift/drift.dart';

import '../../domain/books/book_account.dart';
import '../../domain/books/books.dart';
import '../../domain/ledger/period_close.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';

const _whtCredit = BookAccount.fixed(BookAccountKind.withholdingTaxCredit);

/// The reason each entry the version-102 correction writes carries (DB-31).
/// It ends with the date the entry stands for, as a forwarded correction's
/// does, so the journal compares it by that date and keeps it.
String withholdingCorrectionReason(DateTime firstPosted, DateTime logical) =>
    'DB-31: withholding moved from Tax to Withholding tax credit in the '
    'open month; first posted ${CalendarDate.local(firstPosted)} '
    '[at ${logical.toUtc().toIso8601String()}]';

/// Version 102 (DB-31, owner decision 23 Dec 2026): withholding posted as a
/// tax expense before DB-31 moves to the Withholding tax credit, in the
/// current open period only. A month already closed or filed is never
/// written into.
///
/// Each live withholding entry that still debits Tax is reversed, and
/// posted again under the one rule every withholding now follows (Dr
/// Withholding tax credit, Cr Owed to you). Both are dated in the open
/// month (today, or the first open day after a closed today) and name
/// DB-31 and the date the withholding was first posted. The entry posted
/// again keeps its identity (memo) and stands for its original date, so
/// the journal keeps it as it is: lifetime Tax expense from withholding
/// becomes 0 and the credit holds it. The month it was first posted in
/// still reads as it was; the open month carries the correction.
///
/// Nothing is deleted or edited: two entries are added per withholding.
/// Running it again finds no live entry debiting Tax and adds nothing.
/// Returns how many withholdings moved.
Future<int> moveLegacyWithholdingToCredit(
  AppDatabase db, {
  DateTime? now,
}) async {
  final at = now ?? DateTime.now();
  final legacy = await db
      .customSelect(
        'SELECT j.id, j.occurred_at, j.source_id, j.memo, j.reason, '
        'j.account_id FROM journal_entries j WHERE j.source_kind = ? AND '
        'j.reverses IS NULL AND NOT EXISTS (SELECT 1 FROM journal_entries r '
        'WHERE r.reverses = j.id) AND EXISTS (SELECT 1 FROM postings p WHERE '
        'p.entry_id = j.id AND p.account = ? AND p.amount_minor > 0) '
        'ORDER BY j.id',
        variables: [
          Variable<String>(JournalSource.withheld.name),
          Variable<String>(BookAccount.tax.key),
        ],
      )
      .get();
  if (legacy.isEmpty) return 0;
  final closed = ClosedPeriods({
    for (final r
        in await db
            .customSelect(
              'SELECT period FROM period_closes WHERE reopened_at IS NULL',
            )
            .get())
      r.read<String>('period'),
  });
  final today = CalendarDate.local(at);
  final day = closed.postingDay(today, today);
  final postedAt = day == today ? at : day.startInstant;
  for (final row in legacy) {
    final id = row.read<int>('id');
    final firstPosted = row.read<DateTime>('occurred_at');
    // An entry already forwarded out of a closed month stands for the date
    // its reason keeps.
    final logical = switch (RegExp(r'\[at ([^\]]+)\]$')
        .firstMatch(row.read<String?>('reason') ?? '')) {
      final m? => DateTime.parse(m.group(1)!),
      null => firstPosted,
    };
    final postings =
        await (db.select(db.postings)
              ..where((p) => p.entryId.equals(id))
              ..orderBy([(p) => OrderingTerm.asc(p.id)]))
            .get();
    final reason = withholdingCorrectionReason(firstPosted, logical);
    Future<void> write({
      required int? reverses,
      required List<PostingsCompanion> lines,
    }) async {
      final entry = await db
          .into(db.journalEntries)
          .insert(
            JournalEntriesCompanion.insert(
              occurredAt: postedAt,
              reason: Value(reason),
              sourceKind: JournalSource.withheld,
              sourceId: row.read<int>('source_id'),
              memo: Value(row.read<String?>('memo')),
              reverses: Value(reverses),
              recordedAt: at,
              accountId: Value(row.read<int?>('account_id')),
            ),
          );
      for (final l in lines) {
        await db.into(db.postings).insert(l.copyWith(entryId: Value(entry)));
      }
    }

    PostingsCompanion line(Posting p, String account, int minor) =>
        PostingsCompanion.insert(
          entryId: 0,
          account: account,
          amountMinor: minor,
          currency: p.currency,
          rateMicros: Value(p.rateMicros),
        );
    // The reversal first: it frees the identity for the entry posted again
    // (the journal's duplicate guard).
    await write(
      reverses: id,
      lines: [for (final p in postings) line(p, p.account, -p.amountMinor)],
    );
    await write(
      reverses: null,
      lines: [
        for (final p in postings)
          line(
            p,
            p.account == BookAccount.tax.key && p.amountMinor > 0
                ? _whtCredit.key
                : p.account,
            p.amountMinor,
          ),
      ],
    );
  }
  return legacy.length;
}
