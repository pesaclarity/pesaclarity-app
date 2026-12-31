import 'package:pesaclarity/src/domain/books/books.dart' show BookCategory;
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/hours/hours.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_queries.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_figures.dart';
import 'package:pesaclarity/src/domain/wrapped/year_ledger.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';

/// One M-Pesa line that opened empty long ago: what the made-up records
/// of the Your year tests sit on.
final wrapMpesa = AccountOpening(
  id: 1,
  type: AccountType.mpesa,
  openingBalanceMinor: 0,
  openingDate: DateTime.utc(2000),
);

const wrapPersonal = (
  id: personalSpaceId,
  name: 'Personal',
  kind: SpaceKind.personal,
);

const wrapStudio = (
  id: 'studio',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

/// The shared query layer over [history], with the journal posted from it
/// as the app posts it ([postJournal]): the same layer Home, Insights and
/// the reports read.
LedgerQueries wrapQueries(
  List<LedgerEntry> history, {
  List<AccountOpening>? accounts,
  Map<int, BookCategory> categories = const {},
}) {
  final opened = accounts ?? [wrapMpesa];
  final sorted = [...history]
    ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  final journal = postJournal(
    accounts: opened,
    history: sorted,
    categories: categories,
  );
  return LedgerQueries(
    LedgerSnapshot(
      generation: 0,
      journal: JournalBalances(journal),
      books: journal,
    ),
    history: sorted,
    accounts: opened,
  );
}

/// [history]'s figures over `[from, to)`, read as Your year reads them.
YearFigures wrapFigures(
  List<LedgerEntry> history, {
  required CalendarDate from,
  required CalendarDate to,
  List<LedgerEntry>? parts,
  Map<int, String> categoryKeys = const {},
  List<AccountOpening>? accounts,
}) {
  final queries = wrapQueries(history, accounts: accounts);
  return YearFigures.of(
    parts ?? history,
    ledger: YearLedger.read(
      queries,
      history,
      spaceId: personalSpaceId,
      from: from,
      to: to,
    ),
    coverage: YearCoverage.of(
      [for (final e in history) e.date],
      from: from,
      to: to,
    ),
    journal: queries.journal,
    categoryKeys: categoryKeys,
  );
}

/// [year]'s story of [history] in [space], as the app reads it.
YearReview wrapReview(
  List<LedgerEntry> history, {
  required int year,
  required CalendarDate today,
  WrapSpace space = wrapPersonal,
  Map<int, String> categoryKeys = const {},
  List<AccountOpening>? accounts,
  Iterable<HourEntry> hours = const [],
  Iterable<WrapInvoice> invoices = const [],
  int sales = 0,
  List<WrapBusinessLine> businesses = const [],
  ({int now, int before}) businessIncomeMinor = (now: 0, before: 0),
  String? name,
  Map<int, BookCategory> categories = const {},
}) {
  final sorted = [...history]
    ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  return YearReview.read(
    wrapQueries(sorted, accounts: accounts, categories: categories),
    history: sorted,
    space: space,
    year: year,
    today: today,
    categoryKeys: categoryKeys,
    hours: hours,
    invoices: invoices,
    sales: sales,
    businesses: businesses,
    businessIncomeMinor: businessIncomeMinor,
    name: name,
  );
}
