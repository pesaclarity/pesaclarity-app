// A12, owner decision (23 Dec 2026): a card payment in another currency
// and its bank debit are one payment when both print the same reference,
// whatever margin the bank took, or when the debit is the card amount at
// the day's rate to the cent. Otherwise both stay and are asked about.
// Synthetic account, merchants, references and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  // One shilling buys 1/129 of a dollar: USD 50.00 is KES 6,450.00.
  const converter = CurrencyConverter(base: 'KES', ownRates: {'USD': 1 / 129});
  late AppDatabase db;
  late DriftTransactionsRepository repo;
  late int kcb;

  setUp(() async {
    db = openTestDatabase();
    repo = DriftTransactionsRepository(db, converter: converter);
    kcb = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'KCB',
            type: AccountType.bank,
            openingDate: eat(2026, 10, 1),
            institutionId: const Value('kcb'),
          ),
        );
  });
  tearDown(() => db.close());

  TransactionsCompanion sms(
    DateTime at,
    int amount,
    String currency,
    String hash, {
    String? reference,
    String? name,
  }) => TransactionsCompanion.insert(
    accountId: kcb,
    occurredAt: at,
    amountMinor: amount,
    direction: TransactionDirection.outflow,
    kind: const Value(TransactionKind.bank),
    currency: Value(currency),
    source: TransactionSource.sms,
    messageHash: Value(hash),
    readBy: const Value('0.3.0 kcb@0.3.1'),
    receiptNo: Value(reference),
    counterpartyName: Value(name),
  );

  test('the same reference merges them, with the bank\'s 3% margin', () async {
    // USD 50.00 (KES 6,450.00 at the day's rate); KCB took KES 6,643.50,
    // 193.50 (3%) more, and both print FT26314CARD1.
    await repo.addNew([
      sms(
        eat(2026, 11, 10, 9),
        5000,
        'USD',
        'h1',
        reference: 'FT26314CARD1',
        name: 'EXAMPLE STREAMING',
      ),
    ]);
    await repo.addNew([
      sms(
        eat(2026, 11, 10, 9, 40),
        664350,
        'KES',
        'h2',
        reference: 'ft26314card1 ',
      ),
    ]);
    final [row] = await db.select(db.transactions).get();
    expect((row.currency, row.amountMinor), ('USD', 5000));
    expect(row.counterpartyName, 'EXAMPLE STREAMING');
    expect(row.twinMessageHash, 'h2');
    // The rate got: 5,000 US cents for 664,350 KES cents, one shilling
    // buying 0.007526 of a dollar (5000 / 664350 x 100, in millionths).
    expect(row.fxRateCurrency, 'KES');
    expect(row.fxRateMicros, 7526);
  });

  test('references that differ are two payments, even at the exact '
      'rate', () async {
    await repo.addNew([
      sms(eat(2026, 11, 10, 9), 5000, 'USD', 'h1', reference: 'FT26314CARD1'),
    ]);
    await repo.addNew([
      sms(
        eat(2026, 11, 10, 9, 5),
        kes(6450),
        'KES',
        'h2',
        reference: 'FT26314CARD2',
      ),
    ]);
    expect(await db.select(db.transactions).get(), hasLength(2));
  });

  test('without references, the same 3% margin is two rows', () async {
    await repo.addNew([sms(eat(2026, 11, 10, 9), 5000, 'USD', 'h1')]);
    await repo.addNew([sms(eat(2026, 11, 10, 9, 5), 664350, 'KES', 'h2')]);
    expect(await db.select(db.transactions).get(), hasLength(2));
  });

  test('without references, exactly the day\'s amount merges', () async {
    await repo.addNew([sms(eat(2026, 11, 10, 9), 5000, 'USD', 'h1')]);
    await repo.addNew([sms(eat(2026, 11, 10, 9, 5), kes(6450), 'KES', 'h2')]);
    final [row] = await db.select(db.transactions).get();
    expect((row.currency, row.amountMinor), ('USD', 5000));
  });
}
