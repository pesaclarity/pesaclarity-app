// Undo on the balance check's one-tap fixes puts back exactly what the fix
// changed: a copy comes back through Recently deleted with its tags and
// links, and a moved payment moves back. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart' hide Tag;
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/correction_trail.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftBalancesRepository balances;
  late int mpesa;
  late int kcb;
  final at = DateTime.utc(2026, 12, 22, 8);

  setUp(() async {
    db = openTestDatabase();
    balances = DriftBalancesRepository(db, clock: () => at);
    Future<int> account(String name, AccountType type) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: DateTime.utc(2026, 11),
          ),
        );
    mpesa = await account('M-Pesa', AccountType.mpesa);
    kcb = await account('KCB', AccountType.bank);
  });

  Future<List<TransactionRecord>> rows() => (db.select(
    db.transactions,
  )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();

  Future<Set<(int, int)>> tags() async => {
    for (final t in await db.select(db.transactionTags).get())
      (t.transactionId, t.tagId),
  };

  Future<Map<int, int?>> quickRecords() async => {
    for (final q in await db.select(db.quickRecords).get())
      q.id: q.transactionId,
  };

  test('Undo on Remove the copy puts the copy back as it was', () async {
    Future<int> row(TransactionSource source, String hash) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 11, 11, 6),
            amountMinor: kes(1200),
            direction: TransactionDirection.outflow,
            source: source,
            receiptNo: const Value('TST0000021'),
            messageHash: Value(hash),
          ),
        );
    final kept = await row(TransactionSource.sms, 'undo-hash-kept');
    final copy = await row(TransactionSource.sms, 'undo-hash-copy');
    // The copy is paired with KCB's side of the same money.
    final bank = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: kcb,
            occurredAt: DateTime.utc(2026, 11, 11, 6, 1),
            amountMinor: kes(1200),
            direction: TransactionDirection.inflow,
            source: TransactionSource.sms,
            transferPairId: Value(copy),
          ),
        );
    await (db.update(db.transactions)..where((t) => t.id.equals(copy))).write(
      TransactionsCompanion(transferPairId: Value(bank)),
    );
    Future<int> tag(String name) =>
        db.into(db.tags).insert(TagsCompanion.insert(name: name));
    final both = await tag('groceries');
    final copyOnly = await tag('trip');
    for (final (id, t) in [(kept, both), (copy, both), (copy, copyOnly)]) {
      await db
          .into(db.transactionTags)
          .insert(TransactionTagsCompanion.insert(transactionId: id, tagId: t));
    }
    Future<int> record(int transactionId) => db
        .into(db.quickRecords)
        .insert(
          QuickRecordsCompanion.insert(
            kind: QuickRecordKind.paid,
            at: DateTime.utc(2026, 11, 11, 6),
            amountMinor: kes(1200),
            method: SalePaymentMethod.mpesa,
            transactionId: Value(transactionId),
          ),
        );
    final keptRecord = await record(kept);
    final copyRecord = await record(copy);
    final before = await rows();
    final tagsBefore = await tags();
    final recordsBefore = await quickRecords();

    final removed = await balances.removeCopy(copy, keptId: kept);
    expect(removed, isNotNull);
    expect([for (final r in await rows()) r.id], [kept, bank]);
    expect(await tags(), {(kept, both), (kept, copyOnly)});
    // One payment settles one quick record (audit T1): the copy's waits
    // again, never silently settled twice by the row kept.
    expect(await quickRecords(), {keptRecord: kept, copyRecord: null});
    expect(await db.select(db.setAsideMessages).get(), hasLength(1));
    expect(await db.select(db.deletedTransactions).get(), hasLength(1));

    expect(await balances.putBackCopy(removed!), isTrue);
    expect(await rows(), before);
    expect(await tags(), tagsBefore);
    expect(await quickRecords(), recordsBefore);
    expect(await db.select(db.setAsideMessages).get(), isEmpty);
    // Out of Recently deleted; the trail keeps the removal and the restore.
    // Changed for Phase 1, S4 (D-10): the deletion stays as history, marked
    // put back (it was removed).
    expect(
      [
        for (final d in await db.select(db.deletedTransactions).get())
          d.restoredAt,
      ],
      [isNotNull],
    );
    final trail = await trailOf(db, copy);
    expect(
      [for (final t in trail) t.action],
      [TrailAction.copyRemoved, TrailAction.restored],
    );
    expect(trail.last.keptId, kept);

    // Once back, it cannot come back twice.
    expect(await balances.putBackCopy(removed), isFalse);
    expect(await trailOf(db, copy), hasLength(2));
  });

  test('a copy already gone gives nothing to put back', () async {
    expect(await balances.removeCopy(41, keptId: 42), isNull);
  });

  test('Undo on Move it here moves it back to where it was', () async {
    final id = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: kcb,
            occurredAt: DateTime.utc(2026, 11, 11, 6),
            amountMinor: kes(2000),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            source: TransactionSource.sms,
          ),
        );
    final before = await rows();
    expect(await balances.moveToAccount(id, mpesa), kcb);
    expect((await rows()).single.accountId, mpesa);
    expect(await balances.moveToAccount(id, kcb), mpesa);
    expect(await rows(), before);
  });

  test('a payment already gone is not moved', () async {
    expect(await balances.moveToAccount(41, mpesa), isNull);
  });
}
