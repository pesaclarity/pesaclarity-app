// L2 lineage: shared ledger invalidation.
//
// Every ledger-reading provider (Books, Home profit, Tax, business report,
// cash book, readJournal's generation key) refreshes on
// `ledgerChangesProvider`, which counts `ledgerTableUpdates(db)`
// (transactions_repository.dart:1509-1553). The journal itself posts from
// more tables than that list holds: ConsultingJournal.dependencies and
// BooksAdjustmentsJournal.dependencies. A write to one of the missing
// tables leaves every open financial page stale until some unrelated write
// happens. The consulting actions only invalidate invoiceRowsProvider
// (invoice_providers.dart:96, reconciliation_providers.dart:138).
import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, UpdateKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/books_adjustments_journal.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_journal.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_providers.dart';

import '../../helpers/lin_biz_helpers.dart';
import '../../helpers/test_app.dart';

/// Whether an insert into [table] (what forfeit, credit and expense writes
/// do) reaches [stream] within a short wait. A delete can reach it
/// through drift's ON DELETE propagation; an insert cannot.
Future<bool> wakes(AppDatabase db, Stream<void> stream, String table) async {
  var woke = false;
  final sub = stream.listen((_) => woke = true);
  // Let the subscription settle: drift emits nothing on listen here.
  await Future<void>.delayed(const Duration(milliseconds: 30));
  woke = false;
  db.notifyUpdates({TableUpdate(table, kind: UpdateKind.insert)});
  await Future<void>.delayed(const Duration(milliseconds: 30));
  await sub.cancel();
  return woke;
}

class _CountingJournal extends JournalRepository {
  _CountingJournal(super.db);
  var syncs = 0;

  @override
  Future<JournalSync> sync() async {
    syncs++;
    return JournalSync.none;
  }
}

void main() {
  test('every table the journal posts from refreshes the ledger', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final missing = <String>[];
    for (final t in {
      ...ConsultingJournal.dependencies,
      ...BooksAdjustmentsJournal.dependencies,
    }) {
      if (!await wakes(db, ledgerTableUpdates(db), t)) missing.add(t);
    }
    expect(missing, isEmpty, reason: 'writes here never refresh Books/Home');
  });

  test(
    'money-bearing business tables read under ledgerChanges refresh it',
    () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      // Each is read by a provider that refreshes only on ledgerChanges:
      // client_receipts (consultingHomeProvider.received), credit_notes and
      // lines (invoice figures), expense_allocations (recharge), tax_* (Tax
      // obligations), day_closes (Close day), period_closes and
      // reconciliation_exceptions (journal reposting / Balances),
      // etims_documents (invoice status), rate_snapshots (invoice values).
      const tables = [
        'client_receipts',
        'client_receipt_entries',
        'credit_notes',
        'credit_note_lines',
        'expense_allocations',
        'tax_obligations',
        'tax_payment_allocations',
        'tax_obligation_amendments',
        'day_closes',
        'period_closes',
        'reconciliation_exceptions',
        'etims_documents',
      ];
      final missing = <String>[
        for (final t in tables)
          if (!await wakes(db, ledgerTableUpdates(db), t)) t,
      ];
      expect(missing, isEmpty);
    },
  );

  test('the journal keeper posts consulting writes as they happen', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final journal = _CountingJournal(db);
    final keeper = JournalKeeper(db, journal: journal)..start();
    addTearDown(keeper.stop);
    final missing = <String>[];
    for (final t in ConsultingJournal.dependencies) {
      final before = journal.syncs;
      db.notifyUpdates({TableUpdate(t, kind: UpdateKind.insert)});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await keeper.idle;
      if (journal.syncs == before) missing.add(t);
    }
    // Reads sync first (JournalRepository.entries), so the stored journal
    // is right when read; but `balances()` and anything reading postings
    // directly see the old figures until an unrelated write.
    expect(missing, isEmpty);
  });

  test('a write-off reaches the open Books (bad debt, owed to you)', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
    final c = linContainer(db);
    final sub = c.listen(booksProvider, (_, _) {});
    addTearDown(sub.close);
    final before = await c.read(booksProvider.future);
    expect(before.balanceOf(BookAccount.owedToYou, currency: 'KES'), 10000000);
    // What InvoiceActions.forfeit does: the write, then invoiceRows only.
    await ConsultingBillingRepository(db).forfeit(
      invoice,
      on: CalendarDate(2026, 11, 26),
      reason: 'Client closed',
      at: linNow,
    );
    c.invalidate(invoiceRowsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final after = await c.read(booksProvider.future);
    expect(
      after.balanceOf(BookAccount.owedToYou, currency: 'KES'),
      0,
      reason: 'the Books page still shows the written-off receivable',
    );
  });

  // closeMonth (ledger_controls_actions.dart:86-89) snapshots
  // JournalRepository.balances(at:), which reads stored postings without a
  // sync. With the keeper running as in the app, a consulting invoice
  // issued in the month is not in the snapshot until some other read or a
  // transaction write syncs the journal.
  test(
    'a month closed after issuing an invoice holds its receivable',
    () async {
      final db = await businessDb();
      final keeper = JournalKeeper(db)..start();
      addTearDown(keeper.stop);
      // A transaction write first, so the keeper has synced once.
      db.notifyUpdates({const TableUpdate('transactions')});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await keeper.idle;
      await issueKesInvoice(db, issueOn: CalendarDate(2026, 11, 5));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await keeper.idle;
      final snapshot = await JournalRepository(db)
          .balances(at: CalendarDate(2026, 12, 1).startInstant);
      expect(snapshot[(BookAccount.owedToYou, 'KES')], 10000000);
    },
  );
}
