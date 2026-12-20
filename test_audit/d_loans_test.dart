// Audit D: loans, Fuliza visibility and Borrowed. Each test asserts the
// CORRECT behaviour, so a failure proves the defect. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/fuliza_tracking.dart';
import 'package:pesaclarity/src/data/repositories/message_links.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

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

    test('"Track Fuliza" off hides a real liability from net position', () {
      final withMessage = [
        h.msg(1, h.eat(2026, 10, 3, 9), h.kes(1000), balance: 0),
        h.draw(
          2,
          h.eat(2026, 10, 3, 9, 0, 20),
          h.kes(1000),
          h.kes(10),
          owed: h.kes(1010),
        ),
      ];
      final hidden = JournalBalances.ofRecords([
        h.mpesa,
      ], withMessage).withFuliza(shown: false);
      expect(
        hidden.heldAt(h.mpesa, at: h.eat(2026, 10, 4)),
        -h.kes(1010),
        reason: 'display may hide Fuliza, net position must not',
      );
    });
  });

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

  test(
    'D17 interest a lender\'s own balances prove is never recognised',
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
      Future<int> repay(int day, int amount, int owedAfter) async {
        final id = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: acc,
                occurredAt: DateTime.utc(2026, 10, day, 9),
                amountMinor: amount,
                direction: TransactionDirection.outflow,
                kind: const Value(TransactionKind.loanRepayment),
                source: TransactionSource.sms,
                counterpartyName: const Value('Test Lender'),
                owedAfterMinor: Value(owedAfter),
              ),
            );
        await linkLoanRepayment(db, id);
        return id;
      }

      // Message 1: paid 10,000, 100,000 left. Message 2 a month later: paid
      // 10,000, 91,500 left. Only 8,500 came off: 1,500 interest/fees.
      await repay(1, 1000000, 10000000);
      final second = await repay(31, 1000000, 9150000);
      final debts = await DriftDebtsRepository(db)
          .debts(today: CalendarDate(2026, 11, 1));
      expect(
        debts.single.balanceMinor,
        9150000,
        reason:
            'register follows '
            'the lender',
      );
      final entries = await DriftTransactionsRepository(
        db,
      ).ledgerEntries(from: DateTime.utc(2026, 10), to: DateTime.utc(2026, 11));
      final e = entries.singleWhere((x) => x.id == second);
      expect(
        interestOf(e),
        150000,
        reason:
            '1,500 interest proven by the lender\'s balances; the app '
            'takes all 10,000 as principal, so Borrowed (journal) and the '
            'register disagree by 1,500 and expenses miss it',
      );
    },
  );
}
