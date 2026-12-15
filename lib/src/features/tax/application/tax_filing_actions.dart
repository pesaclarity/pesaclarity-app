import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/tax_filing_repository.dart';
import '../../../data/repositories/tax_obligations_repository.dart';
import '../../../domain/plan/plan_payment.dart';
import '../../../domain/tax/tax_estimate.dart';
import '../../../domain/tax/tax_obligations.dart';
import '../../../domain/time/calendar.dart';
import 'tax_obligations_providers.dart';
import 'tax_providers.dart';

/// Instalments the year's estimate splits into, offered to keep (mockup
/// 09 E). Every figure: verify with KRA.
class InstalmentOffer {
  const InstalmentOffer({
    required this.year,
    required this.estimateMinor,
    required this.packVersion,
    required this.instalments,
  });

  final int year;
  final int estimateMinor;
  final String packVersion;
  final List<Instalment> instalments;
}

/// The instalments to offer, or null: only for income tax, when the
/// estimate is above the pack's line and none are kept for the year yet.
/// The year is this one until its first instalment date, then the next.
final instalmentOfferProvider = FutureProvider<InstalmentOffer?>((ref) async {
  final view = await ref.watch(taxViewProvider.future);
  final kept = await ref.watch(obligationsViewProvider.future);
  if (view.kind != TaxKind.incomeTax) return null;
  final today = view.today;
  final first = view.pack.instalmentDates(today.year).first;
  final year = today.isBefore(first) ? today.year : today.year + 1;
  if (kept.obligations.any(
    (o) => o.kind == ObligationKind.instalment && o.period.startsWith('$year-'),
  )) {
    return null;
  }
  final estimate = view.income.taxMinor;
  final schedule = instalmentSchedule(view.pack, year, estimate);
  if (schedule.isEmpty) return null;
  return InstalmentOffer(
    year: year,
    estimateMinor: estimate,
    packVersion: '${view.pack.version}',
    instalments: schedule,
  );
});

/// Mark filed, its undo, and keeping instalments (mockup 09 D, E).
class TaxFilingActions {
  TaxFilingActions(this._ref);

  final Ref _ref;

  void _refresh() {
    _ref.invalidate(obligationsViewProvider);
    _ref.invalidate(instalmentOfferProvider);
  }

  /// Marks obligation [id] filed on [filedOn]: sets when it was filed,
  /// never an amount.
  Future<void> markFiled(
    int id,
    CalendarDate filedOn, {
    String? acknowledgement,
    ProofFile? proof,
  }) async {
    await _ref
        .read(taxFilingRepositoryProvider)
        .markFiled(
          id,
          filedOn.startInstant,
          acknowledgement: acknowledgement,
          proof: proof,
        );
    _refresh();
  }

  /// Undoes marking obligation [id] filed; the undo is kept in its history.
  Future<void> undoFiled(int id) async {
    await _ref
        .read(taxFilingRepositoryProvider)
        .undoFiled(id, _ref.read(clockProvider)());
    _refresh();
  }

  /// Keeps [offer]'s instalments as obligations, each once: one already
  /// kept is never rewritten.
  Future<void> createInstalments(InstalmentOffer offer) async {
    final repo = _ref.read(taxObligationsRepositoryProvider);
    final at = _ref.read(clockProvider)();
    for (final i in offer.instalments) {
      await repo.record(
        kind: ObligationKind.instalment,
        period: i.period,
        dueOn: i.dueOn,
        amountMinor: i.amountMinor,
        packVersion: offer.packVersion,
        at: at,
      );
    }
    _refresh();
  }
}

final taxFilingActionsProvider = Provider<TaxFilingActions>(
  TaxFilingActions.new,
);
