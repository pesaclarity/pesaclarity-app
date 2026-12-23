// Lineage L1 (personal): one economic fact, savings interest, is held twice:
// as savings_readings (the Savings screen and the M-Pesa family's "returns
// this month" settle them into `interestMinor`, savings_account.dart:253,
// mpesa_family_providers.dart:68-74) and as an income transaction that
// `_settle` (savings_links.dart:1221-1300) writes for Home, Insights, the
// journal and tax. Nothing ties the two after the write: when the person
// says the interest row was not interest (files it as a move of their own),
// Home and Insights drop it and the Savings screen keeps reporting it.
//
// Correct behaviour: for the same account and month, the interest the
// Savings screen reports equals the interest income the journal recognises.
//
// Synthetic: 30,000 paid into a Chumz account in Aug-Oct (messages), typed
// balances of 30,000 on 1 Nov and 30,150 on 20 Nov (150 interest).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/application/mpesa_family_providers.dart';

import '../helpers/test_app.dart';

void main() {
  final november = YearMonth(2026, 11);

  Future<({int accountId, AppDatabase db})> seed() async {
    final db = openTestDatabase();
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 8),
            institutionId: const Value('mpesa'),
          ),
        );
    await DriftTransactionsRepository(db).addNew([
      for (final month in [8, 9, 10])
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: DateTime.utc(2026, month, 26, 6),
          amountMinor: 1000000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          source: TransactionSource.sms,
          counterpartyKind: const Value(PayeeIdentifierKind.paybill),
          counterpartyValue: const Value('NABO CAPITAL LTD C2B#CH12345'),
          counterpartyName: const Value('NABO CAPITAL LTD C2B'),
          receiptNo: Value('TKP000000$month'),
          dedupeKey: Value('TKP000000$month|1000000'),
        ),
    ]);
    final savings = DriftSavingsRepository(db);
    final id = (await savings.add(chumz, at: DateTime.utc(2026, 11))).accountId;
    final pocket = (await savings.account(id))!.pockets.single.id;
    await savings.updateBalances(
      id,
      balanceByPocket: {pocket: 3000000},
      at: DateTime.utc(2026, 11, 1, 6),
    );
    await savings.updateBalances(
      id,
      balanceByPocket: {pocket: 3015000},
      at: DateTime.utc(2026, 11, 20, 6),
      // Owner decision (23 Dec 2026): unexplained rise is not interest until confirmed
      gapIsInterest: true,
    );
    await savings.dispose();
    return (accountId: id, db: db);
  }

  Future<int> journalIncome(AppDatabase db) async {
    final entries = await DriftTransactionsRepository(db)
        .ledgerEntries(from: DateTime.utc(2026), to: DateTime.utc(2027));
    return LedgerTotals.of(
      entries,
      from: november.startInstant,
      to: november.endInstant,
      currency: 'KES',
      journal: await JournalRepository(db).read(),
    ).incomeMinor;
  }

  test('control: Savings and Home agree on 150 of interest at first', () async {
    final s = await seed();
    final account = (await DriftSavingsRepository(s.db).account(s.accountId))!;
    expect(earnedIn(account, CalendarDate(2026, 11, 1)), 15000);
    expect(await journalIncome(s.db), 15000);
  });

  test('after the person files the interest row as their own move, the Savings '
      "screen's interest still equals the income Home recognises", () async {
    final s = await seed();
    final db = s.db;
    final transfer = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example own move',
            type: CategoryType.transfer,
          ),
        );
    // The interest row the typed balance made.
    final row =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.accountId.equals(s.accountId) &
                  t.source.equalsValue(TransactionSource.manual) &
                  t.categoryOverrideId.isNotNull() &
                  t.amountMinor.equals(15000),
            ))
            .getSingle();
    await (db.update(db.transactions)..where((t) => t.id.equals(row.id))).write(
      TransactionsCompanion(categoryOverrideId: Value(transfer)),
    );

    final account = (await DriftSavingsRepository(db).account(s.accountId))!;
    final savingsSays = earnedIn(account, CalendarDate(2026, 11, 1));
    final homeSays = await journalIncome(db);
    expect(
      savingsSays,
      homeSays,
      reason:
          'Savings / M-Pesa family "returns this month" ${savingsSays / 100} '
          'vs Home and Insights income ${homeSays / 100}',
    );
    expect(account.interestMinor, homeSays);
  });
}
