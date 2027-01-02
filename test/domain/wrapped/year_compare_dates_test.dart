// Doc 27 §1.5, HX-62: the year before is compared only when both
// stretches cover every day, so both cover the same dates; otherwise the
// note gives the dates each covers. Synthetic records.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrapped_cards.dart';

import '../../helpers/wrap_ledger.dart';

var _id = 0;

int _kes(int shillings) => shillings * 100;

LedgerEntry _e(
  CalendarDate day,
  int shillings, {
  TransactionKind kind = TransactionKind.paybill,
  bool inflow = false,
  String? payee,
  int? categoryId,
  CategoryType? type = CategoryType.expense,
  int fee = 0,
}) => LedgerEntry(
  id: ++_id,
  accountId: 1,
  occurredAt: day.startInstant.add(const Duration(hours: 10)),
  amountMinor: _kes(shillings),
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  payeeName: payee,
  payeeId: payee?.hashCode,
  categoryId: categoryId,
  categoryType: type,
  feeMinor: _kes(fee),
);

/// Pay on the 1st and shopping on the 10th of each month in [months].
List<LedgerEntry> _personal(int year, Iterable<int> months, {int day = 1}) => [
  for (final m in months) ...[
    _e(
      CalendarDate(year, m, day),
      50000,
      inflow: true,
      kind: TransactionKind.received,
      payee: 'Employer',
      type: CategoryType.income,
    ),
    _e(CalendarDate(year, m, 10), 20000, kind: TransactionKind.till),
  ],
];

void main() {
  group('HX-62: both stretches complete over the same dates', () {
    test('a year so far with an empty month is not set against a whole '
        'year before', () {
      // 2025 has every month; 2026 has none in June.
      final r = wrapReview(
        [
          ..._personal(2025, [for (var m = 1; m <= 12; m++) m]),
          ..._personal(2026, [
            for (var m = 1; m <= 12; m++)
              if (m != 6) m,
          ]),
        ],
        year: 2026,
        today: CalendarDate(2026, 12, 30),
      );
      expect(r.now.coverage.complete, isFalse);
      expect(r.before, isNull);
      expect(r.beforeUncovered, isTrue);
      expect(r.inChangePercent, isNull);
      expect(
        coverageNotes(r),
        contains(
          'Covers 1 Jan to 30 Dec, with no records for June. 2025 covers 1 '
          'Jan to 30 Dec, so the two are not compared.',
        ),
      );
    });

    test('a year before whose records begin later says the dates each '
        'covers', () {
      // Records begin on 3 Mar 2025; 2026 has every month to 30 Dec.
      final r = wrapReview(
        [
          ..._personal(2025, [for (var m = 3; m <= 12; m++) m], day: 3),
          ..._personal(2026, [for (var m = 1; m <= 12; m++) m]),
        ],
        year: 2026,
        today: CalendarDate(2026, 12, 30),
      );
      expect(r.now.coverage.complete, isTrue);
      expect(r.before, isNull);
      expect(
        coverageNotes(r),
        contains(
          'Covers 1 Jan to 30 Dec. 2025 covers 3 Mar to 30 Dec, so the two '
          'are not compared.',
        ),
      );
    });

    test('records that begin even a few days in are not the same dates', () {
      // Records begin on 5 Jan 2025: once "complete", give or take a week.
      final r = wrapReview(
        [
          ..._personal(2025, [for (var m = 1; m <= 12; m++) m], day: 5),
          ..._personal(2026, [for (var m = 1; m <= 12; m++) m], day: 5),
        ],
        year: 2026,
        today: CalendarDate(2026, 12, 31),
      );
      expect(r.before, isNull);
      expect(
        coverageNotes(r),
        contains(
          'Covers 1 Jan to 31 Dec. 2025 covers 5 Jan to 31 Dec, so the two '
          'are not compared.',
        ),
      );
    });

    test('both complete over the same dates: compared, no note', () {
      final r = wrapReview(
        [
          ..._personal(2025, [for (var m = 1; m <= 12; m++) m]),
          ..._personal(2026, [for (var m = 1; m <= 12; m++) m]),
        ],
        year: 2026,
        today: CalendarDate(2026, 12, 30),
      );
      expect(r.before, isNotNull);
      expect(r.beforeUncovered, isFalse);
      expect(r.inChangePercent, 0);
      expect(
        coverageNotes(r).where((n) => n.contains('not compared')),
        isEmpty,
      );
    });
  });
}
