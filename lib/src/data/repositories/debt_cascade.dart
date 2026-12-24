import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'loan_ledger.dart';

/// Everything that hangs off a debt, removed or let go with it.
///
/// A Plan bill that repays a debt (a loan's monthly instalment) is what the
/// forecast, the "may not go through" warnings, Plan and the bill reminders
/// are worked from, so it has to go with its debt. Bills linked by
/// `recurring.debt_id` go by the foreign key; bills made before that link
/// existed (in About you, or typed on Plan) go when they name its lender.
///
/// Runs inside the caller's transaction.
Future<void> removeDebtAndLinks(AppDatabase db, int debtId) async {
  final debt = await (db.select(
    db.debts,
  )..where((d) => d.id.equals(debtId))).getSingleOrNull();
  if (debt == null) return;

  // Its payments stay in Activity as plain spending.
  await (db.update(db.transactions)..where((t) => t.debtId.equals(debtId)))
      .write(const TransactionsCompanion(debtId: Value(null)));

  // Bills linked to it go by the key; an unlinked bill goes only when it
  // names the lender. Any other leftover is asked about on Plan.
  for (final bill in await _unlinkedRepaymentBills(db)) {
    if (_namesLender(bill.name, debt)) {
      await (db.delete(db.recurring)..where((r) => r.id.equals(bill.id))).go();
    }
  }
  await (db.delete(db.recurring)..where((r) => r.debtId.equals(debtId))).go();

  // Its stated balances go with it; its open items are dismissed, kept.
  await letGoOfDebtEvidence(db, debtId);
  // Instalments and hand-recorded payments cascade; quick records and a
  // SACCO's loan link are set to null by their keys.
  await (db.delete(db.debts)..where((d) => d.id.equals(debtId))).go();
}

/// Links each unlinked repayment bill (a bill in a debt category) to the
/// one debt it repays, and removes bills whose linked debt is gone.
/// Unlinked bills no debt explains are never deleted here: Plan asks the
/// person about them (see [leftoverRepaymentBills]). Returns how many went.
Future<int> repairDebtOrphans(AppDatabase db) => db.transaction(() async {
  final removed = await db.customUpdate(
    'DELETE FROM recurring WHERE debt_id IS NOT NULL '
    'AND debt_id NOT IN (SELECT id FROM debts)',
    updates: {db.recurring},
    updateKind: UpdateKind.delete,
  );
  final debts = await db.select(db.debts).get();
  for (final bill in await _unlinkedRepaymentBills(db)) {
    final matches = [
      for (final d in debts)
        if (_isRepaymentOf(bill.name, bill.amountMinor, d)) d,
    ];
    if (matches.length == 1) {
      // Links what it can, so the next delete takes it by the key.
      await (db.update(db.recurring)..where((r) => r.id.equals(bill.id))).write(
        RecurringCompanion(debtId: Value(matches.single.id)),
      );
    }
  }
  return removed;
});

/// Repayment bills whose loan is gone: in a debt category, and linked to a
/// debt that no longer exists, or linked to none while no debt is left.
Future<List<RecurringData>> leftoverRepaymentBills(AppDatabase db) async {
  final noDebts = (await db.select(db.debts).get()).isEmpty;
  final debtIds = {for (final d in await db.select(db.debts).get()) d.id};
  final bills =
      await (db.select(db.recurring)..where(
            (r) => r.categoryId.isInQuery(
              db.selectOnly(db.categories)
                ..addColumns([db.categories.id])
                ..where(db.categories.type.equalsValue(CategoryType.debt)),
            ),
          ))
          .get();
  return [
    for (final b in bills)
      if (b.debtId == null ? noDebts : !debtIds.contains(b.debtId)) b,
  ];
}

/// The debt a new bill repays: the one debt whose lender it names or whose
/// instalment it plans for, when it is in a debt category; else null.
Future<int?> debtRepaidBy(
  AppDatabase db, {
  required String name,
  required int? categoryId,
  required int amountMinor,
}) async {
  if (categoryId == null) return null;
  final category = await (db.select(
    db.categories,
  )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
  if (category == null || category.type != CategoryType.debt) return null;
  final matches = [
    for (final d in await db.select(db.debts).get())
      if (_isRepaymentOf(name, amountMinor, d)) d.id,
  ];
  return matches.length == 1 ? matches.single : null;
}

Future<List<RecurringData>> _unlinkedRepaymentBills(AppDatabase db) =>
    (db.select(db.recurring)..where(
          (r) =>
              r.debtId.isNull() &
              r.categoryId.isInQuery(
                db.selectOnly(db.categories)
                  ..addColumns([db.categories.id])
                  ..where(db.categories.type.equalsValue(CategoryType.debt)),
              ),
        ))
        .get();

bool _namesLender(String name, DebtRecord debt) {
  final lender = debt.lender.trim().toLowerCase();
  return lender.length >= 3 && name.toLowerCase().contains(lender);
}

/// Whether a bill in a debt category named [name] for [amountMinor] repays
/// [debt]: it names the lender, or plans its instalment.
bool _isRepaymentOf(String name, int amountMinor, DebtRecord debt) {
  if (_namesLender(name, debt)) return true;
  return amountMinor > 0 &&
      (amountMinor == debt.minimumPaymentMinor ||
          amountMinor == debt.plannedPaymentMinor);
}
