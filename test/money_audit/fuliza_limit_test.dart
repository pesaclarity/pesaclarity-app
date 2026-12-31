// HX-51 (doc 27 §1.4): a Fuliza message that states a credit limit never
// turns the limit into debt, cash or a transaction. Read through the app:
// the messages go through the reader into the database, and Debts,
// Balances and the shared query layer are read from the app's providers.
//
// The genuine 29 Dec 2026 sequence (D-26) states "Available Fuliza M-PESA
// limit is Ksh 5000.00" in its repayment. A synthetic copy of that
// repayment in the same wording states a limit of Ksh 50000.00, so a limit
// read as money could not hide inside the other figures.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_queries_providers.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../helpers/test_app.dart';
import 'fuliza_sequence_messages.dart' as dec29;

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final mpesa = [institutionCatalogue.singleWhere((i) => i.id == 'mpesa')];

  setUp(() {
    db = openTestDatabase();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 30, 6)),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> read(List<SmsMessage> messages) => SmsIngestor(
    accounts: DriftAccountsRepository(db),
    transactions: DriftTransactionsRepository(db),
    reviewInbox: DriftReviewInboxRepository(
      db,
      clock: () => DateTime.utc(2026, 12, 30),
    ),
  ).ingest(messages, mpesa);

  Future<T> watch<T>(ProviderListenable<Future<T>> p) async {
    container.listen(p, (_, _) {});
    return container.read(p);
  }

  /// Checks that nothing anywhere is [limitMinor]: no transaction, no debt,
  /// no balance; Fuliza owes nothing once repaid; the wallet holds
  /// [walletMinor] and Fuliza lent [borrowedMinor] in December.
  Future<void> expectNoLimit({
    required int limitMinor,
    required int transactions,
    required int walletMinor,
    required int borrowedMinor,
  }) async {
    final rows = await db.select(db.transactions).get();
    expect(rows, hasLength(transactions));
    for (final t in rows) {
      expect(t.amountMinor, isNot(limitMinor), reason: 'no transaction');
      expect(t.balanceAfterMinor, isNot(limitMinor));
      expect(t.owedAfterMinor, isNot(limitMinor), reason: 'not owed');
      expect(t.availableBalanceMinor, isNot(limitMinor), reason: 'not cash');
    }
    expect(await db.select(db.reviewItems).get(), isEmpty);

    // Debts: nothing owed, Fuliza included.
    final debts = await watch(debtsOverviewProvider.future);
    expect(debts.owed.totalMinor, 0);

    // Balances: the wallet holds what M-Pesa printed last; Fuliza owes 0.
    final overview = await watch(balancesOverviewProvider.future);
    final wallet = overview.accounts.singleWhere(
      (a) => a.account.type == AccountType.mpesa,
    );
    expect(wallet.walletMinor, walletMinor);
    expect(wallet.fulizaOwedMinor, 0);
    for (final a in overview.accounts) {
      expect(a.heldMinor, isNot(limitMinor), reason: a.account.name);
    }

    // The shared query layer: debt, borrowing and money in.
    final queries = await watch(ledgerQueriesProvider.future);
    final space = container.read(activeSpaceIdProvider);
    final december = FinancialScope.month(space, YearMonth(2026, 12));
    expect(queries.debt(december, registers: const LoanRegisters()).value, 0);
    final totals = queries.totals(december).value;
    expect(totals.borrowingMinor, borrowedMinor);
    expect(totals.incomeMinor, 0);
    expect(
      totals.moneyInMinor,
      dec29.kes(2900),
      reason: 'the money in, never the limit',
    );
  }

  test('the 29 Dec sequence: its Ksh 5000.00 limit is no debt, cash or '
      'transaction', () async {
    await read(dec29.sequence());
    await expectNoLimit(
      limitMinor: dec29.kes(5000),
      transactions: 6,
      walletMinor: dec29.kes(1498, 5),
      borrowedMinor: dec29.kes(407),
    );
  });

  test('a repayment stating a Ksh 50000.00 limit, with nothing borrowed in '
      'the records: still no debt, cash or transaction from it', () async {
    final repaid = dec29.repaid(dec29.eat(16, 16, 40));
    await read([
      dec29.moneyIn(),
      dec29.mpesa(
        repaid.body.replaceFirst('Ksh 5000.00', 'Ksh 50000.00'),
        repaid.receivedAt,
      ),
    ]);
    await expectNoLimit(
      limitMinor: dec29.kes(50000),
      transactions: 2,
      walletMinor: dec29.kes(2028, 88),
      borrowedMinor: 0,
    );
  });
}
