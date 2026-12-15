// Client workspace data (mockups 05 and 07): the KRA PIN, merge
// suggestions, merge with an exact 30-day undo, and a draft of exactly
// what was picked. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/domain/consulting/kra_pin.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  final at = DateTime.utc(2026, 11, 2, 9);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late ConsultingClientsRepository clients;
  late int kept;
  late int other;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    clients = ConsultingClientsRepository(db);
    kept = await repo.addClient(
      name: 'Kijani Sample Ltd',
      kraPin: 'P051234561K',
      defaultCurrency: 'KES',
      at: at,
    );
    other = await repo.addClient(
      name: 'Kijani Sample',
      defaultCurrency: 'KES',
      at: at,
    );
    for (final c in [kept, other]) {
      await repo.addDayRate(
        clientId: c,
        amountMinor: 4800000,
        currency: 'KES',
        effectiveFrom: CalendarDate(2026, 1, 1),
        at: at,
      );
    }
  });
  tearDown(() => db.close());

  test('KRA PIN shape is checked and masked; a PIN is on one client', () async {
    expect(isKraPinShape('P051234561K'), isTrue);
    expect(isKraPinShape('P05123456K'), isFalse);
    expect(maskedKraPin('P051234561K'), 'P05•••••1K');
    expect(() => clients.setKraPin(other, 'X1'), throwsArgumentError);
    expect(() => clients.setKraPin(other, 'p05 1234561k'), throwsStateError);
    await clients.setKraPin(other, ' a123456789b ');
    expect((await repo.client(other)).kraPin, 'A123456789B');
    await clients.setKraPin(other, '');
    expect((await repo.client(other)).kraPin, isNull);
  });

  test('similar names are suggested, never merged on their own', () async {
    final s = await clients.suggestions();
    expect(s, hasLength(1));
    expect(s.single.keep.id, kept); // The one with a PIN.
    expect(s.single.merge.id, other);
    expect(s.single.reasons, ['similar name']);
    expect(await repo.clients(), hasLength(2));
  });

  test('"Not the same" is remembered; nothing is merged or moved', () async {
    await clients.keepApart(other, kept, at);
    await clients.keepApart(kept, other, at); // Said twice: one row.
    expect(await clients.suggestions(), isEmpty);
    expect(await db.select(db.clientMergeDismissals).get(), hasLength(1));
    expect(await repo.clients(), hasLength(2));
  });

  test('merge moves rows, undo restores exactly those rows', () async {
    final moved = await repo.logTime(
      clientId: other,
      date: CalendarDate(2026, 10, 5),
      minutes: 240,
      task: 'Review',
      at: at,
    );
    final draft = await repo.draftForPeriod(
      clientId: other,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'oct',
      at: at,
    );
    final before = await repo.invoice(draft);
    expect(await clients.impact(other), {'hour_entries': 1, 'invoices': 1});

    final merge = await clients.merge(keptId: kept, mergedId: other, at: at);
    expect((await repo.clients()).map((c) => c.id), [kept]);
    final after = await repo.invoice(draft);
    expect(after.clientId, kept);
    expect(after.client, before.client); // The name written stays.
    expect(after.feesMinor, before.feesMinor);

    // Added to the kept client after the merge: stays on undo.
    final later = await repo.logTime(
      clientId: kept,
      date: CalendarDate(2026, 11, 1),
      minutes: 60,
      task: 'Call',
      at: at,
    );
    await clients.undo(merge, at: at.add(const Duration(days: 29)));
    expect(await repo.clients(), hasLength(2));
    expect((await repo.invoice(draft)).clientId, other);
    final rows = await db.select(db.hourEntries).get();
    expect(rows.firstWhere((h) => h.id == moved).clientId, other);
    expect(rows.firstWhere((h) => h.id == later).clientId, kept);
    final record = (await db.select(db.clientMerges).get()).single;
    expect(record.undoneAt, isNotNull); // Kept, marked undone.
    expect(() => clients.undo(merge, at: at), throwsStateError); // Only once.
  });

  test('undo is refused after 30 days', () async {
    final merge = await clients.merge(keptId: kept, mergedId: other, at: at);
    expect(
      () => clients.undo(merge, at: at.add(const Duration(days: 31))),
      throwsStateError,
    );
  });

  test('a draft of exactly the picked entries', () async {
    final a = await repo.logTime(
      clientId: kept,
      date: CalendarDate(2026, 11, 2),
      minutes: 480,
      task: 'Field work',
      at: at,
    );
    final b = await repo.logTime(
      clientId: kept,
      date: CalendarDate(2026, 11, 3),
      minutes: 240,
      task: 'Drafting',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: kept,
      from: CalendarDate(2026, 11, 2),
      to: CalendarDate(2026, 11, 3),
      requestId: 'picked',
      at: at,
      onlyEntries: {a},
      onlyExpenses: {},
    );
    final inv = await repo.invoice(id);
    expect(inv.feesMinor, 4800000); // One day, the other left unbilled.
    expect(inv.status, 'draft');
    final rows = await db.select(db.hourEntries).get();
    expect(rows.firstWhere((h) => h.id == b).invoiceId, isNull);
  });
}
