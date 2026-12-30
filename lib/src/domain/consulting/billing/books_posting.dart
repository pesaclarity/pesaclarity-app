import 'fx_choice.dart' show convertKept, ratioRound;

/// The Books accounts consulting invoices post to (doc 18 §4).
enum ConsultingBook {
  /// Owed to you: the receivable, in the invoice currency.
  owedToYou,

  /// Professional fees (revenue).
  professionalFees,

  /// Reimbursements recovered (income), principal-basis costs only.
  reimbursementsRecovered,

  /// Recoverable from clients (asset), on-behalf costs.
  recoverableFromClients,

  /// A reimbursement whose basis the person has not given yet: held apart,
  /// never income, until classified (doc 18 §8).
  reimbursementToClassify,

  /// The bank or M-Pesa account a linked payment arrived in.
  bank,

  /// Payments to match: confirmed receipts not yet linked (doc 18 §7.1).
  paymentsToMatch,

  /// Money in transit, one sub-account per currency: the exchange bridge.
  moneyInTransit,

  /// Realised FX gain (income, apart from revenue; policy 6).
  realisedFxGain,

  /// Realised FX loss (expense, apart from operating costs; policy 6).
  realisedFxLoss,

  /// Withholding tax credit, at the certificate amount (policy 2).
  withholdingTaxCredit,

  /// Bank charges.
  bankCharges,

  /// Bad debt.
  badDebt,

  /// Client credit (liability; policy 4).
  clientCredit,

  /// An approved, exceptional release of client credit (policy 4).
  clientCreditReleased,
}

/// One line: [amountMinor] in [currency] (debit positive, credit
/// negative) and its value in the functional currency.
class BookLine {
  const BookLine(
    this.book,
    this.currency,
    this.amountMinor,
    this.functionalMinor,
  );

  final ConsultingBook book;
  final String currency;
  final int amountMinor;
  final int functionalMinor;

  BookLine get opposite =>
      BookLine(book, currency, -amountMinor, -functionalMinor);

  @override
  String toString() => '${book.name} $currency $amountMinor ($functionalMinor)';
}

/// One posting: dated, with an identity of its own (doc 18 §9), and its
/// lines, which balance in the functional currency.
class BookPosting {
  const BookPosting(this.day, this.source, this.lines);

  /// `yyyymmdd`.
  final int day;

  /// What made it: `issue:12`, `payment:40`, `reversal:41`, `writeoff:3`.
  final String source;
  final List<BookLine> lines;

  int get functionalTotal => lines.fold(0, (s, l) => s + l.functionalMinor);
}

/// The invoice as issued, for posting.
class PostableInvoice {
  const PostableInvoice({
    required this.id,
    required this.issuedOn,
    required this.currency,
    required this.functionalCurrency,
    required this.feesMinor,
    required this.accountingRateMicros,
    this.costs = const [],
    this.reimbursementRateMicros,
    this.accountingInverseMicros,
    this.reimbursementInverseMicros,
  });

  final int id;
  final int issuedOn;
  final String currency;
  final String functionalCurrency;
  final int feesMinor;

  /// Functional units per invoice unit, in millionths (the accounting
  /// recognition rate); 1,000,000 when the invoice is in the functional
  /// currency.
  final int accountingRateMicros;

  /// Reimbursement lines by basis, in the invoice currency.
  final List<PostableCost> costs;
  final int? reimbursementRateMicros;

  /// Each rate as typed the other way round, when it was (FX-7): values
  /// convert by it exactly, not by the six-decimal rate.
  final int? accountingInverseMicros;
  final int? reimbursementInverseMicros;
}

/// A reimbursement on the invoice: `on_behalf`, `principal` or null.
class PostableCost {
  const PostableCost(this.amountMinor, this.basis);
  final int amountMinor;
  final String? basis;
}

/// A payment part or a reversal of one.
class PostableAllocation {
  const PostableAllocation({
    required this.id,
    required this.day,
    required this.kind,
    required this.appliedMinor,
    required this.receivedMinor,
    required this.receivedCurrency,
    required this.linked,
    this.reversesId,
    this.receivedBaseMinor,
    this.fromCredit = false,
  });

  final int id;
  final int day;

  /// `payment`, `withheldTax`, `bankCharge`.
  final String kind;
  final int appliedMinor;

  /// What arrived (cash) or what the certificate shows (withholding).
  final int receivedMinor;
  final String receivedCurrency;

  /// Linked to a bank or M-Pesa transaction.
  final bool linked;
  final int? reversesId;

  /// For a receipt in a third currency (neither the invoice's nor the
  /// functional one): what it was worth in the functional currency, at
  /// the rate the consultant confirmed for it. Null when not given.
  final int? receivedBaseMinor;

  /// Paid out of the client's credit (an earlier overpayment), not new
  /// money: it debits Client credit, never Bank or Payments to match.
  final bool fromCredit;
}

/// One movement of a client's credit (doc 18 §6.7, §6.8; policy 4), in
/// [currency]: an overpayment or unapplied receipt (positive), a refund or
/// an approved release (negative). Credit applied to an invoice posts with
/// that invoice's allocation instead ([PostableAllocation.fromCredit]).
class PostableCredit {
  const PostableCredit({
    required this.id,
    required this.day,
    required this.kind,
    required this.amountMinor,
    required this.currency,
    required this.linked,
    this.functionalMinor,
    this.reversesId,
  });

  final int id;
  final int day;

  /// `overpayment`, `unapplied`, `refund` or `release`.
  final String kind;
  final int amountMinor;
  final String currency;

  /// Tied to a bank or M-Pesa transaction.
  final bool linked;

  /// Its value in the functional currency; null when [currency] is not the
  /// functional one and no rate was confirmed.
  final int? functionalMinor;
  final int? reversesId;
}

class PostableWriteOff {
  const PostableWriteOff({
    required this.id,
    required this.day,
    required this.amountMinor,
    this.reversedOn,
  });

  final int id;
  final int day;
  final int amountMinor;
  final int? reversedOn;
}

/// Something the postings could not do, said plainly rather than guessed.
class PostingGap {
  const PostingGap(this.source, this.reason);
  final String source;
  final String reason;

  @override
  String toString() => '$source: $reason';
}

/// The Books for one consulting invoice (doc 18 §6): the postings, and
/// what could not be posted yet.
class InvoiceBooks {
  InvoiceBooks(this.postings, this.gaps);

  final List<BookPosting> postings;
  final List<PostingGap> gaps;

  /// Each account's balance per currency, as at [day] (all when null):
  /// (amount in its currency, functional value).
  Map<(ConsultingBook, String), (int, int)> balances({int? asAt}) {
    final out = <(ConsultingBook, String), (int, int)>{};
    for (final p in postings) {
      if (asAt != null && p.day > asAt) continue;
      for (final l in p.lines) {
        final (a, f) = out[(l.book, l.currency)] ?? (0, 0);
        out[(l.book, l.currency)] = (a + l.amountMinor, f + l.functionalMinor);
      }
    }
    return out;
  }

  /// [book]'s balance in [currency]: (amount, functional).
  (int, int) balance(ConsultingBook book, String currency, {int? asAt}) =>
      balances(asAt: asAt)[(book, currency)] ?? (0, 0);
}

/// Posts [invoice] and its [allocations] and [writeOffs] per doc 18:
/// issue at the accounting rate; each settlement through the exchange
/// bridge, which nets to zero in each currency; realised FX apart from
/// revenue; withholding at the certificate amount; the allocation that
/// clears the receivable relieves the rest of its carrying value, so no
/// functional residue is left; reversals post the exact opposite on their
/// own day. A receipt in a third currency, or withholding with no
/// certificate amount, is a [PostingGap], never a guess.
InvoiceBooks postInvoice(
  PostableInvoice invoice, {
  List<PostableAllocation> allocations = const [],
  List<PostableWriteOff> writeOffs = const [],
}) {
  final code = invoice.currency;
  final base = invoice.functionalCurrency;
  final postings = <BookPosting>[];
  final gaps = <PostingGap>[];
  // Functional minor units of [minor] invoice-currency units, minding
  // each currency's own minor digits (JPY 0, KWD 3).
  int value(int minor, int micros, int? inverse) =>
      code == base ? minor : convertKept(minor, code, base, micros, inverse);

  // Issue.
  final fees = value(
    invoice.feesMinor,
    invoice.accountingRateMicros,
    invoice.accountingInverseMicros,
  );
  final costRate =
      invoice.reimbursementRateMicros ?? invoice.accountingRateMicros;
  final costInverse = invoice.reimbursementRateMicros == null
      ? invoice.accountingInverseMicros
      : invoice.reimbursementInverseMicros;
  final issue = <BookLine>[
    BookLine(ConsultingBook.professionalFees, code, -invoice.feesMinor, -fees),
  ];
  var owed = invoice.feesMinor;
  var carrying = fees;
  for (final c in invoice.costs) {
    final f = value(c.amountMinor, costRate, costInverse);
    issue.add(
      BookLine(
        switch (c.basis) {
          'on_behalf' => ConsultingBook.recoverableFromClients,
          'principal' => ConsultingBook.reimbursementsRecovered,
          _ => ConsultingBook.reimbursementToClassify,
        },
        code,
        -c.amountMinor,
        -f,
      ),
    );
    owed += c.amountMinor;
    carrying += f;
  }
  issue.insert(0, BookLine(ConsultingBook.owedToYou, code, owed, carrying));
  postings.add(BookPosting(invoice.issuedOn, 'issue:${invoice.id}', issue));

  // Settlements, write-offs and reversals in date order; on one day,
  // allocations and their reversals in the order recorded, then
  // write-offs, then write-off reversals.
  var leftMinor = owed;
  var leftCarrying = carrying;
  final made = <int, List<BookLine>>{};
  final relieved = <int, (int, int)>{};
  final events = <(int, int, int, void Function())>[];

  // One rate: a part relieves minor × the accounting rate (doc 18 §6.4).
  // Two rates (fees and reimbursements apart): a part relieves its share
  // of the carrying value as issued, so every part carries the same
  // blended rate whatever it is paid against.
  final oneRate =
      (costRate == invoice.accountingRateMicros &&
          costInverse == invoice.accountingInverseMicros) ||
      owed == 0;

  /// Relieves [minor] of the receivable: the rest of the carrying value
  /// when it clears it, otherwise its share at the invoice's rate(s).
  int relieve(int minor) {
    final f = minor >= leftMinor
        ? leftCarrying
        : oneRate
        ? value(
            minor,
            invoice.accountingRateMicros,
            invoice.accountingInverseMicros,
          )
        : ratioRound([minor, carrying], [owed]);
    leftMinor -= minor;
    leftCarrying -= f;
    return f;
  }

  for (final a in allocations.where((a) => a.reversesId == null)) {
    events.add((
      a.day,
      0,
      a.id,
      () {
        final source = 'payment:${a.id}';
        if (a.kind == 'withheldTax' &&
            a.receivedCurrency == code &&
            code != base) {
          gaps.add(
            PostingGap(
              source,
              'withholding has no certificate amount in $base yet; it '
              'stays owed in the Books',
            ),
          );
          return;
        }
        final x = a.receivedCurrency;
        final third = x != code && x != base;
        if (third && a.receivedBaseMinor == null) {
          gaps.add(
            PostingGap(
              source,
              'received in $x, a third currency, with no confirmed rate to '
              '$base: not posted',
            ),
          );
          return;
        }
        final c = relieve(a.appliedMinor);
        relieved[a.id] = (a.appliedMinor, c);
        final to = switch (a.kind) {
          'withheldTax' => ConsultingBook.withholdingTaxCredit,
          'bankCharge' => ConsultingBook.bankCharges,
          _ when a.fromCredit => ConsultingBook.clientCredit,
          _ => a.linked ? ConsultingBook.bank : ConsultingBook.paymentsToMatch,
        };
        final lines = <BookLine>[];
        if (third) {
          // Three currencies: the cash leg in [x] at its confirmed
          // functional value, the receivable leg at carrying value, and
          // the conversion through the bridge; the functional difference
          // is realised FX in the functional currency.
          final r = a.receivedMinor;
          final rb = a.receivedBaseMinor!;
          final diff = rb - c;
          lines.addAll([
            BookLine(to, x, r, rb),
            BookLine(ConsultingBook.moneyInTransit, x, -r, -rb),
            BookLine(ConsultingBook.moneyInTransit, code, a.appliedMinor, c),
            BookLine(ConsultingBook.owedToYou, code, -a.appliedMinor, -c),
            BookLine(ConsultingBook.moneyInTransit, x, r, rb),
            BookLine(ConsultingBook.moneyInTransit, code, -a.appliedMinor, -c),
            if (diff != 0)
              BookLine(
                diff > 0
                    ? ConsultingBook.realisedFxGain
                    : ConsultingBook.realisedFxLoss,
                base,
                -diff,
                -diff,
              ),
          ]);
        } else if (x == code) {
          // Same currency: no bridge, no FX. A foreign invoice paid in its
          // own currency leaves the cash at the receivable's carrying value,
          // its cost (doc 16 §5.1): FX is realised when it is converted.
          // Credit applied leaves Client credit at what it was held at
          // ([PostableAllocation.receivedBaseMinor]); the difference from
          // the carrying value is realised FX.
          final held = a.fromCredit ? a.receivedBaseMinor ?? c : c;
          final diff = held - c;
          lines
            ..add(BookLine(to, code, a.appliedMinor, held))
            ..add(
              BookLine(ConsultingBook.owedToYou, code, -a.appliedMinor, -c),
            );
          if (diff != 0) {
            lines.add(
              BookLine(
                diff > 0
                    ? ConsultingBook.realisedFxGain
                    : ConsultingBook.realisedFxLoss,
                base,
                -diff,
                -diff,
              ),
            );
          }
        } else {
          // The exchange bridge (doc 18 §6.3): cash, receivable,
          // conversion and difference legs.
          final r = a.receivedMinor;
          final diff = r - c;
          lines.addAll([
            BookLine(to, x, r, r),
            BookLine(ConsultingBook.moneyInTransit, x, -r, -r),
            BookLine(ConsultingBook.moneyInTransit, code, a.appliedMinor, c),
            BookLine(ConsultingBook.owedToYou, code, -a.appliedMinor, -c),
            BookLine(ConsultingBook.moneyInTransit, x, c, c),
            BookLine(ConsultingBook.moneyInTransit, code, -a.appliedMinor, -c),
            if (diff != 0) ...[
              BookLine(ConsultingBook.moneyInTransit, x, diff, diff),
              BookLine(
                diff > 0
                    ? ConsultingBook.realisedFxGain
                    : ConsultingBook.realisedFxLoss,
                x,
                -diff,
                -diff,
              ),
            ],
          ]);
        }
        made[a.id] = lines;
        postings.add(BookPosting(a.day, source, lines));
      },
    ));
  }
  for (final r in allocations.where((a) => a.reversesId != null)) {
    events.add((
      r.day,
      // With the payments, in the order recorded: a payment matched by a
      // reversal and a new linked row the same day relieves once.
      0,
      r.id,
      () {
        final original = made[r.reversesId];
        if (original == null) return; // Never posted: nothing to undo.
        final (minor, c) = relieved[r.reversesId]!;
        leftMinor += minor;
        leftCarrying += c;
        postings.add(
          BookPosting(r.day, 'reversal:${r.id}', [
            for (final l in original) l.opposite,
          ]),
        );
      },
    ));
  }
  for (final w in writeOffs) {
    final lines = <BookLine>[];
    events.add((
      w.day,
      1,
      w.id,
      () {
        final c = relieve(w.amountMinor);
        lines.addAll([
          BookLine(ConsultingBook.badDebt, base, c, c),
          BookLine(ConsultingBook.owedToYou, code, -w.amountMinor, -c),
        ]);
        postings.add(BookPosting(w.day, 'writeoff:${w.id}', lines));
      },
    ));
    if (w.reversedOn case final back?) {
      events.add((
        back,
        2,
        w.id,
        () {
          leftMinor += w.amountMinor;
          leftCarrying += lines.first.functionalMinor;
          postings.add(
            BookPosting(back, 'writeoff-reversal:${w.id}', [
              for (final l in lines) l.opposite,
            ]),
          );
        },
      ));
    }
  }
  events.sort((a, b) {
    for (final (x, y) in [(a.$1, b.$1), (a.$2, b.$2), (a.$3, b.$3)]) {
      if (x != y) return x.compareTo(y);
    }
    return 0;
  });
  for (final e in events) {
    e.$4();
  }
  return InvoiceBooks(postings, gaps);
}

/// The Books for a client's credit movements (doc 18 §6.7, §6.8): an
/// overpayment or unapplied receipt credits Client credit, a liability,
/// never income; a refund pays it out; an approved release (policy 4) is
/// the only way it reaches income. A reversal posts the exact opposite on
/// its own day. Credit applied to an invoice posts with that invoice.
InvoiceBooks postClientCredits(
  List<PostableCredit> credits, {
  required String functionalCurrency,
}) {
  final postings = <BookPosting>[];
  final gaps = <PostingGap>[];
  final made = <int, List<BookLine>>{};
  final sorted = [...credits]
    ..sort((a, b) {
      final d = a.day.compareTo(b.day);
      return d != 0 ? d : a.id.compareTo(b.id);
    });
  for (final c in sorted) {
    if (c.reversesId case final r?) {
      final original = made[r];
      if (original == null) continue;
      postings.add(
        BookPosting(c.day, 'credit-reversal:${c.id}', [
          for (final l in original) l.opposite,
        ]),
      );
      continue;
    }
    final f =
        c.functionalMinor ??
        (c.currency == functionalCurrency ? c.amountMinor : null);
    if (f == null) {
      gaps.add(
        PostingGap(
          'credit:${c.id}',
          'credit in ${c.currency} has no confirmed value in '
              '$functionalCurrency: not posted',
        ),
      );
      continue;
    }
    final cash = c.linked
        ? ConsultingBook.bank
        : ConsultingBook.paymentsToMatch;
    // Positive amounts add credit; negative use it.
    final other = switch (c.kind) {
      'release' => ConsultingBook.clientCreditReleased,
      _ => cash,
    };
    final lines = [
      BookLine(other, c.currency, c.amountMinor, f),
      BookLine(ConsultingBook.clientCredit, c.currency, -c.amountMinor, -f),
    ];
    made[c.id] = lines;
    postings.add(BookPosting(c.day, 'credit:${c.id}', lines));
  }
  return InvoiceBooks(postings, gaps);
}

/// A reimbursable expense on the on-behalf basis, paid to its supplier by
/// a linked bank or M-Pesa transaction (doc 18 §8).
class PostableSupplierPayment {
  const PostableSupplierPayment({
    required this.id,
    required this.day,
    required this.amountMinor,
    required this.currency,
    this.functionalMinor,
    this.recovery,
  });

  final int id;
  final int day;
  final int amountMinor;
  final String currency;

  /// Its functional value, at the rate kept on the transaction; null when
  /// [currency] is not the functional one and no rate is kept.
  final int? functionalMinor;

  /// How an issued invoice recovers it in another currency: (issue day,
  /// invoice currency, amount, functional value). Null while unbilled or
  /// recovered in its own currency.
  final (int, String, int, int)? recovery;
}

/// The supplier side of on-behalf reimbursements (doc 18 §8): Dr
/// Recoverable from clients, Cr the bank (whose own spending line the
/// linked transaction gives up, so the cost is never an expense too). The
/// issue of the invoice that recovers it credits Recoverable.
InvoiceBooks postSupplierPayments(
  List<PostableSupplierPayment> payments, {
  required String functionalCurrency,
}) {
  final postings = <BookPosting>[];
  final gaps = <PostingGap>[];
  for (final p in payments) {
    final f =
        p.functionalMinor ??
        (p.currency == functionalCurrency ? p.amountMinor : null);
    if (f == null) {
      gaps.add(
        PostingGap(
          'expense:${p.id}',
          'supplier paid in ${p.currency} with no rate to '
              '$functionalCurrency on the payment: not posted',
        ),
      );
      continue;
    }
    postings.add(
      BookPosting(p.day, 'expense:${p.id}', [
        BookLine(
          ConsultingBook.recoverableFromClients,
          p.currency,
          p.amountMinor,
          f,
        ),
        BookLine(ConsultingBook.bank, p.currency, -p.amountMinor, -f),
      ]),
    );
    // Recovered in another currency: on the issue day the cost moves from
    // its own currency to the invoice's, so each clears in its currency.
    // Whatever the two values do not explain stays on Recoverable from
    // clients in the functional currency for the person to resolve (doc
    // 18 §8, policy 3): never guessed as FX, never income.
    if (p.recovery case (final day, final code, final minor, final rf)) {
      final diff = f - rf;
      postings.add(
        BookPosting(day, 'expense-recovery:${p.id}', [
          BookLine(
            ConsultingBook.recoverableFromClients,
            p.currency,
            -p.amountMinor,
            -f,
          ),
          BookLine(ConsultingBook.recoverableFromClients, code, minor, rf),
          if (diff != 0)
            BookLine(
              ConsultingBook.recoverableFromClients,
              functionalCurrency,
              diff,
              diff,
            ),
        ]),
      );
      if (diff != 0) {
        gaps.add(
          PostingGap(
            'expense:${p.id}',
            'paid $f and recovered $rf in $functionalCurrency minor units: '
                'the difference stays on Recoverable from clients to resolve',
          ),
        );
      }
    }
  }
  return InvoiceBooks(postings, gaps);
}
