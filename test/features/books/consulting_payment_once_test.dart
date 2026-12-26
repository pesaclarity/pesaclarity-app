// DB-4: one client payment linked to a consulting invoice reaches the
// Books once, whatever category the bank line is filed under. Invoice of
// KES 100,000; the client withholds 5,000 and the bank keeps 500, so
// 94,500 lands. Every balance is worked out by hand. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/lin_biz_helpers.dart';

void main() {
  const toMatch = BookAccount.fixed(BookAccountKind.paymentsToMatch);
  const fees = BookAccount.fixed(BookAccountKind.professionalFees);
  const whtCredit = BookAccount.fixed(BookAccountKind.withholdingTaxCredit);

  Future<Map<String, int>> paidOnce(
    Future<int?> Function(AppDatabase db) category,
  ) async {
    final db = await businessDb();
    final repo = ConsultingBillingRepository(db);
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    final invoice = await issueKesInvoice(db);
    final t = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: DateTime.utc(2026, 11, 20, 8),
            amountMinor: 9450000,
            direction: TransactionDirection.inflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(await category(db)),
          ),
        );
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 9450000,
      withheldMinor: 500000,
      bankChargeMinor: 50000,
      transactionId: t,
    );
    final journal = JournalRepository(db, clock: () => linNow);
    await journal.sync();
    expect(await journal.unbalanced(), isEmpty);
    // As after an upgrade from the earlier rule: the linked receipts were
    // remembered without the rule's number, so each is reposted once (a
    // reversal and a new entry). The result must be the same.
    final settings = DriftAppSettingsRepository(db);
    final linked = (await settings.readJson('journal.consultingLinked'))!;
    expect(linked, isNotEmpty);
    await settings.writeJson('journal.consultingLinked', {
      for (final MapEntry(:key, :value) in linked.entries)
        key: '$value'.split(' ').take(2).join(' '),
    });
    await JournalRepository(db, clock: () => linNow).sync();
    expect(await journal.unbalanced(), isEmpty);
    final raw = <String, int>{};
    for (final p in await db.select(db.postings).get()) {
      if (p.currency != 'KES') continue;
      raw[p.account] = (raw[p.account] ?? 0) + p.amountMinor;
    }
    int of(BookAccount a) => raw[a.key] ?? 0;
    return {
      'bank': of(BookAccount.money(bank)),
      'owedToYou': of(BookAccount.owedToYou),
      'paymentsToMatch': of(toMatch),
      'professionalFees': of(fees),
      'whtCredit': of(whtCredit),
      'bankCharges': of(BookAccount.fees),
    };
  }

  // Bank +94,500 once; fees income 100,000 (credit); Owed to you
  // 100,000 − 94,500 − 5,000 − 500 = 0; WHT credit 5,000; charge 500.
  const expected = {
    'bank': 9450000,
    'owedToYou': 0,
    'paymentsToMatch': 0,
    'professionalFees': -10000000,
    'whtCredit': 500000,
    'bankCharges': 50000,
  };

  test('filed as Customer payments', () async {
    expect(
      await paidOnce((db) => ensureCategory(db, customerPaymentsSeed)),
      expected,
    );
  });

  test('filed as Sales', () async {
    expect(
      await paidOnce(
        (db) async => (await (db.select(
          db.categories,
        )..where((c) => c.key.equals(salesCategoryKey))).getSingle()).id,
      ),
      expected,
    );
  });

  test('not filed at all', () async {
    expect(await paidOnce((db) async => null), expected);
  });
}
