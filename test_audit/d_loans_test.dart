// Audit D: loans, Fuliza visibility and Borrowed. Each test asserts the
// CORRECT behaviour, so a failure proves the defect. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/fuliza_tracking.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';

import '../test/helpers/fuliza_audit.dart' as h;

void main() {
  group('D14 Fuliza owed the journal holds is hidden from what M-Pesa is '
      'worth', () {
    // No Fuliza message at all: 140 held, a 280 payment leaves 0. The walk
    // (and journal) hold Fuliza owed 141.40 inferred from the balances.
    final entries = [
      h.msg(
        1,
        h.eat(2026, 10, 16, 9),
        h.kes(140),
        into: true,
        kind: TransactionKind.received,
        balance: h.kes(140),
      ),
      h.msg(2, h.eat(2026, 10, 16, 10), h.kes(280), balance: 0),
    ];
    // Not adopted (owner, 20 Dec 2026): with no Fuliza message in the last
    // three months of records, Fuliza is not tracked in any way, so owed
    // worked out from balances alone never counts. Kept as the reviewer
    // wrote it.
    test(
      'readJournal shows Fuliza only once a Fuliza message is stored, so '
      'a balance-inferred debt never reaches heldAt / On hand / net worth',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final acc = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'M-Pesa',
                type: AccountType.mpesa,
                openingDate: DateTime.utc(2026),
              ),
            );
        for (final e in entries) {
          await db
              .into(db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  accountId: acc,
                  occurredAt: e.occurredAt,
                  amountMinor: e.amountMinor,
                  direction: e.direction,
                  kind: Value(e.kind),
                  source: TransactionSource.sms,
                  balanceAfterMinor: Value(e.balanceAfterMinor),
                ),
              );
        }
        final seen = await fulizaSeenIn(db); // what readJournal uses
        final journal = JournalBalances.ofRecords([
          h.mpesa,
        ], entries).withFuliza(shown: seen /* && tracked (on) */);
        final at = h.eat(2026, 10, 17);
        expect(
          JournalBalances.ofRecords([
            h.mpesa,
          ], entries).fulizaOwedAt(h.mpesa, at: at),
          14140,
          reason: 'the postings do hold the debt',
        );
        expect(
          journal.heldAt(h.mpesa, at: at),
          -14140,
          reason: 'M-Pesa is worth 141.40 below zero',
        );
      },
    );
  });

  // Not adopted (owner, 20 Dec 2026): unfiled money in from a bank in a
  // business space stays sales, so real customer payments never drop out
  // of turnover. Kept as the reviewer wrote it.
  test('D15 (PF-01 residual) a bank-credited loan in a business space is '
      'not income', () {
    final disbursement = LedgerEntry(
      id: 1,
      accountId: 2,
      occurredAt: h.eat(2026, 10, 5),
      amountMinor: h.kes(200000),
      direction: TransactionDirection.inflow,
      kind: TransactionKind.bank,
    );
    expect(
      roleOf(disbursement),
      isNot(LedgerRole.income),
      reason: 'unfiled money in must wait for review, not raise turnover',
    );
  });

  test('D16 Borrowed in the journal never goes debit for a loan owed from '
      'before the records', () {
    // A bank loan of 100,000 taken before the records; one repayment
    // message of 10,000 (kind loanRepayment).
    final r = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: h.eat(2026, 10, 5),
      amountMinor: h.kes(10000),
      direction: TransactionDirection.outflow,
      kind: TransactionKind.loanRepayment,
      balanceAfterMinor: h.kes(5000),
    );
    final j = h.journal([r]);
    final borrowed = -h.posted(j, BookAccount.borrowed); // credit positive
    expect(
      borrowed,
      greaterThanOrEqualTo(0),
      reason:
          'a liability with a debit balance is an asset that does not '
          'exist (no opening for Borrowed; register says 90,000 owed)',
    );
  });
}
