import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// Everything that hangs off a debt, removed or let go with it.
///
/// A Plan bill that repays a debt (a loan's monthly instalment) is what the
/// forecast, the "may not go through" warnings, Plan and the bill reminders
/// are worked from, so it has to go with its debt. Bills linked by
/// `recurring.debt_id` go by the foreign key; bills made before that link
/// existed (in About you, or typed on Plan) are found by [_isRepaymentOf].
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

  // Bills that repay it, linked or not.
  final bills = await _unlinkedRepaymentBills(db);
  final others = await (db.select(
    db.debts,
  )..where((d) => d.id.equals(debtId).not())).get();
  for (final bill in bills) {
    if (_isRepaymentOf(bill.name, bill.amountMinor, debt) || others.isEmpty) {
      await (db.delete(db.recurring)..where((r) => r.id.equals(bill.id))).go();
    }
  }
  await (db.delete(db.recurring)..where((r) => r.debtId.equals(debtId))).go();

  // Instalments and hand-recorded payments cascade; quick records and a
  // SACCO's loan link are set to null by their keys.
  await (db.delete(db.debts)..where((d) => d.id.equals(debtId))).go();
}

/// Removes the Plan bills that deleted debts left behind, from before a
/// debt took its bills with it: bills whose debt is gone, and, once no debt
/// is left at all, the unlinked bills in debt categories (loan repayments)
/// that only a debt could have explained. Returns how many went.
Future<int> repairDebtOrphans(AppDatabase db) => db.transaction(() async {
  var removed = await db.customUpdate(
    'DELETE FROM recurring WHERE debt_id IS NOT NULL '
    'AND debt_id NOT IN (SELECT id FROM debts)',
    updates: {db.recurring},
    updateKind: UpdateKind.delete,
  );
  final debts = await db.select(db.debts).get();
  final bills = await _unlinkedRepaymentBills(db);
  for (final bill in bills) {
    final matches = [
      for (final d in debts)
        if (_isRepaymentOf(bill.name, bill.amountMinor, d)) d,
    ];
    if (matches.length == 1) {
      // Links what it can, so the next delete takes it by the key.
      await (db.update(db.recurring)..where((r) => r.id.equals(bill.id))).write(
        RecurringCompanion(debtId: Value(matches.single.id)),
      );
    } else if (debts.isEmpty) {
      await (db.delete(db.recurring)..where((r) => r.id.equals(bill.id))).go();
      removed++;
    }
  }
  return removed;
});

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

/// Whether a bill in a debt category named [name] for [amountMinor] repays
/// [debt]: it names the lender, or plans its instalment.
bool _isRepaymentOf(String name, int amountMinor, DebtRecord debt) {
  final lender = debt.lender.trim().toLowerCase();
  if (lender.length >= 3 && name.toLowerCase().contains(lender)) return true;
  return amountMinor > 0 &&
      (amountMinor == debt.minimumPaymentMinor ||
          amountMinor == debt.plannedPaymentMinor);
}
