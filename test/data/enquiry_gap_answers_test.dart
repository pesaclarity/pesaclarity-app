// L-4, D-19 (Phase 2): a gap that closes on a kept balance enquiry takes
// the same answers as any gap, kept by the enquiry (observation_id), with
// no transaction as its checkpoint. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/balance_records_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/period_close.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late int mpesa;
  late int observation;
  final at = DateTime.utc(2026, 11, 20, 6);

  setUp(() async {
    db = openTestDatabase();
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
            openingBalanceMinor: const Value(100000),
          ),
        );
    observation = await db
        .into(db.balanceObservations)
        .insert(
          BalanceObservationsCompanion.insert(
            accountId: Value(mpesa),
            at: at,
            balanceMinor: 90000,
            currency: 'KES',
            kind: 'enquiry',
            recordedAt: at,
            messageHash: const Value('sample-enquiry'),
          ),
        );
  });

  tearDown(() => db.close());

  test(
    'kept enquiries are read for the check, in the account currency',
    () async {
      expect(
        [
          for (final q in await keptEnquiries(db))
            (q.observationId, q.accountId, q.at.toUtc(), q.balanceMinor),
        ],
        [(observation, mpesa, at, 90000)],
      );
    },
  );

  test('Still waiting on an enquiry gap is kept by the enquiry, with no '
      'checkpoint, and read back for it', () async {
    final opening = AccountOpening(
      id: mpesa,
      type: AccountType.mpesa,
      openingBalanceMinor: 100000,
      openingDate: DateTime.utc(2026, 11),
      openingSource: BalanceSource.userSet,
    );
    final gap = checkAccount(
      opening,
      const [],
      enquiries: await keptEnquiries(db),
    ).gaps.single;
    expect(gap.to.enquiryObservationId, observation);

    final controls = LedgerControlsRepository(db);
    await controls.keepException(
      gap,
      currency: 'KES',
      choice: ExceptionChoice.stillWaiting,
      reason: 'Waiting for the statement',
      at: at,
    );
    final row = await db.select(db.reconciliationExceptions).getSingle();
    expect((row.checkpointId, row.observationId), (null, observation));
    expect(
      (await controls.exceptionFor(gap))?.reason,
      'Waiting for the statement',
    );

    // A second answer updates the same row.
    await controls.keepException(
      gap,
      currency: 'KES',
      choice: ExceptionChoice.ignored,
      reason: 'Fine as it is',
      at: at,
    );
    expect(await db.select(db.reconciliationExceptions).get(), hasLength(1));
  });
}
