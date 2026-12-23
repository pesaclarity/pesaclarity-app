import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/provider_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/books_adjustments_journal.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/books/books.dart';
import '../../../domain/time/calendar.dart';
import '../../currency/application/currency_controller.dart';
import '../../payees/application/payee_providers.dart';
import '../../spaces/application/spaces_providers.dart';

/// The open space's double-entry books up to today, following every change
/// to its records: a view over its stored journal (decision 0018, stage 4),
/// and nothing else (see [Books.of]).
final booksProvider = FutureProvider<Books>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final to = today.addDays(1).startInstant;
  // What only a business keeps posts by the open space's kind: noted when
  // the space opens by `noteSpaceKind`, a job, not here (DB-17).
  final journal = await ref
      .watch(journalRepositoryProvider)
      .entries(converter: ref.watch(currencyConverterProvider), live: true);
  // Followed as before: the books refresh when categories change.
  await ref.watch(categoriesProvider.future);
  return Books.of(
    const [],
    accounts: const [],
    categories: const {},
    journal: [
      for (final e in journal)
        if (e.at.isBefore(to)) e,
    ],
  );
});

/// Notes whether the open space is a business, which what only a business
/// keeps posts by, as it always did, even on an older database never
/// marked with its kind ([BooksAdjustmentsJournal.noteActiveSpace]).
/// Writes only when it changed.
///
/// A job (`LedgerJobs`): it runs when the app opens a space, never while
/// the books read (DB-17).
Future<void> noteSpaceKind(ProviderReader read) =>
    BooksAdjustmentsJournal.noteActiveSpace(
      read(appDatabaseProvider),
      read(activeSpaceProvider).kind,
    );
