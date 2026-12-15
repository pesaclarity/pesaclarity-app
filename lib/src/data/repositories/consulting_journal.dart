import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../domain/consulting/billing/books_journal.dart';
import '../../domain/consulting/billing/books_posting.dart';
import '../../domain/consulting/billing/fx_choice.dart' show convertMinor;
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import 'consulting_billing_repository.dart';

/// What the space journal takes from consulting billing (doc 18): the
/// Books of every issued consulting invoice and of client credits, as
/// journal entries with deterministic identities, and the transactions
/// whose income a linked receipt replaces (§7.3).
///
/// Only a space that makes a profit (a business, which is where
/// consulting is kept) posts them: a Personal space never gets a
/// receivable, consulting revenue or a withholding credit (§10).
class ConsultingJournal {
  ConsultingJournal(this._db) : _billing = ConsultingBillingRepository(_db);

  final AppDatabase _db;
  final ConsultingBillingRepository _billing;

  Future<bool> eligible() async => (await _db.spaceKind()).makesProfit;

  /// Every table the consulting postings are read from ([wanted],
  /// [linked], [eligible]).
  static const dependencies = [
    'invoices',
    'invoice_payments',
    'invoice_write_offs',
    'client_credits',
    'reimbursable_expenses',
    'fx_snapshots',
  ];

  /// A fingerprint of everything the postings depend on: every column of
  /// every row in [dependencies], the space kind and the base currency.
  /// When it is unchanged the postings are too; any edit to a source row,
  /// whatever its count or id, changes it.
  Future<String> signature() async {
    final all = StringBuffer();
    void add(String text) => all
      ..write(text)
      ..write('\u0000');
    add('kind=${(await _db.spaceKind()).name}');
    add('base=$referenceCurrency');
    for (final table in dependencies) {
      add('table=$table');
      for (final row
          in await _db
              .customSelect('SELECT * FROM $table ORDER BY rowid')
              .get()) {
        add(jsonEncode(row.data, toEncodable: (v) => '$v'));
      }
    }
    return sha256.convert(utf8.encode(all.toString())).toString();
  }

  /// The journal entries the consulting Books want, in a fixed order.
  Future<List<ConsultingJournalEntry>> wanted() async {
    final base = referenceCurrency;
    final out = <ConsultingJournalEntry>[];
    final invoices = [
      for (final i in await _billing.consultingInvoices())
        if (i.status == 'issued') i,
    ]..sort((a, b) => a.id.compareTo(b.id));
    for (final inv in invoices) {
      final books = await _billing.booksOf(inv.id);
      for (final p in books.postings) {
        out.addAll(
          consultingJournalEntries(
            p,
            sourceId: inv.id,
            prefix: 'consulting/${inv.id}',
            functionalCurrency: inv.referenceCurrency ?? base,
          ),
        );
      }
    }
    for (final p in (await _billing.creditBooks()).postings) {
      final id = int.parse(p.source.substring(p.source.indexOf(':') + 1));
      out.addAll(
        consultingJournalEntries(
          p,
          sourceId: id,
          prefix: 'consulting/credit',
          functionalCurrency: base,
        ),
      );
    }
    for (final p in (await supplierBooks()).postings) {
      final id = int.parse(p.source.substring(p.source.indexOf(':') + 1));
      out.addAll(
        consultingJournalEntries(
          p,
          sourceId: id,
          prefix: 'consulting/expense',
          functionalCurrency: base,
        ),
      );
    }
    return out;
  }

  /// Everything the consulting Books could not post, with the invoice it
  /// belongs to (null for client credit and supplier payments), so Books
  /// and the affected invoices can say so rather than show a partial
  /// figure as whole.
  Future<List<({int? invoiceId, PostingGap gap})>> gaps() async {
    if (!await eligible()) return const [];
    final out = <({int? invoiceId, PostingGap gap})>[];
    for (final inv in await _billing.consultingInvoices()) {
      if (inv.status != 'issued') continue;
      for (final g in (await _billing.booksOf(inv.id)).gaps) {
        out.add((invoiceId: inv.id, gap: g));
      }
    }
    for (final g in [
      ...(await _billing.creditBooks()).gaps,
      ...(await supplierBooks()).gaps,
    ]) {
      out.add((invoiceId: null, gap: g));
    }
    return out;
  }

  /// On-behalf reimbursable expenses paid by a linked transaction, not
  /// rejected: their supplier side (doc 18 §8).
  Future<List<ReimbursableExpenseRecord>> _onBehalfPaid() async => [
    for (final e in await _db.select(_db.reimbursableExpenses).get())
      if (e.basis == 'on_behalf' &&
          e.transactionId != null &&
          e.status != 'rejected')
        e,
  ];

  /// The Books for the supplier side of on-behalf reimbursements.
  Future<InvoiceBooks> supplierBooks() async {
    final base = referenceCurrency;
    final payments = <PostableSupplierPayment>[];
    for (final e in await _onBehalfPaid()) {
      final t = await (_db.select(
        _db.transactions,
      )..where((r) => r.id.equals(e.transactionId!))).getSingleOrNull();
      if (t == null) continue;
      int? functional;
      if (e.currency != base &&
          t.fxRateMicros != null &&
          t.fxRateCurrency == base) {
        // One unit of [base] bought fxRateMicros millionths of [e.currency].
        functional = convertMinor(
          e.amountMinor,
          e.currency,
          base,
          (1000000000000 / t.fxRateMicros!).round(),
        );
      }
      final r = await _billing.recoveryOf(e.id);
      payments.add(
        PostableSupplierPayment(
          recovery: r == null || r.currency == e.currency
              ? null
              : (r.day, r.currency, r.amountMinor, r.functional),
          id: e.id,
          day: dayKey(CalendarDate.local(t.occurredAt)),
          amountMinor: e.amountMinor,
          currency: e.currency,
          functionalMinor: functional,
        ),
      );
    }
    return postSupplierPayments(payments, functionalCurrency: base);
  }

  /// Per transaction id, what linked receipts and refunds take from its
  /// own income (positive) or spending (negative), and in which currency.
  /// Reversed rows and their reversals are left out.
  Future<Map<int, (int, String)>> linked() async {
    final out = <int, (int, String)>{};
    void add(int id, int minor, String currency) {
      final (m, _) = out[id] ?? (0, currency);
      out[id] = (m + minor, currency);
    }

    final payments = await _db.select(_db.invoicePayments).get();
    final reversed = {for (final p in payments) ?p.reversesId};
    final issued = {
      for (final i in await _billing.consultingInvoices())
        if (i.status == 'issued') i.id,
    };
    for (final p in payments) {
      final t = p.transactionId;
      if (t == null || p.reversesId != null || reversed.contains(p.id)) {
        continue;
      }
      if (!issued.contains(p.invoiceId)) continue;
      if ((p.kind ?? 'payment') != 'payment') continue;
      add(t, p.receivedMinor, p.receivedCurrency);
    }
    final credits = await _billing.creditsOf();
    final undone = {for (final c in credits) ?c.reversesId};
    for (final c in credits) {
      final t = c.transactionId;
      if (t == null || c.reversesId != null || undone.contains(c.id)) continue;
      if (c.kind == 'applied' || c.kind == 'release') continue;
      add(t, c.amountMinor, c.currency);
    }
    // A supplier paid on the client's behalf: the payment's spending is
    // Recoverable from clients instead (doc 18 §8), never an expense.
    for (final e in await _onBehalfPaid()) {
      add(e.transactionId!, -e.amountMinor, e.currency);
    }
    return out;
  }
}
