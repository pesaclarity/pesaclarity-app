// Providers that read money follow the one change source, so a write to
// the ledger reaches them without anyone invalidating them (DB-12, DB-15).
// Made-up records only.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';
import 'package:pesaclarity/src/features/wrapped/application/wrapped_providers.dart';

import '../../helpers/test_app.dart';

/// Friday 4 December 2026, 12:00 EAT.
final _now = DateTime.utc(2026, 12, 4, 9);

void main() {
  late AppDatabase db;
  late int mpesa;

  setUp(() async {
    db = openTestDatabase();
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE M-Pesa',
            type: AccountType.mpesa,
            openingBalanceMinor: const Value(5000000),
            openingDate: DateTime.utc(2026),
          ),
        );
  });

  Future<void> spend() => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: DateTime.utc(2026, 12, 3, 9),
          amountMinor: 120000,
          direction: TransactionDirection.outflow,
          source: TransactionSource.manual,
        ),
      );

  final followed = <String, ProviderListenable<AsyncValue<Object?>>>{
    'consultingWhtProvider': consultingWhtProvider,
    'yearReviewProvider': yearReviewProvider((
      year: 2026,
      spaceId: personalSpaceId,
    )),
  };

  for (final MapEntry(key: name, value: provider) in followed.entries) {
    test('$name works out again after a payment is stored', () async {
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(c.dispose);
      var builds = 0;
      c.listen(provider, (_, next) {
        if (!next.isLoading) builds++;
      }, fireImmediately: true);
      while (builds == 0) {
        await pumpEventQueue();
      }
      final before = builds;
      await spend();
      for (var i = 0; i < 20 && builds == before; i++) {
        await pumpEventQueue();
      }
      expect(builds, greaterThan(before), reason: '$name did not follow');
    });
  }
}
