import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/features/review/application/income_review_providers.dart';

import '../../domain/fixtures.dart';

class _Transactions implements TransactionsRepository {
  _Transactions(this.entries);

  final List<LedgerEntry> entries;
  DateTime? from;

  @override
  Future<List<LedgerEntry>> categoryEntries({
    required DateTime from,
    required DateTime to,
    int? tagId,
    bool dayToDayOnly = false,
  }) async {
    this.from = from;
    return entries;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('reads twelve months and lists unfiled money in', () async {
    final loan = inflow(
      at: eat(2026, 11, 10),
      amount: kes(15000),
      kind: TransactionKind.bank,
      inPersonalSpace: true,
    );
    final repo = _Transactions([loan]);
    final container = ProviderContainer(
      overrides: [
        transactionsRepositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(() => eat(2026, 11, 20)),
        ledgerChangesProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);
    final r = await container.read(incomeReclassificationProvider.future);
    expect(r.reviewQueue, [loan]);
    // December 2025 to November 2026: twelve months.
    expect(repo.from!.add(const Duration(days: 1)).toUtc().month, 12);
    expect(repo.from!.add(const Duration(days: 1)).toUtc().year, 2025);
  });
}
