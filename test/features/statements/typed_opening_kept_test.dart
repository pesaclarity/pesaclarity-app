// Audit SS-1: an earlier statement replaced the opening balance the person
// typed, whatever its source, and the typed figure was gone. It is now kept
// as a `typed` balance observation, and where the statement disagrees the
// difference is one open reconciliation item, never a transaction.
//
// Synthetic: KCB opened by hand at 50,000 on 1 Dec 2026. A November
// statement opens at 30,000 and closes at 48,000 (a 20,000 credit, a 2,000
// debit), so on 1 Dec it says 48,000: 2,000 less than typed.
//
// The item shows on the account and in Things to sort (mockup approved 27
// Dec 2026); "The statement is right" resolves it as the person's
// correction, posting nothing, as the books already follow the statement.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/statement_imports_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/balances/application/account_items.dart';
import 'package:pesaclarity/src/features/statements/application/statement_importer.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../domain/fixtures.dart';
import '../../helpers/statement_samples.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  ParsedTransaction line(
    int day,
    int amount,
    String ref,
    int balance, {
    bool inflow = false,
  }) => ParsedTransaction(
    packId: 'kcb_statement',
    packVersion: '0.1.0',
    ruleId: 'mobi',
    type: TransactionType.bank,
    direction: inflow ? Direction.incoming : Direction.outgoing,
    amountMinor: amount,
    currency: 'KES',
    time: DateTime.utc(2026, 11, day - 1, 21),
    timeFromMessage: true,
    rawHash: 'statement-$ref',
    balanceMinor: balance,
    receipt: ref,
  );

  Future<StatementImportOutcome> importNovember() => StatementImporter(
    extractor: FakePdfTextExtractor({'kcb': mpesaStatementPages()}),
    read: (_) async => StatementRead(
      institutionId: 'kcb',
      periodStart: DateTime.utc(2026, 11),
      periodEnd: DateTime.utc(2026, 11, 30),
      transactions: [
        line(5, kes(20000), 'FT0000000021', kes(50000), inflow: true),
        line(20, kes(2000), 'FT0000000022', kes(48000)),
      ],
      openingBalanceMinor: kes(30000),
      closingBalanceMinor: kes(48000),
      unreadCount: 0,
      datesOnly: true,
      utcOffset: const Duration(hours: 3),
    ),
    accounts: DriftAccountsRepository(db),
    transactions: DriftTransactionsRepository(db),
    imports: DriftStatementImportsRepository(db),
    institutions: institutionCatalogue,
    now: () => DateTime.utc(2026, 12, 2, 9),
  ).importPdf(fakePdf('kcb'));

  test('a typed opening is kept, and the 2,000 it differs by is one open '
      'item', () async {
    final typedAt = eat(2026, 12, 1, 0);
    final kcb = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'KCB',
            type: AccountType.bank,
            openingDate: typedAt,
            institutionId: const Value('kcb'),
            openingBalanceMinor: Value(kes(50000)),
            openingBalanceSource: const Value(BalanceSource.userSet),
          ),
        );

    expect(await importNovember(), isA<StatementImported>());

    final account = await (db.select(
      db.accounts,
    )..where((a) => a.id.equals(kcb))).getSingle();
    expect(account.openingBalanceMinor, kes(30000));
    expect(account.openingBalanceSource, BalanceSource.statementImported);
    expect(account.openingDate.isAtSameMomentAs(eat(2026, 11, 1, 0)), isTrue);

    final observation = (await (db.select(
      db.balanceObservations,
    )..where((o) => o.kind.equals('typed'))).get()).single;
    expect(observation.kind, 'typed');
    expect(observation.accountId, kcb);
    expect(observation.balanceMinor, kes(50000));
    expect(observation.at.isAtSameMomentAs(typedAt), isTrue);

    final item = (await (db.select(
      db.reconciliationItems,
    )..where((r) => r.toObservationId.equals(observation.id))).get()).single;
    expect(item.status, 'open');
    expect(item.subjectKind, 'account');
    expect(item.subjectId, kcb);
    expect(item.amountMinor, kes(2000));
    expect(item.toAt.isAtSameMomentAs(typedAt), isTrue);
    expect(item.toObservationId, observation.id);
    // Nothing was invented to make them agree.
    expect(
      await (db.select(
        db.transactions,
      )..where((t) => t.kind.equalsValue(TransactionKind.correction))).get(),
      isEmpty,
    );
  });

  test('an opening the app set, not typed, is replaced as before', () async {
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'KCB',
            type: AccountType.bank,
            openingDate: eat(2026, 12, 1, 0),
            institutionId: const Value('kcb'),
          ),
        );
    expect(await importNovember(), isA<StatementImported>());
    expect(
      await (db.select(
        db.balanceObservations,
      )..where((o) => o.kind.equals('typed'))).get(),
      isEmpty,
    );
  });

  test('the item lists what was typed and what the statement said; "The '
      'statement is right" resolves it and changes no balance', () async {
    final kcb = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'KCB',
            type: AccountType.bank,
            openingDate: eat(2026, 12, 1, 0),
            institutionId: const Value('kcb'),
            openingBalanceMinor: Value(kes(50000)),
            openingBalanceSource: const Value(BalanceSource.userSet),
          ),
        );
    expect(await importNovember(), isA<StatementImported>());
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => eat(2026, 12, 2, 10)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(accountItemsProvider, (_, _) {});

    final item = (await c.read(accountItemsProvider.future)).single;
    expect(item.accountId, kcb);
    expect(item.accountName, 'KCB');
    expect(item.amountMinor, kes(2000));
    expect(item.typedMinor, kes(50000));
    // 30,000 + 20,000 - 2,000, worked out apart from the item.
    expect(item.statedMinor, kes(30000 + 20000 - 2000));

    final accountBefore = await db.select(db.accounts).get();
    final rowsBefore = await db.select(db.transactions).get();
    await acceptStatementFor(c, item);

    expect(await c.read(accountItemsProvider.future), isEmpty);
    final row = await (db.select(
      db.reconciliationItems,
    )..where((r) => r.id.equals(item.id))).getSingle();
    expect(row.status, 'resolved');
    expect(row.resolution, 'correction');
    expect(row.resolvedBy, 'person');
    expect(row.journalEntryId, isNull);
    expect(row.resolvedAt!.isAtSameMomentAs(eat(2026, 12, 2, 10)), isTrue);
    // The typed figure stays in the history; nothing else moves.
    expect(
      (await (db.select(
        db.balanceObservations,
      )..where((o) => o.kind.equals('typed'))).getSingle()).balanceMinor,
      kes(50000),
    );
    expect(await db.select(db.accounts).get(), accountBefore);
    expect(await db.select(db.transactions).get(), rowsBefore);
  });
}
