// Phase 2, L-9: "Same payment" on a card payment with no rate for its day
// and its account's debit keeps one payment, the debit's amount, with the
// card's kept on it; the debit goes to Recently deleted, and Undo brings
// both back as they were. Made-up accounts and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exact_rate.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late TransactionEdits edits;
  late JournalRepository journal;
  late int bank;
  final now = DateTime.utc(2026, 12, 10, 9);

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    edits = TransactionEdits(db, transactions, clock: () => now);
    journal = JournalRepository(db, clock: () => now);
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Test bank',
            type: AccountType.bank,
            openingDate: eat(2026, 1, 1),
            openingBalanceMinor: Value(kes(10000)),
          ),
        );
  });
  tearDown(() => db.close());

  Future<int> add(int minor, String currency, int minute) => transactions.add(
    TransactionsCompanion.insert(
      accountId: bank,
      occurredAt: eat(2026, 12, 9, 21, minute),
      amountMinor: minor,
      currency: Value(currency),
      direction: TransactionDirection.outflow,
      source: TransactionSource.sms,
      counterpartyName: const Value('Test shop'),
    ),
  );

  Future<TransactionRecord?> row(int id) => (db.select(
    db.transactions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<Map<String, int>> held() async {
    await journal.sync();
    return {
      for (final MapEntry(key: (account, currency), :value)
          in (await journal.balances()).entries)
        if (account == BookAccount.money(bank)) currency: value,
    };
  }

  test('Same payment keeps the card payment at the debit amount, exactly, '
      'and the debit waits in Recently deleted', () async {
    final card = await add(1549, 'USD', 4);
    final debit = await add(kes(2050), 'KES', 6);

    final deleted = await edits.sameCardPayment(card, debit);
    expect(deleted, isNotNull);
    expect(await row(debit), isNull);
    final kept = await edits.watchDeleted().first;
    expect([for (final k in kept) k.deleted.row.id], [debit]);

    final merged = (await row(card))!;
    expect((merged.amountMinor, merged.currency), (1549, 'USD'));
    expect(merged.fxRateCurrency, 'KES');
    final rate = ExactRate.fromAmounts(
      fromMinor: kes(2050),
      fromCurrency: 'KES',
      toMinor: 1549,
      toCurrency: 'USD',
    )!;
    expect(
      (merged.fxRateNum, merged.fxRateDen),
      (rate.numerator, rate.denominator),
    );
    // The money left once: the account is down by the debit's amount, to
    // the cent, and nothing is left in dollars.
    final after = await held();
    expect(after['KES'], kes(10000) - kes(2050));
    expect(after['USD'] ?? 0, 0);

    final history = await edits.historyOf(card);
    expect(history.single.source, 'same_payment');
  });

  test('Undo brings the debit back and takes the rate off the card '
      'payment', () async {
    final card = await add(1549, 'USD', 4);
    final debit = await add(kes(2050), 'KES', 6);
    final before = await held();

    final deleted = (await edits.sameCardPayment(card, debit))!;
    expect(await edits.restore(deleted), isTrue);
    expect(await edits.undoEdit(card), isTrue);

    expect(await row(debit), isNotNull);
    final back = (await row(card))!;
    expect(
      (back.fxRateCurrency, back.fxRateMicros, back.fxRateNum),
      (null, null, null),
    );
    expect(await held(), before);
  });

  test('two rows that are not a card payment and its debit are left as '
      'they are', () async {
    final a = await add(kes(2050), 'KES', 4);
    final b = await add(kes(2050), 'KES', 6);
    expect(await edits.sameCardPayment(a, b), isNull);
    expect(await row(a), isNotNull);
    expect(await row(b), isNotNull);
  });
}
