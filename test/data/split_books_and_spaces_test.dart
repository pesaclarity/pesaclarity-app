// Split payments in the books and across spaces, on real databases: the
// journal posts one line per part and balances, and a part in another
// space counts there, as a payment of its own, and only there. Made-up
// names and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/split_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/split/split_payment.dart';
import 'package:pesaclarity/src/features/split/application/split_providers.dart';

void main() {
  late AppDatabase personal;
  late AppDatabase shop;
  late int account;
  late int housing;
  late int utilities;
  final from = DateTime.utc(2026, 12);
  final to = DateTime.utc(2027);

  Future<int> category(AppDatabase db, String key) async => (await (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingle()).id;

  setUp(() async {
    personal = AppDatabase(NativeDatabase.memory());
    shop = AppDatabase(NativeDatabase.memory());
    account = await personal
        .into(personal.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
    housing = await category(personal, 'rent');
    utilities = await category(personal, 'utilities');
  });

  tearDown(() async {
    await personal.close();
    await shop.close();
  });

  Future<int> payment(int amount, {int fee = 3000}) =>
      DriftTransactionsRepository(personal).add(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 12, 3, 9),
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          feeMinor: Value(fee),
          source: TransactionSource.sms,
          counterpartyName: const Value('Sample Apartments'),
          messageHash: Value('hash-$amount'),
        ),
      );

  SplitActions actions() => SplitActions(
    SplitRepository(personal),
    DriftSpaceMoveRepository(
      personal,
      (_) async => (shop, false),
      nameOf: (id) async => id == personalSpaceId ? 'Personal' : 'Stall',
    ),
  );

  JournalEntry entryOf(List<JournalEntry> all, int id) => all.lastWhere(
    (e) => e.source == JournalSource.transaction && e.sourceId == id,
  );

  int lineOf(JournalEntry e, BookAccount account) => e.lines
      .where((l) => l.account == account)
      .fold(0, (sum, l) => sum + l.amountMinor);

  Future<int> spending(AppDatabase db) async {
    final entries = await DriftTransactionsRepository(db)
        .ledgerEntries(from: from, to: to);
    return LedgerTotals.of(
      entries,
      from: from,
      to: to,
      journal: await JournalRepository(db).read(),
    ).spendingMinor;
  }

  Future<int> byCategory(AppDatabase db) async => [
    for (final e in await DriftTransactionsRepository(
      db,
    ).categoryEntries(from: from, to: to))
      if (roleOf(e) == LedgerRole.spending) e.amountMinor,
  ].fold<int>(0, (a, b) => a + b);

  test(
    'the journal posts a split payment one line per part, balanced',
    () async {
      final id = await payment(3000000);
      final whole = entryOf(await JournalRepository(personal).entries(), id);
      expect(lineOf(whole, BookAccount.uncategorisedSpending), 3000000);

      await actions().save(id, [
        TransactionPart(amountMinor: 2500000, categoryId: housing),
        TransactionPart(amountMinor: 500000, categoryId: utilities),
      ]);
      final all = await JournalRepository(personal).entries();
      final split = entryOf(all, id);
      expect(split.isBalanced, isTrue);
      expect(
        lineOf(split, BookAccount.category(housing, income: false)),
        2500000,
      );
      expect(
        lineOf(split, BookAccount.category(utilities, income: false)),
        500000,
      );
      expect(lineOf(split, BookAccount.uncategorisedSpending), 0);
      expect(lineOf(split, BookAccount.fees), 3000);
      expect(lineOf(split, BookAccount.money(account)), -3003000);
      expect(all.every((e) => e.isBalanced), isTrue);
      expect(await spending(personal), 3000000);

      // Undone, it posts whole again.
      await actions().undo(id);
      final again = entryOf(await JournalRepository(personal).entries(), id);
      expect(lineOf(again, BookAccount.uncategorisedSpending), 3000000);
    },
  );

  test('a part in another space counts there and only there', () async {
    final id = await payment(3000000);
    await actions().save(id, [
      TransactionPart(amountMinor: 2500000, categoryId: housing),
      TransactionPart(
        amountMinor: 500000,
        categoryId: utilities,
        spaceId: 'stall',
      ),
    ]);

    // The stall has the part, as a payment on the owner's account.
    final there = await shop.select(shop.transactions).get();
    expect(there.map((t) => t.amountMinor), [500000]);
    expect(there.single.linkedSpaceId, personalSpaceId);

    // Personal keeps the rest: by category, in totals and in its books.
    expect(await byCategory(personal), 2500000);
    expect(await spending(personal), 2500000);
    expect(await byCategory(shop), 500000);
    expect(await spending(shop), 500000);

    final books = await JournalRepository(personal).entries();
    expect(books.every((e) => e.isBalanced), isTrue);
    final entry = entryOf(books, id);
    final held = (await (personal.select(
      personal.accounts,
    )..where((a) => a.type.equalsValue(AccountType.heldForSpace))).getSingle());
    expect(held.linkedSpaceId, 'stall');
    expect(lineOf(entry, BookAccount.heldForSpace(held.id)), 500000);
    expect(lineOf(entry, BookAccount.money(account)), -3003000);
    // The account still moved by the whole payment.
    final read = await DriftTransactionsRepository(personal)
        .ledgerEntries(from: from, to: to);
    expect(read.single.amountMinor, 3000000);

    // Back in Personal: the stall's copy goes.
    await actions().save(id, [
      TransactionPart(amountMinor: 2500000, categoryId: housing),
      TransactionPart(amountMinor: 500000, categoryId: utilities),
    ]);
    expect(await shop.select(shop.transactions).get(), isEmpty);
    expect(await spending(personal), 3000000);

    await actions().save(id, [
      TransactionPart(amountMinor: 2500000, categoryId: housing),
      TransactionPart(
        amountMinor: 500000,
        categoryId: utilities,
        spaceId: 'stall',
      ),
    ]);
    await actions().undo(id);
    expect(await shop.select(shop.transactions).get(), isEmpty);
    expect(await spending(personal), 3000000);
  });

  test('splitIntoParts leaves a part with no Held for account here', () {
    final e = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: from,
      amountMinor: 100,
      direction: TransactionDirection.outflow,
      kind: TransactionKind.paybill,
    );
    PartCategory cat(int id) => (
      categoryId: id,
      subcategoryId: null,
      type: CategoryType.expense,
      isDailySpending: false,
    );
    final parts = {
      1: [
        const TransactionPart(amountMinor: 60, categoryId: 1),
        const TransactionPart(amountMinor: 40, categoryId: 2, spaceId: 's'),
      ],
    };
    expect(splitIntoParts([e], parts, cat).map(roleOf), [
      LedgerRole.spending,
      LedgerRole.spending,
    ]);
    expect(
      splitIntoParts([e], parts, cat, heldForOf: (_, _) => 9).map(roleOf),
      [LedgerRole.spending, LedgerRole.betweenSpaces],
    );
  });
}
