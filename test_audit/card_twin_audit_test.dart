// Audit area A: card payment in another currency merged with an unrelated
// local payment by a 10% amount tolerance. Synthetic data only. The test
// asserts the CORRECT behaviour; a failure proves the defect.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

void main() {
  test('A12 a dollar card payment and a different shilling card payment at '
      'another merchant 10 minutes later are two payments', () async {
    final db = openTestDatabase();
    const converter = CurrencyConverter(
      base: 'KES',
      ownRates: {'USD': 1 / 129},
    );
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Standard Chartered',
            type: AccountType.bank,
            openingDate: eat(2026, 10, 1),
            institutionId: const Value('standard_chartered'),
          ),
        );
    TransactionsCompanion card(
      DateTime at,
      int amount,
      String currency,
      String shop,
      String hash,
    ) => TransactionsCompanion.insert(
      accountId: account,
      occurredAt: at,
      amountMinor: amount,
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.bank),
      currency: Value(currency),
      source: TransactionSource.sms,
      messageHash: Value(hash),
      counterpartyName: Value(shop),
      dedupeKey: Value('|$amount|${at.toIso8601String()}'),
    );
    final repo = DriftTransactionsRepository(db, converter: converter);
    // USD 12.99 online (about KES 1,676), then KES 1,700 at a local shop.
    await repo.addNew([
      card(eat(2026, 11, 10, 9), 1299, 'USD', 'EXAMPLE STREAMING', 'h1'),
    ]);
    await repo.addNew([
      card(eat(2026, 11, 10, 9, 10), kes(1700), 'KES', 'EXAMPLE SHOP', 'h2'),
    ]);
    final rows = await db.select(db.transactions).get();
    // ignore: avoid_print
    print(
      'A12: ${[for (final r in rows) (r.amountMinor, r.currency, r.counterpartyName, r.fxRateMicros)]}',
    );
    expect(rows, hasLength(2));
    await db.close();
  });
}
