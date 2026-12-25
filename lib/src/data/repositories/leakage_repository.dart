import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/insights/leakage_assessment.dart';
import '../../domain/insights/leakage_rules.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Leakage assessments (version 92, SC-7; 12-leakage-rules.md). One row per
/// component of one transaction; every state change appends an event.
/// Analytical only: nothing here posts to the journal or changes a balance.
class LeakageRepository {
  LeakageRepository(this._db);

  final AppDatabase _db;

  static String _component(LeakageComponent c) => switch (c) {
    LeakageComponent.whole => 'whole',
    LeakageComponent.fee => 'fee',
    LeakageComponent.interest => 'interest',
    LeakageComponent.fulizaCharge => 'fuliza_charge',
    LeakageComponent.exchangeCost => 'exchange_cost',
    LeakageComponent.part => 'part',
  };

  static LeakageComponent _componentOf(String s) => switch (s) {
    'fee' => LeakageComponent.fee,
    'interest' => LeakageComponent.interest,
    'fuliza_charge' => LeakageComponent.fulizaCharge,
    'exchange_cost' => LeakageComponent.exchangeCost,
    'part' => LeakageComponent.part,
    _ => LeakageComponent.whole,
  };

  /// What a component of [transactionId] amounts to now: the payment, its
  /// fee, its interest part or a split part; null when unknown.
  Future<int?> _recognised(
    int transactionId,
    LeakageComponent component,
    int? part,
    int amountMinor,
  ) async {
    final tx = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    if (tx == null) return null;
    return switch (component) {
      LeakageComponent.whole => tx.amountMinor,
      LeakageComponent.fee => tx.feeMinor,
      LeakageComponent.interest => tx.interestPartMinor,
      // Worked out from the own transfer's two sides, not stored.
      LeakageComponent.exchangeCost => amountMinor,
      LeakageComponent.fulizaCharge => tx.feeMinor,
      LeakageComponent.part =>
        (await (_db.select(_db.transactionParts)..where(
                  (p) =>
                      p.transactionId.equals(transactionId) &
                      p.position.equals(part ?? -1),
                ))
                .getSingleOrNull())
            ?.amountMinor,
    };
  }

  /// Sets the state of one component, adding the row on first use (R7 when
  /// the person marks it). The amount is capped at what the component
  /// amounts to (§5.3); a non-positive amount is refused. Returns the id.
  Future<int> assess({
    required int transactionId,
    required LeakageComponent component,
    int? partPosition,
    required int amountMinor,
    required LeakageState state,
    required DateTime at,
    String rule = 'R7',
    String? reason,
    String by = 'user',
    String? evidenceHash,
  }) => _db.transaction(() async {
    final recognised = await _recognised(
      transactionId,
      component,
      partPosition,
      amountMinor,
    );
    if (recognised == null) {
      throw ArgumentError.value(component, 'component', 'is not recorded');
    }
    final amount = amountMinor > recognised ? recognised : amountMinor;
    if (amount <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'is not positive');
    }
    final name = _component(component);
    final existing =
        await (_db.select(_db.leakageAssessments)..where(
              (a) =>
                  a.transactionId.equals(transactionId) &
                  a.component.equals(name) &
                  (partPosition == null
                      ? a.partPosition.isNull()
                      : a.partPosition.equals(partPosition)),
            ))
            .getSingleOrNull();
    final int id;
    String? from;
    if (existing == null) {
      id = await _db
          .into(_db.leakageAssessments)
          .insert(
            LeakageAssessmentsCompanion.insert(
              transactionId: transactionId,
              component: name,
              partPosition: Value(partPosition),
              amountMinor: amount,
              state: state.name,
              rules: rule,
              evidenceHash: Value(evidenceHash),
              createdAt: at,
              updatedAt: at,
            ),
          );
    } else {
      id = existing.id;
      from = existing.state;
      final rules = {...existing.rules.split(','), rule}.join(',');
      await (_db.update(
        _db.leakageAssessments,
      )..where((a) => a.id.equals(id))).write(
        LeakageAssessmentsCompanion(
          amountMinor: Value(amount),
          state: Value(state.name),
          rules: Value(rules),
          evidenceHash: evidenceHash == null
              ? const Value.absent()
              : Value(evidenceHash),
          updatedAt: Value(at),
        ),
      );
    }
    if (from != state.name) {
      await _db
          .into(_db.leakageEvents)
          .insert(
            LeakageEventsCompanion.insert(
              assessmentId: id,
              fromState: Value(from),
              toState: state.name,
              reason: Value(reason),
              at: at,
              by: by,
            ),
          );
    }
    return id;
  });

  /// Every assessment with its transaction's time and currency, and the
  /// component's amount now, for [LeakageBreakdown.of].
  Future<List<LeakageAssessment>> all() async {
    final rows = await _db
        .customSelect(
          'SELECT a.transaction_id, a.component, a.part_position, a.amount_minor, '
          'a.state, a.rules, t.occurred_at, t.currency, t.amount_minor AS whole, '
          't.fee_minor AS fee, t.interest_part_minor AS interest, '
          'p.amount_minor AS part '
          'FROM leakage_assessments a '
          'JOIN transactions t ON t.id = a.transaction_id '
          'LEFT JOIN transaction_parts p ON p.transaction_id = a.transaction_id '
          'AND p.position = a.part_position',
          readsFrom: {
            _db.leakageAssessments,
            _db.transactions,
            _db.transactionParts,
          },
        )
        .get();
    return [
      for (final r in rows)
        () {
          final component = _componentOf(r.read<String>('component'));
          return LeakageAssessment(
            transactionId: r.read<int>('transaction_id'),
            component: component,
            partPosition: r.read<int?>('part_position'),
            amountMinor: r.read<int>('amount_minor'),
            recognisedMinor: switch (component) {
              LeakageComponent.whole => r.read<int?>('whole'),
              LeakageComponent.fee ||
              LeakageComponent.fulizaCharge => r.read<int?>('fee'),
              LeakageComponent.interest => r.read<int?>('interest'),
              LeakageComponent.exchangeCost => null,
              LeakageComponent.part => r.read<int?>('part'),
            },
            state: LeakageState.values.byName(r.read<String>('state')),
            occurredAt: _db.typeMapping.read(
              DriftSqlType.dateTime,
              r.data['occurred_at'],
            )!,
            currency: r.read<String>('currency'),
            rules: r.read<String>('rules').split(','),
          );
        }(),
    ];
  }

  /// Outgoing transactions since [since] that the rules read (R1, R4, R5).
  Future<List<LeakageEvidence>> evidence({required DateTime since}) async {
    final rows = await _db
        .customSelect(
          'SELECT t.id, t.occurred_at, t.amount_minor, t.currency, t.kind, '
          't.fee_minor, t.receipt_no, '
          'COALESCE(CAST(t.payee_id AS TEXT), t.counterparty_value) AS payee, '
          'COALESCE(p.display_name, t.counterparty_name) AS payee_name '
          'FROM transactions t LEFT JOIN payees p ON p.id = t.payee_id '
          "WHERE t.direction = 'outflow' AND t.occurred_at >= ? "
          "AND t.kind IN ('till', 'paybill', 'sent', 'withdrawal', "
          "'fulizaDraw')",
          variables: [Variable(since)],
          readsFrom: {_db.transactions, _db.payees},
        )
        .get();
    return [
      for (final r in rows)
        LeakageEvidence(
          id: r.read<int>('id'),
          occurredAt: _db.typeMapping.read(
            DriftSqlType.dateTime,
            r.data['occurred_at'],
          )!,
          amountMinor: r.read<int>('amount_minor'),
          currency: r.read<String>('currency'),
          kind: r.read<String>('kind'),
          feeMinor: r.read<int>('fee_minor'),
          payeeKey: r.read<String?>('payee'),
          payeeName: r.read<String?>('payee_name'),
          receiptNo: r.read<String?>('receipt_no'),
        ),
    ];
  }

  /// Every assessment's state and evidence fingerprint by component.
  Future<Map<(int, LeakageComponent, int?), (LeakageState, String?)>>
  states() async {
    final rows = await _db.select(_db.leakageAssessments).get();
    return {
      for (final a in rows)
        (a.transactionId, _componentOf(a.component), a.partPosition): (
          LeakageState.values.byName(a.state),
          a.evidenceHash,
        ),
    };
  }

  /// Records [findings] as potential leakage. A component already assessed
  /// keeps its state (the rule is added to it); a dismissed one comes back
  /// only when its evidence changed (12 §5.8). Returns the findings still
  /// waiting for review.
  Future<List<LeakageFinding>> raise(
    List<LeakageFinding> findings, {
    required DateTime at,
  }) => _db.transaction(() async {
    final known = await states();
    final open = <LeakageFinding>[];
    for (final f in findings) {
      var waiting = false;
      for (final t in f.targets) {
        final now = known[(t.transactionId, t.component, null)];
        final state = _stateOf(now, f);
        // A confirmed component, or a dismissed one with the same evidence,
        // is the person's and is left alone.
        if (state != LeakageState.potential) continue;
        waiting = true;
        // The person's decision stands; an unchanged finding is kept.
        if (now != null && now.$1 == state && now.$2 == f.evidenceHash) {
          continue;
        }
        await assess(
          transactionId: t.transactionId,
          component: t.component,
          amountMinor: t.amountMinor,
          state: state,
          at: at,
          rule: f.rule,
          reason: now?.$1 == LeakageState.dismissed ? 'Evidence changed' : null,
          by: 'rule',
          evidenceHash: f.evidenceHash,
        );
      }
      if (waiting) open.add(f);
    }
    return open;
  });

  /// The findings of [findings] still waiting for review, as [raise] would
  /// return them, without recording anything.
  Future<List<LeakageFinding>> waiting(List<LeakageFinding> findings) async {
    final known = await states();
    return [
      for (final f in findings)
        if (f.targets.any(
          (t) =>
              _stateOf(known[(t.transactionId, t.component, null)], f) ==
              LeakageState.potential,
        ))
          f,
    ];
  }

  /// A target's state for finding [f], given what is stored ([now]): new
  /// ones, and dismissed ones whose evidence changed, wait as potential.
  static LeakageState _stateOf(
    (LeakageState, String?)? now,
    LeakageFinding f,
  ) => switch (now) {
    null => LeakageState.potential,
    (LeakageState.dismissed, final hash) when hash != f.evidenceHash =>
      LeakageState.potential,
    (final s, _) => s,
  };

  /// Confirms or dismisses every component of [finding].
  Future<void> decide(
    LeakageFinding finding,
    LeakageState state, {
    required DateTime at,
    String? reason,
  }) => _db.transaction(() async {
    for (final t in finding.targets) {
      await assess(
        transactionId: t.transactionId,
        component: t.component,
        amountMinor: t.amountMinor,
        state: state,
        at: at,
        rule: finding.rule,
        reason: reason,
        evidenceHash: finding.evidenceHash,
      );
    }
  });

  /// The state changes of one assessment, oldest first.
  Future<List<LeakageEventRow>> events(int assessmentId) =>
      (_db.select(_db.leakageEvents)
            ..where((e) => e.assessmentId.equals(assessmentId))
            ..orderBy([(e) => OrderingTerm.asc(e.id)]))
          .get();
}

final leakageRepositoryProvider = Provider<LeakageRepository>(
  (ref) => LeakageRepository(ref.watch(appDatabaseProvider)),
);
