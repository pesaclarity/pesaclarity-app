// Doc 18 §11: a legacy credit sale whose invoice the person resolved as
// voided or merged into a consulting invoice is not posted again in the
// Books; "kept both" still posts. Nothing is deleted. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/sales_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  final at = DateTime.utc(2026, 11, 2, 9);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int consulting;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    final c = await repo.addClient(
      name: 'Sample Client',
      defaultCurrency: 'KES',
      at: at,
    );
    await repo.addDayRate(
      clientId: c,
      amountMinor: 4800000,
      currency: 'KES',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: c,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    consulting = await repo.draftForPeriod(
      clientId: c,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'oct',
      at: at,
      reference: 'KES',
    );
    await repo.issue(consulting, on: CalendarDate(2026, 10, 31));
  });
  tearDown(() => db.close());

  /// A legacy invoice with its credit sale; returns the invoice id.
  Future<int> legacy(String number) async {
    final loan = await db
        .into(db.lentLoans)
        .insert(
          LentLoansCompanion.insert(
            person: 'Sample Client',
            amountMinor: 4800000,
            lentOn: at,
          ),
        );
    final sale = await db
        .into(db.sales)
        .insert(SalesCompanion.insert(soldAt: at, totalMinor: 4800000));
    await db
        .into(db.salePayments)
        .insert(
          SalePaymentsCompanion.insert(
            saleId: sale,
            method: SalePaymentMethod.credit,
            amountMinor: 4800000,
            lentLoanId: Value(loan),
          ),
        );
    return db
        .into(db.invoices)
        .insert(
          InvoicesCompanion.insert(
            number: number,
            client: 'Sample Client',
            issuedOn: at,
            billBy: 'hours',
            hoursDetail: 'day',
            withholding: 'none',
            feesMinor: 4800000,
            feesShownMinor: 4800000,
            saleId: Value(sale),
            createdAt: at,
          ),
        );
  }

  Future<int> posted() async =>
      (await DriftSalesRepository(db).creditSales(salesCategoryId: 1)).length;

  test(
    'resolved as voided or merged: posted once, through consulting',
    () async {
      final a = await legacy('INV-OLD-1');
      final b = await legacy('INV-OLD-2');
      final c = await legacy('INV-OLD-3');
      expect(await posted(), 3);
      await repo.resolveDuplicate(
        a,
        consultingId: consulting,
        resolution: 'void_this',
      );
      await repo.resolveDuplicate(
        b,
        consultingId: consulting,
        resolution: 'merged',
      );
      await repo.resolveDuplicate(
        c,
        consultingId: consulting,
        resolution: 'kept_both',
      );
      expect(await posted(), 1); // Kept both still posts.
      expect(await db.select(db.sales).get(), hasLength(3)); // Nothing deleted.
    },
  );
}
