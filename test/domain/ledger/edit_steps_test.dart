// Phase 2, L-10: a transaction's edit history shows every edit, undone
// ones too, with what each changed. Made-up amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/edit_history.dart';

void main() {
  EditSnapshot at(int amount, {String? name, int? rate}) => EditSnapshot(
    accountId: 1,
    occurredAt: DateTime.utc(2026, 12, 9, 9),
    amountMinor: amount,
    currency: 'KES',
    direction: TransactionDirection.outflow,
    name: name,
    rateMicros: rate,
    rateCurrency: rate == null ? null : 'KES',
  );

  KeptVersion version(
    int id,
    EditSnapshot before, {
    bool undone = false,
    int? undoes,
    String source = 'transaction',
  }) => (
    id: id,
    at: DateTime.utc(2026, 12, 10, 9, id),
    by: 'person',
    source: undoes == null ? source : 'undo:$undoes',
    before: before,
    undone: undone || undoes != null,
    undoes: undoes,
  );

  test('edit, edit, undo, edit: newest first, the undone one with what it '
      'made', () {
    // 1,200 → 1,500 (stands), 1,500 → 1,800 (undone, back to 1,500),
    // 1,500 → 1,600 with a new name (stands).
    final steps = editSteps([
      version(1, at(120000)),
      version(2, at(150000), undone: true),
      version(3, at(180000), undoes: 2),
      version(4, at(150000)),
    ], at(160000, name: 'Test shop'));

    expect([for (final s in steps) s.versionId], [4, 2, 1]);
    expect(steps[0].fields, [EditField.amount, EditField.name]);
    expect(
      (steps[0].before.amountMinor, steps[0].after!.amountMinor),
      (150000, 160000),
    );
    expect(steps[1].undone, isTrue);
    expect(
      (steps[1].before.amountMinor, steps[1].after!.amountMinor),
      (150000, 180000),
    );
    expect(steps[1].canRestore, isFalse, reason: 'undone already');
    expect(
      (steps[2].before.amountMinor, steps[2].after!.amountMinor),
      (120000, 150000),
    );
    expect(steps[2].canRestore, isTrue);
  });

  test('an edit undone before what it made was kept says so, and is not '
      'restored', () {
    final steps = editSteps([version(1, at(120000), undone: true)], at(120000));
    expect(steps.single.after, isNull);
    expect(steps.single.fields, isEmpty);
    expect(steps.single.canRestore, isFalse);
  });

  test('a rate kept by Same payment is shown, and taken back with Undo, '
      'not restored', () {
    final steps = editSteps([
      version(1, at(1549), source: 'same_payment'),
    ], at(1549, rate: 7556));
    expect(steps.single.fields, [EditField.rate]);
    expect(steps.single.canRestore, isFalse);
  });
}
