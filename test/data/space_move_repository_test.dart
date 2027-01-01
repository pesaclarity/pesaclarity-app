import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/space_move_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';

import 'package:ujumbe/ujumbe.dart' show SmsMessage;

import '../helpers/sms_samples.dart';

void main() {
  late AppDatabase personal;
  late AppDatabase business;
  late DriftSpaceMoveRepository moves;
  late int mpesa;

  TransactionsCompanion sale(int accountId, {String key = 'QK1|150000|t'}) =>
      TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: DateTime.utc(2026, 11, 3, 9),
        amountMinor: 150000,
        direction: TransactionDirection.inflow,
        kind: const Value(TransactionKind.received),
        source: TransactionSource.sms,
        counterpartyName: const Value('TEST CUSTOMER'),
        receiptNo: const Value('QK1'),
        dedupeKey: Value(key),
      );

  setUp(() async {
    personal = AppDatabase(NativeDatabase.memory());
    business = AppDatabase(NativeDatabase.memory());
    await business.becomeSpace(SpaceKind.business);
    moves = DriftSpaceMoveRepository(
      personal,
      (spaceId) async => (business, false),
    );
    mpesa = await personal
        .into(personal.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
            institutionId: const Value('mpesa'),
          ),
        );
  });

  tearDown(() async {
    await personal.close();
    await business.close();
  });

  test("switches a transaction onto the owner's account, with its category "
      'key, and leaves its balance record', () async {
    final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
    final received = await (personal.select(
      personal.categories,
    )..where((c) => c.key.equals('money_received'))).getSingle();
    await (personal.update(personal.transactions)
          ..where((t) => t.id.equals(id)))
        .write(TransactionsCompanion(categoryOverrideId: Value(received.id)));

    await moves.move(id, 'abc123');

    expect(await personal.select(personal.transactions).get(), isEmpty);
    final moved = await business.select(business.transactions).getSingle();
    expect(moved.amountMinor, 150000);
    expect(moved.receiptNo, 'QK1');
    // No M-Pesa account in the business: the owner's account on
    // Personal's M-Pesa (decision 0027).
    final account = await business.select(business.accounts).getSingle();
    expect(account.type, AccountType.ownersAccount);
    expect(account.institutionId, isNull);
    expect(account.linkedSpaceId, personalSpaceId);
    expect(account.linkedAccountId, mpesa);
    expect(account.name, 'Your M-Pesa');
    expect(moved.accountId, account.id);
    expect(moved.linkId, isNotNull);
    expect(moved.linkedSpaceId, personalSpaceId);
    final record = await personal.select(personal.balanceRecords).getSingle();
    expect(record.accountId, mpesa);
    expect(record.amountMinor, 150000);
    expect(record.linkId, moved.linkId);
    expect(record.spaceId, 'abc123');
    final category = await (business.select(
      business.categories,
    )..where((c) => c.id.equals(moved.categoryOverrideId!))).getSingle();
    expect(category.key, 'money_received');

    // Reading the same message again in Personal does not bring it back.
    final added = await DriftTransactionsRepository(personal)
        .addNew([sale(mpesa)]);
    expect(added, 0);
    final other = await DriftTransactionsRepository(personal)
        .addNew([sale(mpesa, key: 'QK2|150000|t')]);
    expect(other, 1);
  });

  test('money in switched to a business, with a category it lacks, waits '
      'for one there: never filed as Sales (HX-6, HX-10)', () async {
    final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
    final betting = await (personal.select(
      personal.categories,
    )..where((c) => c.key.equals('betting'))).getSingle();
    await (personal.update(personal.transactions)
          ..where((t) => t.id.equals(id)))
        .write(TransactionsCompanion(categoryOverrideId: Value(betting.id)));

    await moves.move(id, 'abc123');
    final moved = await business.select(business.transactions).getSingle();
    expect(moved.categoryOverrideId, isNull);
  });

  // The balance a message reported is the balance of the space that reads
  // its account (decision 0027, alternative D).
  group('the balance the message reported', () {
    TransactionsCompanion withBalances(int accountId) =>
        sale(accountId).copyWith(
          balanceAfterMinor: const Value(3846900),
          claimedBalanceMinor: const Value(3846900),
          owedAfterMinor: const Value(30300),
          owedDueAt: Value(DateTime.utc(2026, 12, 3)),
        );

    Future<void> reads(AppDatabase db) => db
        .into(db.selectedInstitutions)
        .insert(
          SelectedInstitutionsCompanion.insert(
            institutionId: 'mpesa',
            selectedAt: DateTime.utc(2026),
          ),
        );

    void expectNoBalance(TransactionRecord moved) {
      expect(moved.balanceAfterMinor, isNull);
      expect(moved.claimedBalanceMinor, isNull);
      expect(moved.owedAfterMinor, isNull);
      expect(moved.owedDueAt, isNull);
    }

    test('stays behind when the payment moves out of the space that reads '
        'its account', () async {
      await reads(personal);
      final id = await DriftTransactionsRepository(personal)
          .add(withBalances(mpesa));

      await moves.move(id, 'shop1');

      final moved = await business.select(business.transactions).getSingle();
      expect(moved.amountMinor, 150000);
      expect(moved.receiptNo, 'QK1');
      expectNoBalance(moved);
    });

    test('stays behind when neither space reads the account', () async {
      final id = await DriftTransactionsRepository(personal)
          .add(withBalances(mpesa));

      await moves.move(id, 'shop1');

      expectNoBalance(await business.select(business.transactions).getSingle());
    });

    test('comes along when the payment moves into the space that reads its '
        'account', () async {
      // A payment moved into the shop before balances stayed behind, moved
      // back to Personal, which reads the line.
      await reads(personal);
      final shopMpesa = await business
          .into(business.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: DateTime.utc(2026),
              institutionId: const Value('mpesa'),
            ),
          );
      final id = await DriftTransactionsRepository(business)
          .add(withBalances(shopMpesa));

      await DriftSpaceMoveRepository(
        business,
        (_) async => (personal, false),
        sourceSpaceId: 'shop1',
      ).move(id, personalSpaceId);

      final back = await personal.select(personal.transactions).getSingle();
      expect(back.balanceAfterMinor, 3846900);
      expect(back.claimedBalanceMinor, 3846900);
      expect(back.owedAfterMinor, 30300);
      expect(
        back.owedDueAt?.isAtSameMomentAs(DateTime.utc(2026, 12, 3)),
        isTrue,
      );
    });
  });

  // A debt or goal belongs to its own space: its row id means another debt
  // or goal, or none, in any other. Synthetic messages only.
  group('a payment linked to a debt or goal', () {
    final today = CalendarDate(2026, 11, 20);
    late DriftDebtsRepository personalDebts;

    /// Reads [messages] into Personal as its KCB account's; a loan
    /// repayment is linked to its debt on the way (linkLoanRepayment).
    Future<void> read(List<SmsMessage> messages) async {
      final summary =
          await SmsIngestor(
            accounts: DriftAccountsRepository(personal),
            transactions: DriftTransactionsRepository(personal),
            reviewInbox: DriftReviewInboxRepository(personal),
            parse: (packs, messages) async => parseAll(packs, messages),
          ).ingest(messages, [
            institutionCatalogue.singleWhere((i) => i.id == 'kcb'),
          ]);
      expect(summary.added, messages.length);
    }

    Future<List<TransactionRecord>> repayments() => (personal.select(
      personal.transactions,
    )..orderBy([(t) => OrderingTerm.asc(t.occurredAt)])).get();

    Future<Debt> loan() async =>
        (await personalDebts.debts(today: today)).single;

    final november = kcbLoanRepaid(
      '5,000.00',
      '15,000.00',
      DateTime.utc(2026, 11, 18, 7),
    );
    final october = kcbLoanRepaid(
      '5,000.00',
      '20,000.00',
      DateTime.utc(2026, 10, 18, 7),
      due: '05/11/2026',
    );

    setUp(() => personalDebts = DriftDebtsRepository(personal));

    test('moved to a business that owes a supplier, it does not pay the '
        'supplier', () async {
      await read([november]);
      final repayment = (await repayments()).single;
      final debt = await personal.select(personal.debts).getSingle();
      expect((repayment.debtId, debt.lender), (debt.id, 'KCB Salary Advance'));
      // The shop's first debt has the same row id as Personal's loan.
      final supplier = await business
          .into(business.debts)
          .insert(
            DebtsCompanion.insert(
              lender: 'Unga Wholesalers',
              type: DebtType.supplier,
              startingBalanceMinor: 2000000,
              isFormal: const Value(false),
            ),
          );
      expect(supplier, debt.id);

      await moves.move(repayment.id, 'shop1');

      final moved = await business.select(business.transactions).getSingle();
      expect(moved.debtId, isNull);
      expect(moved.amountMinor, 500000);
      final owed = (await DriftDebtsRepository(business).debts(today: today))
          .single;
      expect((owed.lender, owed.balanceMinor), ('Unga Wholesalers', 2000000));
    });

    test('moved to a space with no debts, it moves', () async {
      await read([november]);
      await moves.move((await repayments()).single.id, 'shop1');

      expect(await repayments(), isEmpty);
      final moved = await business.select(business.transactions).getSingle();
      expect(moved.debtId, isNull);
      expect(await business.select(business.debts).get(), isEmpty);
    });

    test('the space it left stops counting it: the loan is as it was before '
        'that payment', () async {
      await read([november]);
      var debt = await loan();
      expect(debt.balanceMinor, 1500000);
      expect(debt.nextDue!.date, CalendarDate(2026, 12, 5));

      await moves.move((await repayments()).single.id, 'shop1');

      debt = await loan();
      // KES 20,000.00: what was owed before the KES 5,000.00 now elsewhere.
      expect(debt.balanceMinor, 2000000);
      expect(debt.nextDue, isNull);
      expect(debt.lastPayment, isNull);
      final row = await personal.select(personal.debts).getSingle();
      expect((row.balanceMinor, row.balanceAsOf), (null, null));
      expect((row.nextDueDay, row.nextDueSetAt), (null, null));
    });

    test('with an earlier repayment still there, the loan goes back to what '
        'its message said', () async {
      await read([october, november]);
      final [first, second] = await repayments();
      expect((await loan()).balanceMinor, 1500000);

      await moves.move(second.id, 'shop1');

      final debt = await loan();
      expect(debt.balanceMinor, 2000000);
      expect(debt.nextDue!.date, CalendarDate(2026, 11, 5));
      expect(
        debt.nextDue!.source!.readAt.toUtc(),
        DateTime.utc(2026, 10, 18, 7),
      );
      expect(debt.lastPayment, (
        date: CalendarDate(2026, 10, 18),
        amountMinor: 500000,
      ));
      final row = await personal.select(personal.debts).getSingle();
      expect(row.nextDueTransactionId, first.id);
    });

    test('moving an earlier repayment leaves what the newest message '
        'said', () async {
      await read([october, november]);
      final [first, second] = await repayments();

      await moves.move(first.id, 'shop1');

      final debt = await loan();
      expect(debt.balanceMinor, 1500000);
      expect(debt.nextDue!.date, CalendarDate(2026, 12, 5));
      final row = await personal.select(personal.debts).getSingle();
      expect(row.nextDueTransactionId, second.id);
    });

    test('a balance or due date the person set since stays', () async {
      await read([november]);
      final id = (await loan()).id;
      await personalDebts.confirmBalance(
        id,
        1400000,
        DateTime.utc(2026, 11, 19),
      );
      await personalDebts.setNextDue(
        id,
        CalendarDate(2026, 12, 10),
        DateTime.utc(2026, 11, 19),
      );

      await moves.move((await repayments()).single.id, 'shop1');

      final debt = await loan();
      expect(debt.balanceMinor, 1400000);
      expect(debt.nextDue!.date, CalendarDate(2026, 12, 10));
    });

    test('a payment the person linked by hand: the debt is owed in full '
        'again once it moves', () async {
      final debt = await personalDebts.add(
        DebtsCompanion.insert(
          lender: 'Test Bank',
          type: DebtType.bankLoan,
          startingBalanceMinor: 1000000,
        ),
      );
      final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
      await (personal.update(
        personal.transactions,
      )..where((t) => t.id.equals(id))).write(
        const TransactionsCompanion(
          direction: Value(TransactionDirection.outflow),
        ),
      );
      await personalDebts.linkRepayment(id, debt);
      expect((await loan()).balanceMinor, 850000);

      await moves.move(id, 'shop1');

      expect((await loan()).balanceMinor, 1000000);
      final moved = await business.select(business.transactions).getSingle();
      expect(moved.debtId, isNull);
    });

    test('moved back, it comes back without its link: the person links it '
        'again', () async {
      await read([november]);
      await moves.move((await repayments()).single.id, 'shop1');
      final there = await business.select(business.transactions).getSingle();

      await DriftSpaceMoveRepository(
        business,
        (spaceId) async => (personal, false),
        sourceSpaceId: 'shop1',
      ).move(there.id, personalSpaceId);

      final back = (await repayments()).single;
      expect(back.debtId, isNull);
      expect((await loan()).balanceMinor, 2000000);
    });

    test('a goal does not cross either', () async {
      Future<int> goal(AppDatabase db, String name) => db
          .into(db.goals)
          .insert(GoalsCompanion.insert(name: name, targetMinor: 5000000));
      final mine = await goal(personal, 'School fees');
      // The same row id, another goal.
      expect(await goal(business, 'New fridge'), mine);
      final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
      await (personal.update(personal.transactions)
            ..where((t) => t.id.equals(id)))
          .write(TransactionsCompanion(goalId: Value(mine)));

      await moves.move(id, 'shop1');

      final moved = await business.select(business.transactions).getSingle();
      expect(moved.goalId, isNull);
    });

    test('a goal that the other space does not have: it still moves', () async {
      final mine = await personal
          .into(personal.goals)
          .insert(
            GoalsCompanion.insert(name: 'School fees', targetMinor: 5000000),
          );
      final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
      await (personal.update(personal.transactions)
            ..where((t) => t.id.equals(id)))
          .write(TransactionsCompanion(goalId: Value(mine)));

      await moves.move(id, 'shop1');

      expect(await personal.select(personal.transactions).get(), isEmpty);
      expect(await business.select(business.transactions).get(), hasLength(1));
    });
  });

  test('a payment into a savings account the app keeps stays, with its '
      'entry there', () async {
    // A made-up payment to the Chumz paybill, and Chumz added.
    final paid = await DriftTransactionsRepository(personal).add(
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: DateTime.utc(2026, 11, 3, 9),
        amountMinor: 100000,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.paybill),
        source: TransactionSource.sms,
        counterpartyKind: const Value(PayeeIdentifierKind.paybill),
        counterpartyValue: const Value('NABO CAPITAL LTD C2B#CH12345'),
        counterpartyName: const Value('NABO CAPITAL LTD C2B'),
        receiptNo: const Value('QK3'),
        dedupeKey: const Value('QK3|100000|t'),
      ),
    );
    final savings = DriftSavingsRepository(personal);
    addTearDown(savings.dispose);
    final chumzId = (await savings.add(
      chumz,
      at: DateTime.utc(2026, 11, 4),
    )).accountId;
    final mirror = await (personal.select(
      personal.transactions,
    )..where((t) => t.accountId.equals(chumzId))).getSingle();
    final before = await personal.select(personal.transactions).get();

    // Neither the payment nor its entry on Chumz goes on its own.
    await moves.move(paid, 'abc123');
    await moves.move(mirror.id, 'abc123');

    expect(await personal.select(personal.transactions).get(), before);
    expect(await personal.select(personal.movedTransactions).get(), isEmpty);
    expect(await business.select(business.transactions).get(), isEmpty);
    expect((await savings.account(chumzId))!.balanceMinor, 100000);
  });

  group('every column (HX-9)', () {
    /// Set on the row, so a column that is not carried shows.
    const filled = TransactionsCompanion(
      feeMinor: Value(3300),
      fxRateMicros: Value(129500000),
      fxRateCurrency: Value('USD'),
      fxRateNum: Value(259),
      fxRateDen: Value(2),
      taxKesAmountMinor: Value(1200),
      taxKesRateMicros: Value(160000),
      taxKesRateSource: Value('typed'),
      counterpartyKind: Value(PayeeIdentifierKind.phone),
      counterpartyValue: Value('0700000000'),
      item: Value('Stock'),
      interestPartMinor: Value(400),
      linkedReceiptNo: Value('QK0'),
      shareUid: Value('share-1'),
      addedBy: Value('person-a'),
      recordedBy: Value('person-b'),
      messageHash: Value('hash-1'),
      twinMessageHash: Value('hash-2'),
      balanceAfterMinor: Value(900000),
      otherBalanceMinor: Value(50000),
      claimedBalanceMinor: Value(899000),
      availableBalanceMinor: Value(880000),
      owedAfterMinor: Value(10000),
      owedDueAt: Value(null),
      autoCategorySource: Value(SuggestionSource.rules),
      autoCategoryConfidence: Value(0.9),
      readBy: Value('2'),
      hiddenFromTotals: Value(true),
    );

    /// Columns a switch sets apart, each with why. Any other column is
    /// carried as it is: a new one is carried, or listed here, never
    /// dropped without a reason.
    const apart = {
      'id': 'a row of its own there',
      'account_id': "the owner's account there",
      'category_override_id': 'the category with its key there',
      'link_id': 'the link both copies share',
      'linked_space_id': 'the space it came from',
      'route_source': 'why it moved',
      // Kept on the balance record it leaves behind, which the walk of
      // the account here still reads.
      'message_hash': 'kept with the balance record',
      'twin_message_hash': 'kept with the balance record',
      'balance_after_minor': 'kept with the balance record',
      'other_balance_minor': "names this space's other account",
      'claimed_balance_minor': 'kept with the balance record',
      'available_balance_minor': 'kept with the balance record',
      'owed_after_minor': 'kept with the balance record',
      'owed_due_at': 'kept with the balance record',
      // Rows of this space: the same id names another row there.
      'payee_id': 'a row here',
      'goal_id': 'a row here',
      'debt_id': 'a row here',
      'lent_loan_id': 'a row here',
      'transfer_pair_id': 'a row here',
      'transfer_account_id': 'a row here',
      'auto_category_id': 'a row here',
      'auto_category_source': 'goes with the suggestion here',
      'auto_category_confidence': 'goes with the suggestion here',
    };

    Future<Map<String, Object?>> columns(AppDatabase db, int id) async =>
        (await db
                .customSelect(
                  'SELECT * FROM transactions WHERE id = ?',
                  variables: [Variable(id)],
                )
                .getSingle())
            .data;

    test('switched away, each column is carried or set apart for a reason; '
        'switched back, each comes back', () async {
      final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
      await (personal.update(
        personal.transactions,
      )..where((t) => t.id.equals(id))).write(filled);
      final before = await columns(personal, id);
      expect(before.keys.toSet(), {
        for (final c in personal.transactions.$columns) c.name,
      });

      await moves.move(id, 'shop1');

      final there = await business.select(business.transactions).getSingle();
      final copy = await columns(business, there.id);
      for (final MapEntry(:key, :value) in before.entries) {
        if (apart.containsKey(key)) continue;
        expect(copy[key], value, reason: '$key is carried');
      }

      // HX-8: the balances its message printed and the one typed stay
      // here on its balance record, which the walk of the account reads.
      final record = await personal.select(personal.balanceRecords).getSingle();
      expect(record.balanceAfterMinor, 900000);
      expect(record.claimedBalanceMinor, 899000);
      expect(record.messageHash, 'hash-1');

      await DriftSpaceMoveRepository(
        business,
        (_) async => (personal, false),
        sourceSpaceId: 'shop1',
      ).move(there.id, personalSpaceId);

      final back = await personal.select(personal.transactions).getSingle();
      // And come back as the account's observations once it is back.
      expect(
        {
          for (final o in await (personal.select(
            personal.balanceObservations,
          )..where((o) => o.transactionId.equals(back.id))).get())
            o.kind: o.balanceMinor,
        },
        {'message': 900000, 'typed': 899000},
      );
      final returned = await columns(personal, back.id);
      const notBack = {
        'id': 'a new row',
        'route_source': 'why it moved back',
        'link_id': 'the link is ended',
        'linked_space_id': 'the link is ended',
        'category_override_id': 'the category with its key here',
        // Rows of this space a move does not keep (see "a goal does not
        // cross either"); the person links them again.
        'payee_id': 'linked again',
        'goal_id': 'linked again',
        'debt_id': 'linked again',
        'lent_loan_id': 'linked again',
        'transfer_pair_id': 'paired again',
        'transfer_account_id': 'paired again',
        'auto_category_id': 'suggested again',
        'auto_category_source': 'suggested again',
        'auto_category_confidence': 'suggested again',
        'other_balance_minor': "names this space's other account",
      };
      for (final MapEntry(:key, :value) in before.entries) {
        if (notBack.containsKey(key)) continue;
        expect(returned[key], value, reason: '$key comes back');
      }
    });
  });

  test('a balance the person typed on it stays on its open item when it '
      'moves (HX-8)', () async {
    final id = await DriftTransactionsRepository(personal).add(sale(mpesa));
    await (personal.update(personal.transactions)
          ..where((t) => t.id.equals(id)))
        .write(const TransactionsCompanion(claimedBalanceMinor: Value(420000)));
    final typed =
        await (personal.select(personal.balanceObservations)..where(
              (o) => o.transactionId.equals(id) & o.kind.equals('typed'),
            ))
            .getSingle();
    final item = await personal
        .into(personal.reconciliationItems)
        .insert(
          ReconciliationItemsCompanion.insert(
            subjectKind: 'account',
            subjectId: mpesa,
            toAt: typed.at,
            amountMinor: 5000,
            currency: 'KES',
            toObservationId: Value(typed.id),
            createdAt: typed.at,
          ),
        );

    await moves.move(id, 'shop1');

    final kept = await (personal.select(
      personal.reconciliationItems,
    )..where((r) => r.id.equals(item))).getSingle();
    expect(kept.toObservationId, isNull, reason: 'its observation went');
    expect(kept.statedMinor, 420000, reason: 'what the person typed stays');
  });
}
