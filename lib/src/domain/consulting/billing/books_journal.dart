import '../../books/book_account.dart';
import '../../books/books.dart';
import '../../time/calendar.dart';
import 'books_posting.dart';
import 'fx_choice.dart' show ratioRound;

/// The space-journal account a consulting Book posts to (doc 18 §4).
///
/// [ConsultingBook.bank] posts to Payments to match: the bank or M-Pesa
/// side is the linked transaction's own entry, whose income credit is
/// replaced by a credit to Payments to match ([replaceLinkedIncome]), so
/// cash is counted once and the clearing account nets to zero.
BookAccount journalAccountOf(ConsultingBook b) => switch (b) {
  ConsultingBook.owedToYou => BookAccount.owedToYou,
  ConsultingBook.professionalFees => const BookAccount.fixed(
    BookAccountKind.professionalFees,
  ),
  ConsultingBook.reimbursementsRecovered => const BookAccount.fixed(
    BookAccountKind.reimbursementsRecovered,
  ),
  ConsultingBook.recoverableFromClients => const BookAccount.fixed(
    BookAccountKind.recoverableFromClients,
  ),
  ConsultingBook.reimbursementToClassify => const BookAccount.fixed(
    BookAccountKind.reimbursementToClassify,
  ),
  ConsultingBook.bank || ConsultingBook.paymentsToMatch => paymentsToMatch,
  ConsultingBook.moneyInTransit => BookAccount.moneyInTransit,
  ConsultingBook.realisedFxGain => const BookAccount.fixed(
    BookAccountKind.realisedFxGain,
  ),
  ConsultingBook.realisedFxLoss => const BookAccount.fixed(
    BookAccountKind.realisedFxLoss,
  ),
  ConsultingBook.withholdingTaxCredit => const BookAccount.fixed(
    BookAccountKind.withholdingTaxCredit,
  ),
  ConsultingBook.bankCharges => BookAccount.fees,
  ConsultingBook.badDebt => const BookAccount.fixed(BookAccountKind.badDebt),
  ConsultingBook.clientCredit => const BookAccount.fixed(
    BookAccountKind.clientCredit,
  ),
  ConsultingBook.clientCreditReleased => const BookAccount.fixed(
    BookAccountKind.clientCreditReleased,
  ),
};

const paymentsToMatch = BookAccount.fixed(BookAccountKind.paymentsToMatch);

/// One journal entry of a consulting posting, with each line's rate to
/// the functional currency in millionths (null in the functional
/// currency), so its functional value is kept as posted, never
/// recomputed from a later rate.
typedef ConsultingJournalEntry = ({
  JournalEntry entry,
  List<int?> rates,

  /// Each line's functional value, exactly as posted; null in the
  /// functional currency (Phase 1, FX-3).
  List<int?> functionals,
});

/// [posting] of invoice (or credit) [sourceId] as space-journal entries,
/// one per currency, each balancing in its currency: a currency whose
/// lines do not net to zero (the conversion leg of the exchange bridge)
/// closes against Currency exchange at the functional value of those
/// lines, so the functional total stays zero. [prefix] and the posting's
/// source make the identity (doc 18 §9).
List<ConsultingJournalEntry> consultingJournalEntries(
  BookPosting posting, {
  required int sourceId,
  required String prefix,
  required String functionalCurrency,
}) {
  final byCurrency = <String, List<BookLine>>{};
  for (final l in posting.lines) {
    (byCurrency[l.currency] ??= []).add(l);
  }
  final at = CalendarDate(
    posting.day ~/ 10000,
    posting.day ~/ 100 % 100,
    posting.day % 100,
  ).startInstant;
  int? rateOf(String currency, int minor, int functional) =>
      currency == functionalCurrency || minor == 0
      ? null
      : ratioRound([functional, 1000000], [minor]);
  final currencies = byCurrency.keys.toList()..sort();
  return [
    for (final c in currencies)
      () {
        final lines = byCurrency[c]!;
        final net = lines.fold(0, (s, l) => s + l.amountMinor);
        final netF = lines.fold(0, (s, l) => s + l.functionalMinor);
        final all = [
          ...lines,
          if (net != 0) BookLine(ConsultingBook.moneyInTransit, c, -net, -netF),
        ];
        return (
          entry: JournalEntry(
            source: JournalSource.consulting,
            sourceId: sourceId,
            at: at,
            currency: c,
            memo: '$prefix/${posting.source}/$c',
            lines: [
              for (final l in all)
                JournalLine(
                  net != 0 && identical(l, all.last)
                      ? BookAccount.currencyExchange
                      : journalAccountOf(l.book),
                  l.amountMinor,
                ),
            ],
          ),
          rates: [
            for (final l in all)
              if (l.amountMinor != 0)
                rateOf(c, l.amountMinor, l.functionalMinor),
          ],
          functionals: [
            for (final l in all)
              if (l.amountMinor != 0)
                c == functionalCurrency ? null : l.functionalMinor,
          ],
        );
      }(),
  ];
}

/// The kinds that are a transaction's own money side (its account, a
/// Fuliza draw, its fees, an exchange leg, a share held for another
/// space): never the part a consulting allocation takes over.
const _moneySide = {
  BookAccountKind.money,
  BookAccountKind.ownersAccount,
  BookAccountKind.heldForSpace,
  BookAccountKind.paidBySpace,
  BookAccountKind.fulizaOwed,
  BookAccountKind.fulizaCharges,
  BookAccountKind.fees,
  BookAccountKind.exchangeCost,
  BookAccountKind.currencyExchange,
  BookAccountKind.paymentsToMatch,
};

/// [e], a transaction's entry, with [linkedMinor] of its money in
/// (positive) or out (a refund, negative) moved to Payments to match
/// (doc 18 §7.3, doc 20 §6): the entry posts only what no consulting
/// allocation takes, and the allocation's own posting clears Payments to
/// match, so the money counts once. The allocated part comes off the
/// income (or spending) first, then off whatever else the entry's
/// category posted against, such as Owed to you for a receipt filed as
/// Customer payments (DB-4); never off the money side. What the entry
/// does not hold is left alone: Payments to match then shows it.
JournalEntry replaceLinkedIncome(JournalEntry e, int linkedMinor) {
  if (linkedMinor == 0) return e;
  final income = linkedMinor > 0;
  var left = linkedMinor.abs();
  final lines = [...e.lines];
  bool counter(JournalLine l) =>
      !_moneySide.contains(l.account.kind) &&
      (income ? l.amountMinor < 0 : l.amountMinor > 0);
  bool profitLine(JournalLine l) {
    final cls = l.account.accountClass;
    return cls == BookAccountClass.income || cls == BookAccountClass.expense;
  }

  for (final firstPass in const [true, false]) {
    for (final (i, l) in lines.indexed) {
      if (left == 0) break;
      if (!counter(l) || profitLine(l) != firstPass) continue;
      final take = l.amountMinor.abs() < left ? l.amountMinor.abs() : left;
      left -= take;
      lines[i] = JournalLine(
        l.account,
        l.amountMinor + (income ? take : -take),
      );
    }
  }
  final moved = linkedMinor.abs() - left;
  if (moved == 0) return e;
  return JournalEntry(
    source: e.source,
    sourceId: e.sourceId,
    at: e.at,
    currency: e.currency,
    memo: e.memo,
    accountId: e.accountId,
    lines: [...lines, JournalLine(paymentsToMatch, income ? -moved : moved)],
  );
}
