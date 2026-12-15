import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Release gate §2: a closed month is never written into, whichever path
// changes the records behind it. October is closed; each path then makes
// an October-dated change. October's balances stay exactly as closed, no
// entry dated in October is recorded after the close, and the change
// lands in the open period (post-forward, owner policy 2026-12-14).
// Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  late int bank;
  late int spend;
  late int invoiceId;
  late int clientId;
  final at = DateTime.utc(2026, 11, 1, 9);
  final now = DateTime.utc(2026, 12, 2, 9);
  final endOfOctober = DateTime.utc(2026, 11);
  final october = CalendarDate(2026, 10, 31);
  late Map<Object, int> closed;
  late int lastBeforeClose;

  Future<int> tx(int minor, TransactionDirection d, {int day = 10}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: DateTime.utc(2026, 10, day, 9),
          amountMinor: minor,
          direction: d,
          source: TransactionSource.manual,
        ),
      );

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => now);
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    await tx(1000000, TransactionDirection.inflow, day: 1);
    spend = await tx(250000, TransactionDirection.outflow);
    clientId = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: clientId,
      amountMinor: 100000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: clientId,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    invoiceId = await repo.draftForPeriod(
      clientId: clientId,
      from: CalendarDate(2026, 10, 1),
      to: october,
      requestId: 'oct',
      at: at,
      reference: 'KES',
    );
    await repo.confirmRates(
      invoiceId,
      fees: RateChoice(
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        source: RateSource.manual,
        effectiveFrom: october,
      ),
      at: at,
    );
    await repo.issue(invoiceId, on: october);
    await journal.rebuild();
    final b = await journal.balances(at: endOfOctober);
    closed = {for (final MapEntry(:key, :value) in b.entries) key: value};
    lastBeforeClose = (await db.select(db.journalEntries).get()).fold(
      0,
      (m, j) => j.id > m ? j.id : m,
    );
    await LedgerControlsRepository(db)
        .closePeriod('2026-10', totals: const {}, at: now);
  });
  tearDown(() => db.close());

  Future<void> octoberUntouched() async {
    await journal.sync();
    await journal.rebuild();
    expect(await journal.unbalanced(), isEmpty);
    final b = await journal.balances(at: endOfOctober);
    expect(
      {
        for (final MapEntry(:key, :value) in b.entries)
          if (value != 0) key: value,
      },
      {
        for (final MapEntry(:key, :value) in closed.entries)
          if (value != 0) key: value,
      },
    );
    final late =
        await (db.select(db.journalEntries)..where(
              (j) =>
                  j.occurredAt.isSmallerThanValue(endOfOctober) &
                  j.id.isBiggerThanValue(lastBeforeClose),
            ))
            .get();
    expect(late, isEmpty, reason: 'nothing dated October after the close');
  }

  /// Something posted after the close, in the open period.
  Future<void> postedForward({bool fromOctober = true}) async {
    final forward =
        await (db.select(db.journalEntries)..where(
              (j) =>
                  j.occurredAt.isBiggerOrEqualValue(endOfOctober) &
                  j.id.isBiggerThanValue(lastBeforeClose),
            ))
            .get();
    expect(forward, isNotEmpty);
    if (fromOctober) {
      expect(forward.any((j) => j.reason != null), isTrue);
    }
  }

  final paths = <String, Future<void> Function()>{
    'transaction added': () => tx(5000, TransactionDirection.outflow),
    'transaction edited': () =>
        (db.update(db.transactions)..where((t) => t.id.equals(spend))).write(
          const TransactionsCompanion(amountMinor: Value(300000)),
        ),
    'transaction deleted': () =>
        (db.delete(db.transactions)..where((t) => t.id.equals(spend))).go(),
    'invoice payment': () => repo.recordPayment(
      invoiceId,
      on: october,
      at: now,
      paidMinor: 100000,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    ),
    'payment reversal': () async {
      await repo.recordPayment(
        invoiceId,
        on: CalendarDate(2026, 12, 1),
        at: now,
        paidMinor: 50000,
        receivedMinor: 7500000,
        receivedCurrency: 'KES',
      );
      await journal.sync();
      // A reversal cannot predate its payment: dated the same open day.
      final p = (await repo.paymentsOf(invoiceId)).single;
      await repo.reverseAllocation(
        p.id,
        on: CalendarDate(2026, 12, 1),
        reason: 'Mistake',
        at: now,
      );
    },
    'write-off': () =>
        repo.forfeit(invoiceId, on: october, reason: 'Gone', at: now),
    'client credit': () => repo.recordUnappliedReceipt(
      clientId,
      amountMinor: 100000,
      currency: 'KES',
      on: october,
      at: now,
    ),
    'new invoice dated October': () async {
      await repo.logTime(
        clientId: clientId,
        date: CalendarDate(2026, 10, 20),
        minutes: 480,
        task: 'Advisory',
        at: now,
      );
      final id = await repo.draftForPeriod(
        clientId: clientId,
        from: CalendarDate(2026, 10, 1),
        to: october,
        requestId: 'oct-2',
        at: now,
        reference: 'KES',
      );
      await repo.confirmRates(
        id,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: october,
        ),
        at: now,
      );
      await repo.issue(id, on: october);
    },
    'supplier payment linked': () async {
      final e = await repo.addExpense(
        clientId: clientId,
        supplier: 'Supplier A',
        spentOn: CalendarDate(2026, 10, 10),
        amountMinor: 250000,
        currency: 'KES',
        at: now,
      );
      await repo.setExpenseBasis(e, 'on_behalf');
      await repo.linkExpensePayment(e, transactionId: spend);
    },
  };

  for (final MapEntry(key: name, value: change) in paths.entries) {
    test('closed October: $name', () async {
      await change();
      await octoberUntouched();
      await postedForward(fromOctober: name != 'payment reversal');
    });
  }
}
