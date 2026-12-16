// Leakage rules recorded as potential (12-leakage-rules.md §4–§5): the
// person's decisions stand, and a dismissed finding returns only when its
// evidence changes. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/leakage_repository.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/insights/leakage_rules.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late LeakageRepository repo;
  late int account;
  setUp(() async {
    db = openTestDatabase();
    repo = LeakageRepository(db);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
  });
  tearDown(() => db.close());

  final now = DateTime.utc(2026, 11, 20, 9);

  Future<int> pay(DateTime at, String receipt, {int amount = 125000}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: at,
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          counterpartyValue: const Value('512345'),
          counterpartyName: const Value('Duka Moja'),
          receiptNo: Value(receipt),
          source: TransactionSource.sms,
        ),
      );

  Future<List<LeakageFinding>> run() async {
    final rows = await repo.evidence(since: DateTime.utc(2026, 8));
    return repo.raise(detectLeakage(rows, now: now), at: now);
  }

  Future<int> postings() async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM postings').getSingle())
          .read<int>('n');

  test('a duplicate is raised as potential once, never confirmed by a rule, '
      'and nothing is posted', () async {
    await pay(DateTime.utc(2026, 11, 9, 11, 2), 'SKL4H2X9QA');
    final second = await pay(DateTime.utc(2026, 11, 9, 11, 5), 'SKL4H3B1ZC');
    final before = await postings();

    final open = await run();
    expect(open, hasLength(1));
    expect(open.single.evidence.last.payeeName, 'Duka Moja');
    expect(await run(), hasLength(1));

    final rows = await db.select(db.leakageAssessments).get();
    expect(rows, hasLength(1));
    expect(rows.single.transactionId, second);
    expect(rows.single.state, 'potential');
    expect(rows.single.rules, 'R1');
    expect(await postings(), before);
    final all = await repo.all();
    expect(
      LeakageBreakdown.of(
        const [],
        from: DateTime.utc(2026, 11),
        to: DateTime.utc(2026, 12),
        assessments: all,
      ).confirmedMinor,
      0,
    );
  });

  test('confirmed and dismissed findings leave the queue and stay', () async {
    await pay(DateTime.utc(2026, 11, 9, 11, 2), 'A1');
    await pay(DateTime.utc(2026, 11, 9, 11, 5), 'A2');
    final finding = (await run()).single;
    expect(finding.evidence.first.payeeName, 'Duka Moja');

    await repo.decide(finding, LeakageState.dismissed, at: now, reason: 'two');
    expect(await run(), isEmpty);
    final row = (await db.select(db.leakageAssessments).get()).single;
    expect(row.state, 'dismissed');

    await repo.decide(finding, LeakageState.confirmed, at: now);
    expect(await run(), isEmpty);
    expect(
      (await db.select(db.leakageAssessments).get()).single.state,
      'confirmed',
    );
  });

  test('a dismissed finding comes back when its evidence changes', () async {
    await pay(DateTime.utc(2026, 11, 9, 11, 2), 'B1');
    final second = await pay(DateTime.utc(2026, 11, 9, 11, 5), 'B2');
    await repo.decide((await run()).single, LeakageState.dismissed, at: now);
    expect(await run(), isEmpty);

    await pay(DateTime.utc(2026, 11, 9, 11, 7), 'B3');
    // A third equal charge makes a new finding on the new payment.
    final open = await run();
    expect(open, hasLength(1));
    expect(open.single.targets.single.transactionId, isNot(second));
  });
}
