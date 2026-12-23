import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../domain/plan/plan_payment.dart';
import '../../../domain/time/calendar.dart';
import 'plan_providers.dart';

/// A bill marked paid without a transaction, as Plan shows it.
typedef MarkedPayment = PlanPayment;

/// Mark paid, Undo, Match now and Confirm as final (mockup 17). Each
/// refreshes Plan.
class PlanPaymentActions {
  PlanPaymentActions(this._ref);

  final Ref _ref;

  PlanPaymentsRepository get _repo => _ref.read(planPaymentsRepositoryProvider);

  void _refresh() => _ref.invalidate(planViewProvider);

  /// See [PlanPaymentsRepository.markPaid]; throws [StateError] when the
  /// due date is marked already.
  Future<void> markPaid({
    required int recurringId,
    required CalendarDate dueOn,
    required int amountMinor,
    required CalendarDate paidOn,
    int? accountId,
    String? reference,
    String? proofText,
    ProofFile? proofFile,
    String? note,
  }) async {
    await _repo.markPaid(
      recurringId: recurringId,
      dueOn: dueOn,
      amountMinor: amountMinor,
      paidOn: paidOn,
      accountId: accountId,
      reference: reference,
      proofText: proofText,
      proofFile: proofFile,
      note: note,
    );
    _refresh();
  }

  /// The proof kept for payment [id], to view.
  Future<ProofFile?> proof(int id) => _repo.proof(id);

  /// Attaches [file] as payment [id]'s one proof, replacing any before.
  Future<void> attachProof(int id, ProofFile file) async {
    await _repo.attachProof(id, file);
    _refresh();
  }

  /// Removes payment [id]'s proof; the payment stays marked paid.
  Future<void> removeProof(int id) async {
    await _repo.removeProof(id);
    _refresh();
  }

  Future<void> undo(int id) async {
    await _repo.undo(id);
    _refresh();
  }

  Future<void> confirmFinal(int id) async {
    await _repo.confirmFinal(id);
    _refresh();
  }

  /// "Same payment?" Yes: the guess is matched to the mark (DB-20).
  Future<void> sameAsGuess(int id) async {
    await _repo.sameAsGuess(id);
    _refresh();
  }

  /// "Same payment?" No: the guess counts as any other payment (DB-20).
  Future<void> notSamePayment(int id) async {
    await _repo.notSamePayment(id);
    _refresh();
  }

  /// Whether a transaction was found.
  Future<bool> matchNow(int id) async {
    final found = await _repo.matchNow(id);
    _refresh();
    return found;
  }
}

final planPaymentActionsProvider = Provider<PlanPaymentActions>(
  PlanPaymentActions.new,
);

/// The accounts a bill can be marked paid from, by id and name.
final markPaidAccountsProvider =
    StreamProvider.autoDispose<List<({int id, String name})>>(
      (ref) => ref
          .watch(accountsRepositoryProvider)
          .watchAll()
          .map((all) => [for (final a in all) (id: a.id, name: a.name)]),
    );
