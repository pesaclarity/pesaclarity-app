import '../books/book_account.dart';
import '../books/books.dart';

/// Tax a client kept back from a payment.
class Withheld {
  const Withheld({
    required this.id,
    required this.person,
    required this.amountMinor,
    required this.currency,
    required this.at,
    this.certificate,
  });

  final int id;
  final String person;
  final int amountMinor;
  final String currency;
  final DateTime at;
  final String? certificate;
}

/// What clients withheld in `[from, to)` in [currency] (DB-32): the
/// movement of Withholding tax credit (consulting, and older withholding
/// from DB-31's rule), and older withholding still booked as tax before
/// that rule. The Tax screen and `LedgerQueries.withholding` both read it.
int withheldIn(
  Iterable<JournalEntry> entries, {
  required DateTime from,
  required DateTime to,
  required String currency,
}) {
  var withheld = 0;
  for (final e in entries) {
    if (e.currency != currency || e.at.isBefore(from) || !e.at.isBefore(to)) {
      continue;
    }
    for (final l in e.lines) {
      if (l.account.kind == BookAccountKind.withholdingTaxCredit ||
          (l.account == BookAccount.tax &&
              e.source == JournalSource.withheld)) {
        withheld += l.amountMinor;
      }
    }
  }
  return withheld;
}
