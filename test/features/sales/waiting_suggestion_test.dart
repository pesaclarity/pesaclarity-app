// DB-19, owner decision (23 Dec 2026): a waiting payment with no proof
// offers the messages of its amount and time as one-tap suggestions in its
// sheet; tapping one confirms it. Synthetic data only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/sales/sale_matching.dart';
import 'package:pesaclarity/src/features/sales/application/sales_providers.dart';
import 'package:pesaclarity/src/features/sales/presentation/waiting_payments_card.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

class _Controller extends SalesController {
  _Controller(super.ref, this.offered);

  final List<LedgerEntry> offered;
  final confirmed = <(WaitingPayment, LedgerEntry)>[];

  @override
  Future<List<LedgerEntry>> suggestionsFor(WaitingPayment w) async => offered;

  @override
  Future<void> confirm(WaitingPayment w, LedgerEntry e) async =>
      confirmed.add((w, e));
}

void main() {
  final w = WaitingPayment(
    id: 4,
    kind: WaitingKind.sale,
    method: SalePaymentMethod.mpesa,
    amountMinor: 50000,
    currency: 'KES',
    at: DateTime.utc(2026, 11, 20, 11, 30),
    categoryId: 1,
    note: 'Avocados',
  );
  final m = LedgerEntry(
    id: 77,
    accountId: 1,
    occurredAt: DateTime.utc(2026, 11, 20, 11, 32),
    amountMinor: 50000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.received,
    counterpartyName: 'GRACE WAMBUI',
    receiptNo: 'TKL4ABC9XZ',
  );

  testWidgets('one tap on the suggested message confirms it', (tester) async {
    late _Controller controller;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          waitingPaymentsProvider.overrideWith((ref) async => [w]),
          salesControllerProvider.overrideWith(
            (ref) => controller = _Controller(ref, [m]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SingleChildScrollView(child: WaitingPaymentsCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('waiting-sale-4')));
    await tester.pumpAndSettle();
    expect(find.text('Paid by GRACE WAMBUI'), findsOneWidget);
    expect(find.textContaining('TKL4ABC9XZ'), findsOneWidget);
    await tester.tap(find.byKey(const Key('waiting-suggest-77')));
    await tester.pumpAndSettle();
    expect(controller.confirmed.single.$1, w);
    expect(controller.confirmed.single.$2.id, 77);
  });
}
