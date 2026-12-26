// Fuliza audit helpers: synthetic M-Pesa messages and journal sums.
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_terms.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

/// A UTC instant for a Nairobi wall-clock time (EAT is UTC+3).
DateTime eat(int y, int m, int d, [int h = 12, int min = 0, int s = 0]) =>
    DateTime.utc(y, m, d, h - 3, min, s);

int kes(num shillings) => (shillings * 100).round();

final mpesa = AccountOpening(
  id: 1,
  type: AccountType.mpesa,
  openingBalanceMinor: 0,
  openingDate: eat(2026, 10, 1, 0),
);

LedgerEntry msg(
  int id,
  DateTime at,
  int amount, {
  bool into = false,
  TransactionKind kind = TransactionKind.till,
  int? balance,
  int fee = 0,
  int? owed,
  TransactionSource source = TransactionSource.sms,
  String? note,
  int accountId = 1,
  int? categoryId,
  CategoryType? categoryType,
  String? receipt,
}) => LedgerEntry(
  id: id,
  accountId: accountId,
  occurredAt: at,
  amountMinor: amount,
  direction: into ? TransactionDirection.inflow : TransactionDirection.outflow,
  kind: kind,
  feeMinor: fee,
  balanceAfterMinor: balance,
  owedAfterMinor: owed,
  source: source,
  note: note,
  categoryId: categoryId,
  categoryType: categoryType,
  receiptNo: receipt,
);

LedgerEntry draw(
  int id,
  DateTime at,
  int amount,
  int fee, {
  int? owed,
  String? receipt,
}) => msg(
  id,
  at,
  amount,
  into: true,
  kind: TransactionKind.fulizaDraw,
  fee: fee,
  owed: owed,
  receipt: receipt,
);

LedgerEntry repayment(
  int id,
  DateTime at,
  int amount, {
  int? balance,
  int? owed,
  TransactionSource source = TransactionSource.sms,
  String? receipt,
}) => msg(
  id,
  at,
  amount,
  kind: TransactionKind.fulizaRepayment,
  balance: balance,
  owed: owed,
  source: source,
  receipt: receipt,
);

List<JournalEntry> journal(
  List<LedgerEntry> entries, {
  AccountOpening? account,
  FulizaRules? rules,
}) => postJournal(
  accounts: [account ?? mpesa],
  history: entries,
  categories: const {},
  fulizaRules: rules,
);

/// Sum of postings to [account] (debit positive) in [entries], optionally
/// only those dated in `[from, to)`.
int posted(
  List<JournalEntry> entries,
  BookAccount account, {
  DateTime? from,
  DateTime? to,
}) {
  var sum = 0;
  for (final e in entries) {
    if (from != null && e.at.isBefore(from)) continue;
    if (to != null && !e.at.isBefore(to)) continue;
    for (final l in e.lines) {
      if (l.account == account) sum += l.amountMinor;
    }
  }
  return sum;
}

/// Fuliza owed (credit balance, positive) after all entries.
int owedIn(List<JournalEntry> j) =>
    -posted(j, BookAccount.fulizaOwed(mpesa.id));

int chargesIn(List<JournalEntry> j, {DateTime? from, DateTime? to}) =>
    posted(j, BookAccount.fulizaCharges, from: from, to: to);

int notYetSortedIn(List<JournalEntry> j) => posted(j, BookAccount.notYetSorted);

/// What balance-difference entries (unexplained gaps) put in Not yet sorted
/// (credit positive = money appeared, debit positive = money vanished).
int gapsPosted(List<JournalEntry> j) {
  var sum = 0;
  for (final e in j) {
    if (e.source != JournalSource.balanceDifference) continue;
    for (final l in e.lines) {
      if (l.account == BookAccount.notYetSorted) sum += l.amountMinor;
    }
  }
  return sum;
}

/// The opening entry's money line for [accountId].
int openingOf(List<JournalEntry> j, [int accountId = 1]) {
  for (final e in j) {
    if (e.source == JournalSource.opening && e.sourceId == accountId) {
      return e.lines
          .where((l) => l.account == BookAccount.money(accountId))
          .fold(0, (s, l) => s + l.amountMinor);
    }
  }
  return 0;
}
