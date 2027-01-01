// Edit and Delete on a transaction typed in by hand, and what a message's
// row says instead (decision 0036). Synthetic names and numbers only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/loan_links_repository.dart';
import 'package:pesaclarity/src/data/repositories/tags_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/categoriser/rule_categoriser.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/categoriser/application/categoriser_providers.dart';
import 'package:pesaclarity/src/features/categoriser/data/model_store.dart';
import 'package:pesaclarity/src/features/payees/presentation/transaction_sheet.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';

/// Thursday 19 November 2026, 09:30 in Nairobi.
DateTime _now() => DateTime.utc(2026, 11, 19, 6, 30);

Future<int> _account(AppDatabase db, String name, AccountType type) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: name,
        type: type,
        openingDate: DateTime.utc(2026, 9),
      ),
    );

/// Mama Mboga, 5,000 typed for 500, this morning.
Future<int> _typedIn(AppDatabase db) async =>
    DriftTransactionsRepository(db).add(
      TransactionsCompanion.insert(
        accountId: await _account(db, 'Cash', AccountType.cash),
        occurredAt: DateTime.utc(2026, 11, 19, 5, 15),
        amountMinor: 500000,
        direction: TransactionDirection.outflow,
        source: TransactionSource.manual,
        counterpartyName: const Value('Mama Mboga'),
      ),
    );

Future<void> _pump(WidgetTester tester, AppDatabase db, int id) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(_now),
        loadedCategoriserProvider.overrideWithValue(
          const AsyncData(
            LoadedCategoriser(RuleCategoriser(), ModelStatus.notInstalled),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showTransactionSheet(context, id),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  await tester.tap(find.text('Open'));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}

Future<TransactionRecord?> _row(WidgetTester tester, AppDatabase db, int id) =>
    tester.runAsync<TransactionRecord?>(
      () => (db.select(
        db.transactions,
      )..where((t) => t.id.equals(id))).getSingleOrNull(),
    );

void main() {
  testAppWidgets('typed in by hand: Edit opens the add form filled in and '
      'saves over it', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _typedIn(db)))!;
    await _pump(tester, db, id);

    expect(find.textContaining('Added by hand'), findsOneWidget);
    expect(find.byKey(const Key('transaction-source-note')), findsNothing);
    await tester.tap(find.byKey(const Key('transaction-edit')));
    await _settle(tester);

    expect(find.text('Edit transaction'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    final amount = find.descendant(
      of: find.byKey(const Key('add-transaction-amount')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(amount).controller!.text, '5,000');
    expect(find.widgetWithText(TextField, 'Mama Mboga'), findsOneWidget);

    await tester.enterText(amount, '500');
    await tester.tap(find.text('Save changes'));
    await _settle(tester);

    expect(find.text('Edit transaction'), findsNothing);
    expect(find.text('-500'), findsOneWidget);
    final saved = (await _row(tester, db, id))!;
    expect(saved.amountMinor, 50000);
    expect(
      saved.occurredAt.isAtSameMomentAs(DateTime.utc(2026, 11, 19, 5, 15)),
      isTrue,
    );
    expect(saved.source, TransactionSource.manual);
  });

  testAppWidgets('after Save, Undo puts back what it was (Phase 1, S4)', (
    tester,
  ) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _typedIn(db)))!;
    await _pump(tester, db, id);
    await tester.tap(find.byKey(const Key('transaction-edit')));
    await _settle(tester);
    final amount = find.descendant(
      of: find.byKey(const Key('add-transaction-amount')),
      matching: find.byType(TextField),
    );
    await tester.enterText(amount, '500');
    await tester.tap(find.text('Save changes'));
    await _settle(tester);
    expect((await _row(tester, db, id))!.amountMinor, 50000);
    expect(find.text('Saved.'), findsOneWidget);

    // The transaction sheet stays open over the note, so its action is
    // run directly; Undo goes through the edit path again, so the
    // database gets real time between frames.
    final note = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(note.action!.label, 'Undo');
    note.action!.onPressed();
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if ((await _row(tester, db, id))!.amountMinor == 500000) break;
    }
    expect((await _row(tester, db, id))!.amountMinor, 500000);
  });

  testAppWidgets('Edit history shows what an edit changed, and Restore '
      'earlier value adds an edit (Phase 2, L-10)', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _typedIn(db)))!;
    await _pump(tester, db, id);
    expect(find.byKey(const Key('transaction-edit-history')), findsNothing);
    await tester.tap(find.byKey(const Key('transaction-edit')));
    await _settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('add-transaction-amount')),
        matching: find.byType(TextField),
      ),
      '500',
    );
    await tester.tap(find.text('Save changes'));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('transaction-edit-history')));
    await _settle(tester);
    expect(find.text('Edit history'), findsWidgets);
    expect(find.text('Mama Mboga · KES 500'), findsOneWidget);
    expect(find.text('Amount: KES 5,000 → KES 500'), findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('Typed in'), findsOneWidget);
    expect(
      find.text('Restoring adds an edit. Nothing in this list is removed.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Restore earlier value'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if ((await _row(tester, db, id))!.amountMinor == 500000) break;
    }
    expect((await _row(tester, db, id))!.amountMinor, 500000);
    await _settle(tester);
    // Both edits stay listed; the restore is the newest.
    expect(find.text('Amount: KES 500 → KES 5,000'), findsOneWidget);
    expect(find.text('Amount: KES 5,000 → KES 500'), findsOneWidget);
    expect(find.textContaining('You · Restore'), findsOneWidget);
  });

  testAppWidgets('the sheet offers Undo last edit once edited, and it '
      'goes when there is nothing left to undo', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _typedIn(db)))!;
    await _pump(tester, db, id);
    expect(find.byKey(const Key('transaction-undo-edit')), findsNothing);
    await tester.tap(find.byKey(const Key('transaction-edit')));
    await _settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('add-transaction-amount')),
        matching: find.byType(TextField),
      ),
      '500',
    );
    await tester.tap(find.text('Save changes'));
    await _settle(tester);
    expect(find.byKey(const Key('transaction-undo-edit')), findsOneWidget);

    await tester.tap(find.byKey(const Key('transaction-undo-edit')));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if ((await _row(tester, db, id))!.amountMinor == 500000) break;
    }
    expect((await _row(tester, db, id))!.amountMinor, 500000);
    await _settle(tester);
    expect(find.byKey(const Key('transaction-undo-edit')), findsNothing);
  });

  testAppWidgets('Delete asks first, then offers Undo for ten seconds; Undo '
      'puts it back with its tags', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final id = await _typedIn(db);
      final tags = DriftTagsRepository(db);
      await tags.tag(id, await tags.findOrCreate('market'));
      return id;
    }))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    expect(find.text('Delete Mama Mboga?'), findsOneWidget);
    expect(
      find.text(
        "5,000 from Cash on 19 Nov. It leaves your totals and Cash's "
        'balance. You can bring it back from Deleted transactions for 30 days.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep'));
    await _settle(tester);
    expect(await _row(tester, db, id), isNotNull);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await _settle(tester);
    expect(await _row(tester, db, id), isNull);
    expect(find.text('Deleted Mama Mboga.'), findsOneWidget);
    final note = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(note.duration, const Duration(seconds: 10));
    expect(note.persist, isFalse);
    // A note from the theme, as every note is: no colours of its own.
    expect(note.backgroundColor, isNull);
    expect(note.action!.textColor, isNull);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect((await _row(tester, db, id))!.amountMinor, 500000);
    final tags = await tester.runAsync(
      () => DriftTagsRepository(db).tagsOf(id),
    );
    expect(tags!.map((t) => t.name), ['market']);
  });

  testAppWidgets('deleting the money lent from it names the loan', (
    tester,
  ) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final id = await _typedIn(db);
      await DriftLoanLinksRepository(db).lend(
        id,
        person: 'Test Grace',
        amountMinor: 500000,
        lentOn: CalendarDate(2026, 11, 19),
      );
      return id;
    }))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    expect(
      find.textContaining('The loan to Test Grace goes with it.'),
      findsOneWidget,
    );
  });

  testAppWidgets('the loan still says it goes when the delete also reaches '
      'a bill (L-3)', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final id = await _typedIn(db);
      await DriftLoanLinksRepository(db).lend(
        id,
        person: 'Test Grace',
        amountMinor: 500000,
        lentOn: CalendarDate(2026, 11, 19),
      );
      final item = await db
          .into(db.budgetItems)
          .insert(
            BudgetItemsCompanion.insert(
              month: 202611,
              name: 'School trip',
              amountMinor: 500000,
              kind: BudgetItemKind.oneOff,
            ),
          );
      await db
          .into(db.billAllocations)
          .insert(
            BillAllocationsCompanion.insert(
              transactionId: id,
              budgetItemId: Value(item),
              amountMinor: 500000,
              currency: 'KES',
              createdAt: DateTime.utc(2026, 11, 19),
            ),
          );
      return id;
    }))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    expect(find.byKey(const Key('delete-impact-go')), findsOneWidget);
    expect(find.text('The loan to Test Grace goes with it.'), findsOneWidget);
  });

  testAppWidgets('screen 3: an own move says what changes on each side and '
      'deletes both; Undo brings both back', (tester) async {
    final db = openTestDatabase();
    final (out, into) = (await tester.runAsync(() async {
      final transactions = DriftTransactionsRepository(db);
      final out = await _typedIn(db);
      final into = await transactions.add(
        TransactionsCompanion.insert(
          accountId: await _account(db, 'KCB', AccountType.bank),
          occurredAt: DateTime.utc(2026, 11, 19, 5, 20),
          amountMinor: 500000,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
        ),
      );
      await transactions.match(out, into);
      return (out, into);
    }))!;
    await _pump(tester, db, out);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    expect(find.text('Delete this own move?'), findsOneWidget);
    expect(find.text('+5,000 back'), findsOneWidget);
    expect(find.text('−5,000 off'), findsOneWidget);
    expect(find.textContaining('Both sides go together.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-impact-go')));
    await _settle(tester);
    expect(await _row(tester, db, out), isNull);
    expect(await _row(tester, db, into), isNull);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect((await _row(tester, db, out))!.transferPairId, into);
    expect((await _row(tester, db, into))!.transferPairId, out);
  });

  testAppWidgets('HX-41: an own move deletes both sides by default; one '
      'side only is still offered, and leaves the other unpaired', (
    tester,
  ) async {
    final db = openTestDatabase();
    final (out, into) = (await tester.runAsync(() async {
      final transactions = DriftTransactionsRepository(db);
      final out = await _typedIn(db);
      final into = await transactions.add(
        TransactionsCompanion.insert(
          accountId: await _account(db, 'KCB', AccountType.bank),
          occurredAt: DateTime.utc(2026, 11, 19, 5, 20),
          amountMinor: 500000,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
        ),
      );
      await transactions.match(out, into);
      return (out, into);
    }))!;
    await _pump(tester, db, out);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    // The filled, first choice deletes both.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('delete-impact-go')))
          .child,
      isA<Text>().having((t) => t.data, 'data', 'Delete both'),
    );
    expect(find.text('Delete this side only'), findsOneWidget);
    expect(
      find.textContaining('The side on KCB stays on its own'),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const Key('delete-impact-this-only')),
    );
    await tester.tap(find.byKey(const Key('delete-impact-this-only')));
    await _settle(tester);
    expect(await _row(tester, db, out), isNull);
    final left = await _row(tester, db, into);
    expect(left, isNotNull);
    expect(left!.transferPairId, isNull);
  });

  testAppWidgets('D-13: one an invoice payment holds is refused, naming the '
      'invoice; nothing changes', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final id = await _typedIn(db);
      final at = DateTime.utc(2026, 11, 19);
      final client = await db
          .into(db.clients)
          .insert(ClientsCompanion.insert(name: 'Acme Sample', createdAt: at));
      final invoice = await db
          .into(db.invoices)
          .insert(
            InvoicesCompanion.insert(
              number: 'INV-014',
              client: 'Acme Sample',
              issuedOn: at,
              billBy: 'hours',
              hoursDetail: 'day',
              withholding: 'none',
              feesMinor: 500000,
              feesShownMinor: 500000,
              createdAt: at,
              clientId: Value(client),
            ),
          );
      await db
          .into(db.invoicePayments)
          .insert(
            InvoicePaymentsCompanion.insert(
              invoiceId: invoice,
              transactionId: Value(id),
              paidOn: at,
              appliedMinor: 500000,
              invoicedMinor: 500000,
              arrivedMinor: 500000,
              receivedMinor: 500000,
              receivedCurrency: 'KES',
              bankRateMicros: 1000000,
              referenceRateMicros: 1000000,
              createdAt: at,
            ),
          );
      return id;
    }))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    expect(find.text('Can’t delete this'), findsOneWidget);
    expect(
      find.text('It pays invoice INV-014 for Acme Sample.'),
      findsOneWidget,
    );
    expect(find.text('Open INV-014'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await _settle(tester);
    expect(await _row(tester, db, id), isNotNull);
  });

  testAppWidgets('D-16: a reimbursable expense holds its payment; Unlink '
      'from the expense, then it deletes', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _typedIn(db)))!;
    final expense = (await tester.runAsync(() async {
      final client = await db
          .into(db.clients)
          .insert(
            ClientsCompanion.insert(
              name: 'Acme Sample',
              createdAt: DateTime.utc(2026, 11, 2),
            ),
          );
      return db
          .into(db.reimbursableExpenses)
          .insert(
            ReimbursableExpensesCompanion.insert(
              clientId: Value(client),
              supplier: 'Sample Hotel',
              spentOn: 20261118,
              amountMinor: 120000,
              currency: 'KES',
              createdAt: DateTime.utc(2026, 11, 18),
              transactionId: Value(id),
            ),
          );
    }))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-delete')));
    await _settle(tester);
    expect(find.text('Can\u2019t delete this'), findsOneWidget);
    expect(
      find.text("It pays Sample Hotel for a client's expense (Acme Sample)."),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('delete-held-unlink')));
    await _settle(tester);
    expect(
      find.text('Unlinked. Delete it again to remove it.'),
      findsOneWidget,
    );
    final kept = (await tester.runAsync(
      () => (db.select(
        db.reimbursableExpenses,
      )..where((x) => x.id.equals(expense))).getSingle(),
    ))!;
    expect(kept.transactionId, isNull);
    expect(await _row(tester, db, id), isNotNull);
  });

  testAppWidgets('read from a message: no Edit or Delete, and the sheet says '
      'why', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(
      () async => DriftTransactionsRepository(db).add(
        TransactionsCompanion.insert(
          accountId: await _account(db, 'M-Pesa', AccountType.mpesa),
          occurredAt: DateTime.utc(2026, 11, 18, 17, 15),
          amountMinor: 320000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          source: TransactionSource.sms,
          counterpartyName: const Value('KAHAWA CORNER CAFE'),
          receiptNo: const Value('TKR0000001'),
          messageHash: const Value('made-up-hash-1'),
        ),
      ),
    ))!;
    await _pump(tester, db, id);

    expect(find.byKey(const Key('transaction-edit')), findsNothing);
    expect(find.byKey(const Key('transaction-delete')), findsNothing);
    expect(find.textContaining('Added by hand'), findsNothing);
    expect(
      find.text(
        "From M-Pesa's message, so its amount and date stay as the message "
        'says.',
      ),
      findsOneWidget,
    );
  });

  testAppWidgets('screen 5: a message row is corrected to money in; the '
      'message stays as it was, and Undo last edit takes it back', (
    tester,
  ) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(
      () async => DriftTransactionsRepository(db).add(
        TransactionsCompanion.insert(
          accountId: await _account(db, 'M-Pesa', AccountType.mpesa),
          occurredAt: DateTime.utc(2026, 11, 18, 17, 15),
          amountMinor: 120000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          source: TransactionSource.sms,
          counterpartyName: const Value('JAVA HOUSE'),
          receiptNo: const Value('TLE8ABC34'),
          messageHash: const Value('made-up-hash-2'),
        ),
      ),
    ))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-correct')));
    await _settle(tester);
    expect(find.text('From the message (kept as it was)'), findsOneWidget);
    expect(
      find.text('Paid 1,200 to JAVA HOUSE · Ref TLE8ABC34'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('correct-type')));
    await _settle(tester);
    await tester.tap(find.text('Money in').last);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('correct-save')));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if ((await _row(tester, db, id))!.direction ==
          TransactionDirection.inflow) {
        break;
      }
    }
    final row = (await _row(tester, db, id))!;
    expect(row.direction, TransactionDirection.inflow);
    expect((row.amountMinor, row.receiptNo), (120000, 'TLE8ABC34'));
    await _settle(tester);
    expect(find.byKey(const Key('transaction-undo-edit')), findsOneWidget);
  });

  testAppWidgets('screen 5: a message row marked not a transaction leaves, '
      'keeps its balance, and Undo brings it back', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(
      () async => DriftTransactionsRepository(db).add(
        TransactionsCompanion.insert(
          accountId: await _account(db, 'M-Pesa', AccountType.mpesa),
          occurredAt: DateTime.utc(2026, 11, 18, 17, 15),
          amountMinor: 120000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          source: TransactionSource.sms,
          counterpartyName: const Value('JAVA HOUSE'),
          receiptNo: const Value('TLE8ABC35'),
          messageHash: const Value('made-up-hash-3'),
          balanceAfterMinor: const Value(1880000),
        ),
      ),
    ))!;
    await _pump(tester, db, id);

    await tester.tap(find.byKey(const Key('transaction-correct')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('correct-type')));
    await _settle(tester);
    await tester.tap(find.text('Not a transaction').last);
    await _settle(tester);
    expect(find.byKey(const Key('correct-category')), findsNothing);
    expect(
      find.textContaining('waits in Deleted transactions for 30 days'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('correct-save')));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (await _row(tester, db, id) == null) break;
    }
    expect(await _row(tester, db, id), isNull);
    await _settle(tester);
    expect(find.text('Marked not a transaction.'), findsOneWidget);
    final kept = (await tester.runAsync(
      () => db.select(db.balanceObservations).getSingle(),
    ))!;
    expect(
      (kept.kind, kept.balanceMinor, kept.transactionId),
      ('enquiry', 1880000, null),
    );

    await tester.tap(find.text('Undo'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (await _row(tester, db, id) != null) break;
    }
    expect((await _row(tester, db, id))!.amountMinor, 120000);
  });
}
