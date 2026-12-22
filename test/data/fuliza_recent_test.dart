// Fuliza is tracked only while a Fuliza draw or repayment is among the last
// three months of a space's records, counted back from the newest (owner,
// 20 Dec 2026). Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/fuliza_tracking.dart';

import '../helpers/test_app.dart';

DateTime eat(int y, int m, int d, [int h = 9]) =>
    DateTime.utc(y, m, d, h).subtract(const Duration(hours: 3));

void main() {
  late AppDatabase db;
  late int mpesa;

  setUp(() async {
    db = openTestDatabase();
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> add(DateTime at, TransactionKind kind, {bool inflow = false}) =>
      db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: mpesa,
              occurredAt: at,
              amountMinor: 100000,
              direction: inflow
                  ? TransactionDirection.inflow
                  : TransactionDirection.outflow,
              kind: Value(kind),
              source: TransactionSource.sms,
            ),
          );

  test('no records, or no Fuliza message: not seen', () async {
    expect(await fulizaSeenIn(db), isFalse);
    await add(eat(2026, 11, 1), TransactionKind.till);
    expect(await fulizaSeenIn(db), isFalse);
  });

  test('a draw older than three months before the newest record is not '
      'seen; one within them is', () async {
    await add(eat(2026, 7, 31), TransactionKind.fulizaDraw, inflow: true);
    await add(eat(2026, 11, 1), TransactionKind.till);
    expect(await fulizaSeenIn(db), isFalse);
    expect((await readFulizaTracking(db)).shown, isFalse);

    // On the first day of the three months it counts.
    await add(eat(2026, 8, 1, 0), TransactionKind.fulizaRepayment);
    expect(await fulizaSeenIn(db), isTrue);
  });

  test('the window follows the newest record, not the clock', () async {
    await add(eat(2025, 3, 10), TransactionKind.fulizaDraw, inflow: true);
    await add(eat(2025, 4, 2), TransactionKind.till);
    expect(await fulizaSeenIn(db), isTrue);
    // A newer record moves it on.
    await add(eat(2025, 9, 2), TransactionKind.till);
    expect(await fulizaSeenIn(db), isFalse);
  });
}
