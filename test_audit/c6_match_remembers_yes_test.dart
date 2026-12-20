// Audit C6: matching by hand (and the balance check's one-tap
// addOwnMoveSide, which calls match) remembers "Yes" for the inflow's
// sender (moveSenderKey). Undo deletes the added side but keeps the Yes,
// and later amount/time guesses with that sender are then paired as
// person-certain and never asked about. Synthetic data. Each test asserts
// the CORRECT behaviour.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../test/helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;

  setUp(() {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
  });
  tearDown(() => db.close());

  Future<int> account(String name, AccountType type, String ref) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: DateTime.utc(2026, 10),
          reference: Value(ref),
        ),
      );

  Future<int> tx(
    int accountId,
    DateTime at,
    int minor, {
    required bool out,
    TransactionKind kind = TransactionKind.bank,
    TransactionSource source = TransactionSource.sms,
    String? name,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: at,
          amountMinor: minor,
          direction: out
              ? TransactionDirection.outflow
              : TransactionDirection.inflow,
          kind: Value(kind),
          source: source,
          counterpartyName: Value(name),
        ),
      );

  test('C6: a one-tap own-move fix that is undone leaves no standing Yes '
      'for a third-party sender', () async {
    final mpesa = await account('M-Pesa', AccountType.mpesa, '0700000000');
    final bank = await account('KCB', AccountType.bank, '1234567890');
    // A customer's credit at KCB, KES 2,000.
    final credit = await tx(
      bank,
      DateTime.utc(2026, 11, 11, 6),
      200000,
      out: false,
      name: 'ACME TRADERS LTD',
    );
    // What addOwnMoveSide does: add M-Pesa's side by hand, then match.
    final added = await tx(
      mpesa,
      DateTime.utc(2026, 11, 11, 6),
      200000,
      out: true,
      kind: TransactionKind.sent,
      source: TransactionSource.manual,
      name: 'KCB',
    );
    await transactions.match(added, credit);
    // Undo (undoAdding): the added side goes; the credit is unpaired.
    // As TransactionEdits.delete does: clear the partner, delete the row.
    await (db.update(db.transactions)
          ..where((t) => t.transferPairId.equals(added)))
        .write(const TransactionsCompanion(transferPairId: Value(null)));
    await (db.delete(db.transactions)..where((t) => t.id.equals(added))).go();

    final answers = await readOwnMoveAnswers(db);
    printOnFailure('answers after undo: $answers');
    final standingYes = answers.values.where((v) => v).length;

    // A month later, an unrelated send and another ACME credit of the same
    // size 10 minutes apart.
    await tx(
      mpesa,
      DateTime.utc(2026, 12, 11, 6),
      300000,
      out: true,
      kind: TransactionKind.sent,
      name: 'JOHN KAMAU',
    );
    await tx(
      bank,
      DateTime.utc(2026, 12, 11, 6, 10),
      300000,
      out: false,
      name: 'ACME TRADERS LTD',
    );
    final paired = await transactions.pairOwnTransfers();
    final questions = await ownMoveQuestions(db);
    printOnFailure('paired=$paired questions=${questions.length}');
    // At the least it must be asked about; it should not pair at all.
    expect(standingYes, 0, reason: 'a Yes for the customer outlives undo');
    expect(
      paired == 0 || questions.isNotEmpty,
      isTrue,
      reason: 'later unrelated pair made silently, never asked',
    );
  });
}
