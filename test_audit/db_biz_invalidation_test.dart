// DB architecture audit T3: business, consulting and tax tables whose rows
// change money on Books, Consulting Home or Tax but are not in
// ledgerTableUpdates (transactions_repository.dart:1508), so
// ledgerChangesProvider never fires and those screens keep stale figures
// until some other table changes. Each test asserts the CORRECT behaviour;
// a failure confirms the gap. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../test/helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late int client;
  late int invoice;
  final at = DateTime.utc(2026, 11, 1, 9);

  setUp(() async {
    db = openTestDatabase();
    client = await db
        .into(db.clients)
        .insert(
          ClientsCompanion.insert(name: 'Northwind Sample', createdAt: at),
        );
    invoice = await db
        .into(db.invoices)
        .insert(
          InvoicesCompanion.insert(
            number: 'INV-TEST-1',
            client: 'Northwind Sample',
            issuedOn: at,
            billBy: 'hours',
            hoursDetail: 'day',
            withholding: 'none',
            feesMinor: 10000000,
            feesShownMinor: 10000000,
            createdAt: at,
            clientId: Value(client),
            requestId: const Value('inv-test-1'),
          ),
        );
  });

  /// Whether ledgerTableUpdates fires while [write] runs.
  Future<bool> fires(Future<void> Function() write) async {
    var seen = false;
    final sub = ledgerTableUpdates(db).listen((_) => seen = true);
    await Future<void>.delayed(Duration.zero);
    seen = false;
    await write();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await sub.cancel();
    return seen;
  }

  test('T3-I0 control: an invoice payment row does refresh them', () async {
    expect(
      await fires(
        () => db
            .into(db.invoicePayments)
            .insert(
              InvoicePaymentsCompanion.insert(
                invoiceId: invoice,
                paidOn: at,
                appliedMinor: 100,
                invoicedMinor: 100,
                arrivedMinor: 100,
                receivedMinor: 100,
                receivedCurrency: 'KES',
                bankRateMicros: 1000000,
                referenceRateMicros: 1000000,
                createdAt: at,
              ),
            ),
      ),
      isTrue,
    );
  });

  test('T3-I1 a write-off (receivable, bad debt) refreshes the ledger '
      'providers', () async {
    expect(
      await fires(
        () => db
            .into(db.invoiceWriteOffs)
            .insert(
              InvoiceWriteOffsCompanion.insert(
                invoiceId: invoice,
                amountMinor: 10000000,
                reason: 'Client closed',
                onDay: 20261130,
                createdAt: at,
              ),
            ),
      ),
      isTrue,
    );
  });

  test(
    'T3-I2 a client credit (liability) refreshes the ledger providers',
    () async {
      expect(
        await fires(
          () => db
              .into(db.clientCredits)
              .insert(
                ClientCreditsCompanion.insert(
                  clientId: client,
                  currency: 'KES',
                  amountMinor: 500000,
                  kind: 'unapplied',
                  onDay: 20261120,
                  createdAt: at,
                ),
              ),
        ),
        isTrue,
      );
    },
  );

  test('T3-I3 an on-behalf reimbursable expense (Recoverable from clients) '
      'refreshes the ledger providers', () async {
    expect(
      await fires(
        () => db
            .into(db.reimbursableExpenses)
            .insert(
              ReimbursableExpensesCompanion.insert(
                supplier: 'Sample Cloud',
                spentOn: 20261105,
                amountMinor: 250000,
                currency: 'KES',
                createdAt: at,
                clientId: Value(client),
                basis: const Value('on_behalf'),
              ),
            ),
      ),
      isTrue,
    );
  });

  test('T3-I4 a payment outside an invoice (Consulting Home "received") '
      'refreshes the ledger providers', () async {
    expect(
      await fires(
        () => db
            .into(db.clientReceipts)
            .insert(
              ClientReceiptsCompanion.insert(
                clientId: client,
                receivedOn: 20261120,
                amountMinor: 500000,
                currency: 'KES',
                createdAt: at,
              ),
            ),
      ),
      isTrue,
    );
  });
}
