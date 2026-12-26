// DB-19, owner decision (23 Dec 2026): Got paid matches its M-Pesa message
// by the customer's number kept with their contact, not by amount and
// time. Two customers each pay 500 within the hour; each message goes to
// the right customer, and each customer's balance goes down by 500.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/sales/sale_parts.dart';
import 'package:pesaclarity/src/features/sales/application/sales_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  final now = eat(2026, 11, 5, 9, 30);

  setUp(() => db = openTestDatabase());

  test('two Got paid of 500 in one hour: each message to its customer by '
      'number', () async {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 11, 1, 0),
          ),
        );
    for (final (name, phone) in [
      ('Wanjiku', '+254712345678'),
      ('Kamau', '+254733111222'),
    ]) {
      await db
          .into(db.contacts)
          .insert(
            ContactsCompanion.insert(
              nameKey: name.toLowerCase(),
              name: name,
              phone: Value(phone),
            ),
          );
    }
    final controller = c.read(salesControllerProvider);
    // Each owes 800 from a sale on credit.
    for (final name in ['Wanjiku', 'Kamau']) {
      await controller.sell([
        SalePart(SalePaymentMethod.credit, 80000),
      ], credit: CreditTerms(customer: name));
    }
    await controller.gotPaid(
      customer: 'Wanjiku',
      amountMinor: 50000,
      method: SalePaymentMethod.mpesa,
    );
    await controller.gotPaid(
      customer: 'Kamau',
      amountMinor: 50000,
      method: SalePaymentMethod.mpesa,
    );
    Future<int> from(String phone, int minutes) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: now.add(Duration(minutes: minutes)),
            amountMinor: 50000,
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.received),
            source: TransactionSource.sms,
            counterpartyKind: const Value(PayeeIdentifierKind.phone),
            counterpartyValue: Value(phone),
          ),
        );
    // Kamau pays first, though Wanjiku was recorded first.
    final kamau = await from('0733***222', 5);
    final wanjiku = await from('0712***678', 40);
    final matched = await controller.matchWaiting();
    expect(
      {
        for (final MapEntry(:key, :value) in matched.entries)
          key.party: value.id,
      },
      {'Wanjiku': wanjiku, 'Kamau': kamau},
    );
    expect(await controller.waiting(), isEmpty);

    // 800 - 500 = 300 left on each.
    final loans = await db.select(db.lentLoans).get();
    final paid = await db.select(db.loanPayments).get();
    for (final l in loans) {
      final repaid = paid
          .where((p) => p.lentLoanId == l.id)
          .fold(0, (s, p) => s + p.amountMinor);
      expect(l.amountMinor - repaid, 30000, reason: l.person);
    }
  });
}
