// Audit B4 (P0.7): an open difference never ages out of the balance check.
// Audit B: reconciliation, openGaps, the 90-day window, closed periods and
// correction trails, against the stored journal. Synthetic data only.
// Each test asserts the CORRECT behaviour; a failure proves a defect.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';

import '../../helpers/spaces_harness.dart';
import '../../helpers/test_app.dart';

int kes(int s) => s * 100;

Future<int> account(
  AppDatabase db,
  String name,
  AccountType type, {
  required DateTime opened,
  int opening = 0,
}) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: name,
        type: type,
        openingDate: opened,
        openingBalanceMinor: Value(opening),
      ),
    );

Future<int> sms(
  AppDatabase db,
  int accountId,
  DateTime at,
  int amount, {
  int? balance,
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  TransactionSource source = TransactionSource.sms,
}) => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: at,
        amountMinor: amount,
        direction: inflow
            ? TransactionDirection.inflow
            : TransactionDirection.outflow,
        kind: Value(kind),
        source: source,
        balanceAfterMinor: Value(balance),
      ),
    );

void main() {
  group('B4 90-day window', () {
    test('an unresolved difference older than 90 days still shows', () async {
      final db = openTestDatabase();
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 6),
      );
      await sms(
        db,
        bank,
        DateTime.utc(2026, 7, 1, 9),
        kes(100),
        balance: kes(10000),
      );
      // Records say 9,900; the bank says 4,900. Its last message.
      await sms(
        db,
        bank,
        DateTime.utc(2026, 8, 1, 9),
        kes(100),
        balance: kes(4900),
      );
      final c = twoSpaces(
        personal: db,
        other: openTestDatabase(),
        clock: () => DateTime.utc(2026, 12, 20, 9),
      );
      addTearDown(c.dispose);
      final sub = c.listen(balancesOverviewProvider, (_, _) {});
      addTearDown(sub.close);
      final overview = await c.read(balancesOverviewProvider.future);
      final row = overview.byId(bank)!;
      final journal = JournalRepository(db);
      final ns = (await journal.balances())[(BookAccount.notYetSorted, 'KES')];
      expect(ns, -kes(5000), reason: 'the journal still holds the gap');
      expect(
        row.check.status,
        isNot(BalanceStatus.matches),
        reason:
            'latest balance is 5,000 off, but status is '
            '${row.check.status.name}, needsALook=${row.check.needsALook}',
      );
    });
  });
}
