import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/mpesa_line_accounts.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_links.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/accounts/mpesa_lines.dart';
import 'package:pesaclarity/src/domain/savings/savings_lines.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/accounts/presentation/my_accounts_settings_screen.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/features/statements/data/pdf_text_extractor.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';
import 'package:ujumbe/ujumbe.dart';

import '../helpers/test_app.dart';

// My accounts asks when one M-Shwari account already holds two M-Pesa
// lines' moves (HX-20, D-31): "Keep two" or "Same account", nothing merged
// or split before. Synthetic messages in the wording of the pack's fixtures
// (see mpesa_family_messages_test.dart): receipts, amounts and times are
// invented.

final _mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');

SmsMessage _shwariIn(String receipt, int amount, int balance, int day) =>
    SmsMessage(
      sender: 'MPESA',
      body:
          '$receipt Confirmed.Ksh$amount.00 transferred to M-Shwari account '
          'on $day/10/26 at 4:00 PM. M-PESA balance is Ksh247.50 .New '
          'M-Shwari saving account balance is Ksh$balance.00. Transaction '
          'cost Ksh.0.00',
      receivedAt: DateTime.utc(2026, 10, day, 13, 0, 5),
    );

/// M-Shwari added while M-Pesa was read as one account, then the lines
/// split: the second payment moves to line 2's account.
Future<void> _seedShared(AppDatabase db) async {
  final ingestor = SmsIngestor(
    accounts: DriftAccountsRepository(db),
    transactions: DriftTransactionsRepository(db),
    reviewInbox: DriftReviewInboxRepository(
      db,
      clock: () => DateTime.utc(2026, 10, 25),
    ),
    reads: MessageReadsRepository(db),
    parse: (packs, messages) async => parseAll(packs, messages),
  );
  await ingestor.ingest(
    [
      _shwariIn('TJA0000301', 500, 1500, 20),
      _shwariIn('TJA0000302', 200, 700, 21),
    ],
    [_mpesa],
  );
  final savings = DriftSavingsRepository(db);
  await savings.add(mshwari, at: DateTime.utc(2026, 10, 25));
  await savings.dispose();
  final wallet = (await db.select(db.accounts).get()).singleWhere(
    (a) => a.type == AccountType.mpesa,
  );
  await setLineOfAccount(db, wallet.id, '1');
  final two = await DriftAccountsRepository(db).accountForInstitution(
    'mpesa',
    name: 'M-Pesa',
    type: AccountType.mpesa,
    openingDate: DateTime.utc(2026, 10),
    currency: 'KES',
    reference: lineReference('2'),
  );
  final second = await (db.select(
    db.transactions,
  )..where((t) => t.receiptNo.equals('TJA0000302'))).getSingle();
  await DriftBalancesRepository(db).moveToAccount(second.id, two);
}

Future<void> _pump(WidgetTester tester, AppDatabase db) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        personalDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 9)),
        pdfTextExtractorProvider.overrideWithValue(null),
        activeSpaceIdProvider.overrideWith(ActiveSpaceId.new),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const MyAccountsSettingsScreen(),
      ),
    ),
  );
  await settleFrames(tester);
  await tester.pumpAndSettle();
}

Future<List<Account>> _shwari(WidgetTester tester, AppDatabase db) async => [
  for (final a in (await tester.runAsync(() => db.select(db.accounts).get()))!)
    if (a.product == 'mshwari') a,
];

void main() {
  testAppWidgets('asks whether two lines are two accounts, with what each '
      'line reported', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _seedShared(db));
    await _pump(tester, db);

    expect(
      find.text('M-Shwari messages came from Line 1 and Line 2'),
      findsOneWidget,
    );
    expect(find.text('Are they two accounts?'), findsOneWidget);
    expect(find.text('Keep two'), findsOneWidget);
    expect(find.text('Same account'), findsOneWidget);
    expect(find.text('M-Shwari · Line 1'), findsOneWidget);
    expect(find.text('M-Shwari · Line 2'), findsOneWidget);
    expect(find.text('Reported balance: KES 1,500'), findsOneWidget);
    expect(find.text('Reported balance: KES 700'), findsOneWidget);
    expect(find.text('Nothing is merged without your answer.'), findsOneWidget);
    // Keep two is the primary answer.
    expect(
      find.ancestor(
        of: find.text('Keep two'),
        matching: find.byType(FilledButton),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Same account'),
        matching: find.byType(OutlinedButton),
      ),
      findsOneWidget,
    );
    // Nothing was merged or split by asking.
    expect(await _shwari(tester, db), hasLength(1));
  });

  testAppWidgets('"Keep two" gives line 2 its own account and the question '
      'goes', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _seedShared(db));
    await _pump(tester, db);

    await tester.tap(find.byKey(const Key('savings-lines-mshwari-apart')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    await tester.pumpAndSettle();

    final kept = await _shwari(tester, db);
    expect(kept, hasLength(2));
    expect(kept.map((a) => a.reference), containsAll([null, 'mshwari:2']));
    expect(
      find.text('M-Shwari messages came from Line 1 and Line 2'),
      findsNothing,
    );
    expect(await tester.runAsync(() => savingsLineAnswers(db)), {
      'mshwari': linesApart,
    });
  });

  testAppWidgets('"Same account" is remembered and the question does not '
      'return', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _seedShared(db));
    await _pump(tester, db);

    await tester.tap(find.byKey(const Key('savings-lines-mshwari-together')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    await tester.pumpAndSettle();

    expect(await _shwari(tester, db), hasLength(1));
    expect(
      find.text('M-Shwari messages came from Line 1 and Line 2'),
      findsNothing,
    );
    expect(await tester.runAsync(() => savingsLineAnswers(db)), {
      'mshwari': linesTogether,
    });
    // Opened again: still not asked.
    await _pump(tester, db);
    expect(
      find.text('M-Shwari messages came from Line 1 and Line 2'),
      findsNothing,
    );
  });
}
