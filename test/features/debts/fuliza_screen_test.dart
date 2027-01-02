// Phase 3, screen Fuliza (doc 26 §5, D-23): the owner's six messages of
// 29 Dec 2026, read end to end, and the screen shows the figures worked
// out by hand in doc 26 §1: nothing owed, the 871.12 repayment split into
// this draw 407.00, its access fee 4.07 and 460.05 owed before the
// records, and the 362.17 no entry explains as the balance check's card.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/debts/presentation/fuliza_screen.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import '../../money_audit/fuliza_sequence_messages.dart' as dec29;

void main() {
  testAppWidgets('the 29 Dec repayment, split by the records', (tester) async {
    final db = openTestDatabase();
    addTearDown(db.close);
    await tester.runAsync(
      () =>
          SmsIngestor(
            accounts: DriftAccountsRepository(db),
            transactions: DriftTransactionsRepository(db),
            reviewInbox: DriftReviewInboxRepository(db),
          ).ingest(dec29.sequence(), [
            institutionCatalogue.singleWhere((i) => i.id == 'mpesa'),
          ]),
    );
    final mpesa = (await tester.runAsync(
      () => db.select(db.accounts).getSingle(),
    ))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 30, 6)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: FulizaScreen(accountId: mpesa.id),
        ),
      ),
    );
    await settleFrames(tester);

    // Whole amounts show without cents, as everywhere in the app.
    expect(find.text('KES 0'), findsOneWidget, reason: 'nothing owed');
    expect(find.text('29 DEC'), findsOneWidget);
    expect(find.text('Repayment'), findsOneWidget);
    expect(find.text('−871.12'), findsOneWidget);
    expect(find.text('Draw, 29 Dec'), findsOneWidget);
    expect(find.text('407'), findsNWidgets(2), reason: 'split and draw');
    expect(find.text('Access fees'), findsOneWidget);
    expect(find.text('4.07'), findsOneWidget);
    expect(find.text(FulizaText.beforeRecords), findsOneWidget);
    expect(find.text('460.05'), findsOneWidget);
    expect(find.text(FulizaText.notExplained), findsNothing);
    expect(find.textContaining('fee 4.07 · total 871.12'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('fuliza-gap-add')),
      200,
    );
    expect(
      find.textContaining('+362.17 on M-Pesa that no entry explains'),
      findsOneWidget,
    );
  });
}
