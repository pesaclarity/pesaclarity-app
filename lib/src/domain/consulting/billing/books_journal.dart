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
typedef ConsultingJournalEntry = ({JournalEntry entry, List<int?> rates});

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
        );
      }(),
  ];
}

/// [e], a transaction's entry, with [linkedMinor] of its income (money
/// in, positive) or of its spending (a refund out, negative) moved to
/// Payments to match (doc 18 §7.3): the consulting posting of the
/// allocation clears it, so the money counts once, as a settled
/// receivable, never as income as well. What the entry does not hold is
/// left alone: Payments to match then shows it.
JournalEntry replaceLinkedIncome(JournalEntry e, int linkedMinor) {
  if (linkedMinor == 0) return e;
  final income = linkedMinor > 0;
  var left = linkedMinor.abs();
  final lines = <JournalLine>[];
  for (final l in e.lines) {
    final cls = l.account.accountClass;
    final hit = income
        ? cls == BookAccountClass.income && l.amountMinor < 0
        : cls == BookAccountClass.expense && l.amountMinor > 0;
    if (!hit || left == 0) {
      lines.add(l);
      continue;
    }
    final take = l.amountMinor.abs() < left ? l.amountMinor.abs() : left;
    left -= take;
    lines.add(JournalLine(l.account, l.amountMinor + (income ? take : -take)));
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
