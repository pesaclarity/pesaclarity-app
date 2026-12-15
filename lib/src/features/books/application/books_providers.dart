import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/books_adjustments_journal.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/quick_records_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/books/books.dart';
import '../../../domain/ledger/balances.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../currency/application/currency_controller.dart';
import '../../payees/application/payee_providers.dart';
import '../../spaces/application/spaces_providers.dart';

/// The open space's double-entry books up to today, following every change
/// to its records: a view over its stored journal (decision 0018, stage 4),
/// with what only a business keeps on top (see [Books.of]).
final booksProvider = FutureProvider<Books>((ref) async {
  ref.watch(ledgerChangesProvider);
  final db = ref.watch(appDatabaseProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final accounts = await ref
      .watch(accountsRepositoryProvider)
      .openings(betweenSpaces: true);
  final to = today.addDays(1).startInstant;
  final restocks = await ref
      .watch(quickRecordsRepositoryProvider)
      .restockTransactions();
  // Only the transactions of stock bought to sell: the journal has the
  // rest.
  final entries = restocks.isEmpty
      ? const <LedgerEntry>[]
      : [
          for (final e
              in await ref
                  .watch(transactionsRepositoryProvider)
                  .ledgerEntries(from: DateTime.utc(1970), to: to))
            if (restocks.contains(e.id)) e,
        ];
  final categories = await ref.watch(categoriesProvider.future);
  // Withheld tax posts by the open space's kind, as it always did, even on
  // an older database never marked with its kind.
  await BooksAdjustmentsJournal.noteActiveSpace(
    db,
    ref.watch(activeSpaceProvider).kind,
  );
  final journal = await ref
      .watch(journalRepositoryProvider)
      .entries(converter: ref.watch(currencyConverterProvider), live: true);
  return Books.of(
    entries,
    accounts: accounts,
    categories: {for (final c in categories) c.id: (key: c.key, type: c.type)},
    journal: [
      for (final e in journal)
        if (e.at.isBefore(to)) e,
    ],
    // Only a business keeps customers and suppliers in its books.
    owedBefore: ref.watch(activeSpaceProvider).kind == SpaceKind.business
        ? await ref
              .watch(quickRecordsRepositoryProvider)
              .owedBefore(suppliersAt: _booksStart(accounts))
        : const [],
    restocks: restocks,
    handInterest: await handPaymentInterest(
      db,
      from: DateTime.utc(1970),
      to: to,
    ),
  );
});

/// When the books start: the earliest account opening.
DateTime _booksStart(Iterable<AccountOpening> accounts) => accounts.isEmpty
    ? DateTime.utc(1970)
    : accounts
          .map((a) => a.openingDate)
          .reduce((a, b) => a.isBefore(b) ? a : b);
