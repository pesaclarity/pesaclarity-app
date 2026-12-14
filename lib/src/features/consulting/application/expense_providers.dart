import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/time/calendar.dart';

/// Where a reimbursable expense is.
enum ExpenseStage {
  recorded('Recorded'),
  approved('Approved'),
  onDraft('On draft'),
  billed('Billed');

  const ExpenseStage(this.label);
  final String label;
}

/// A reimbursable expense: the supplier original as given, and what the
/// client reimburses, typed by the person in the invoice currency.
class ExpenseView {
  const ExpenseView({
    required this.id,
    required this.clientId,
    required this.supplier,
    required this.spentOn,
    required this.amountMinor,
    required this.currency,
    required this.taxMinor,
    required this.paid,
    required this.stage,
    this.reimbursedMinor,
    this.reimbursedCurrency,
    this.invoiceId,
    this.invoiceNumber,
    this.basis,
  });

  final int id;
  final int? clientId;
  final String supplier;
  final CalendarDate spentOn;
  final int amountMinor;
  final String currency;
  final int taxMinor;
  final bool paid;
  final ExpenseStage stage;
  final int? reimbursedMinor;
  final String? reimbursedCurrency;
  final int? invoiceId;
  final String? invoiceNumber;

  /// `on_behalf`, `principal`, or null while the person has not said.
  final String? basis;

  /// Whether [basis] can still change: not once an invoice is issued.
  bool get basisOpen => stage != ExpenseStage.billed;
}

/// How a recovered cost is treated, in plain words.
String basisLabel(String? basis) => switch (basis) {
  'on_behalf' => 'Paid on the client\'s behalf',
  'principal' => 'Charged on as income',
  _ => 'Basis not set',
};

/// [clientId]'s reimbursable expenses (all clients for null).
final expensesProvider = FutureProvider.family<List<ExpenseView>, int?>((
  ref,
  clientId,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final rows = await repo.expenses(clientId: clientId);
  return [for (final e in rows) await _view(repo, e.id)];
});

Future<ExpenseView> _view(ConsultingBillingRepository repo, int id) async {
  final e = await repo.expense(id);
  final invoiceId = await repo.expenseInvoice(id);
  final invoice = invoiceId == null ? null : await repo.invoice(invoiceId);
  final stage = invoice != null
      ? (invoice.status == 'draft' ? ExpenseStage.onDraft : ExpenseStage.billed)
      : e.status == 'approved'
      ? ExpenseStage.approved
      : ExpenseStage.recorded;
  return ExpenseView(
    id: e.id,
    clientId: e.clientId,
    supplier: e.supplier,
    spentOn: dayOf(e.spentOn),
    amountMinor: e.amountMinor,
    currency: e.currency,
    taxMinor: e.taxMinor,
    paid: e.paymentStatus == 'paid',
    stage: stage,
    reimbursedMinor: e.reimbursedMinor,
    reimbursedCurrency: e.reimbursedCurrency,
    invoiceId: invoiceId,
    invoiceNumber: invoice?.status == 'draft' ? null : invoice?.number,
    basis: e.basis,
  );
}

/// Changes to reimbursable expenses.
class Expenses {
  Expenses(this._ref);
  final Ref _ref;

  ConsultingBillingRepository get _repo =>
      _ref.read(consultingBillingRepositoryProvider);

  /// Other expenses that look like the same cost: a likely second claim.
  Future<List<ExpenseView>> sameAs({
    required String supplier,
    required CalendarDate spentOn,
    required int amountMinor,
    required String currency,
    int? except,
  }) async => [
    for (final e in await _repo.sameExpenses(
      supplier: supplier,
      spentOn: spentOn,
      amountMinor: amountMinor,
      currency: currency,
      except: except,
    ))
      await _view(_repo, e.id),
  ];

  /// Records the supplier original as given.
  Future<int> add({
    required int clientId,
    required String supplier,
    required CalendarDate spentOn,
    required int amountMinor,
    required String currency,
    int taxMinor = 0,
    bool paid = true,
  }) async {
    final id = await _repo.addExpense(
      clientId: clientId,
      supplier: supplier,
      spentOn: spentOn,
      amountMinor: amountMinor,
      currency: currency,
      taxMinor: taxMinor,
      paid: paid,
      at: _ref.read(clockProvider)(),
    );
    _ref.invalidate(expensesProvider);
    return id;
  }

  /// Approves [id] for what the client reimburses, as typed; no rate is
  /// assumed.
  Future<void> approve(
    int id, {
    required int amountMinor,
    required String currency,
  }) async {
    await _repo.approveExpense(
      id,
      amountMinor: amountMinor,
      currency: currency,
    );
    _ref.invalidate(expensesProvider);
  }

  /// Sets how [id] is recovered; refused once it is on an issued invoice.
  Future<void> setBasis(int id, String basis) async {
    await _repo.setExpenseBasis(id, basis);
    _ref.invalidate(expensesProvider);
  }
}

final expensesActionsProvider = Provider<Expenses>(Expenses.new);
