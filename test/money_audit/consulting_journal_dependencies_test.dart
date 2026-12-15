import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/money.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_journal.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Release gate §1 (2026-12-15): the consulting journal reposts whenever
// anything its postings are made from changes, not only when row counts
// or largest ids do. Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late ConsultingJournal books;
  final at = DateTime.utc(2026, 11, 1, 9);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    repo = ConsultingBillingRepository(db);
    books = ConsultingJournal(db);
  });
  tearDown(() async {
    BaseCurrency.code = 'KES';
    await db.close();
  });

  Future<int> issuedInvoice() async {
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'KES',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 10000000,
      currency: 'KES',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'deps',
      at: at,
      reference: 'KES',
    );
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      amountMinor: 4000000,
    );
    return id;
  }

  test('a changed payment amount changes the fingerprint', () async {
    await issuedInvoice();
    final before = await books.signature();
    await db.customStatement(
      'UPDATE invoice_payments SET applied_minor = 3000000, '
      'received_minor = 3000000',
    );
    expect(await books.signature(), isNot(before));
  });

  test('a changed write-off amount changes the fingerprint', () async {
    final id = await issuedInvoice();
    await db
        .into(db.invoiceWriteOffs)
        .insert(
          InvoiceWriteOffsCompanion.insert(
            invoiceId: id,
            onDay: 20261201,
            amountMinor: 100000,
            reason: 'Sample',
            createdAt: at,
          ),
        );
    final before = await books.signature();
    await db.customStatement(
      'UPDATE invoice_write_offs SET amount_minor = 200000',
    );
    expect(await books.signature(), isNot(before));
  });

  test('the base currency and the space kind are dependencies', () async {
    await issuedInvoice();
    final before = await books.signature();
    BaseCurrency.code = 'USD';
    final otherBase = await books.signature();
    expect(otherBase, isNot(before));
    BaseCurrency.code = 'KES';
    expect(await books.signature(), before);
    await db.becomeSpace(SpaceKind.personal);
    expect(await books.signature(), isNot(before));
  });

  test('nothing changed: the same fingerprint', () async {
    await issuedInvoice();
    expect(await books.signature(), await books.signature());
  });
}
