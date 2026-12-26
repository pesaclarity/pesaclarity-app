import '../time/calendar.dart';

/// Money into a pocket (positive) or out of it (negative).
class PocketFlow {
  const PocketFlow(this.at, this.amountMinor);

  final DateTime at;

  /// Signed: paid in is positive, taken out negative.
  final int amountMinor;
}

/// A balance for a pocket, as the savings app showed it: typed by the
/// person, or printed in a message ([fromMessage]).
class PocketReading {
  const PocketReading({
    required this.at,
    required this.balanceMinor,
    this.gapIsInterest,
    this.fromMessage = false,
  });

  final DateTime at;
  final int balanceMinor;

  /// Whether what the balance shows beyond the records is interest: true
  /// once the person says so, or a message states interest; false once
  /// they say it is not; null while nobody has said. Only true makes
  /// interest (E1, E2, DB-25).
  final bool? gapIsInterest;

  /// Read from a message: a balance only, which says nothing about why it
  /// moved. A missed deposit message looks exactly like interest, so a gap
  /// it shows is never taken as interest.
  final bool fromMessage;
}

/// What one typed balance showed that the money paid in and taken out does
/// not explain.
class ReadingOutcome {
  const ReadingOutcome({
    required this.at,
    required this.balanceMinor,
    required this.expectedMinor,
    required this.interestMinor,
    required this.correctionMinor,
    required this.isFirst,
    this.unansweredRiseMinor = 0,
    this.withinInterestCeiling = false,
  });

  final DateTime at;

  /// What the person typed.
  final int balanceMinor;

  /// What the records gave: the balance typed before, or nothing, and the
  /// money paid in and taken out since.
  final int expectedMinor;

  /// The part of the gap taken as interest, signed: below zero when a fall
  /// takes back interest shown before.
  final int interestMinor;

  /// The rest of the gap, signed: never income or spending.
  final int correctionMinor;

  /// Whether this is the pocket's first typed balance.
  final bool isFirst;

  /// A rise nobody has said is interest or not (its reading's
  /// [PocketReading.gapIsInterest] is null): part of [correctionMinor],
  /// never income, until the person answers "Was it interest?".
  final int unansweredRiseMinor;

  /// A hint only, for how the question reads: whether [unansweredRiseMinor]
  /// is no more than the balance could have earned
  /// ([interestCeilingMinor]). It never changes a figure.
  final bool withinInterestCeiling;

  int get gapMinor => balanceMinor - expectedMinor;

  /// Money the first balance showed that was there before the records
  /// start.
  int get wasThereBeforeMinor =>
      isFirst && correctionMinor > 0 ? correctionMinor : 0;

  /// Any other change nothing recorded explains, signed.
  int get otherChangeMinor => correctionMinor - wasThereBeforeMinor;
}

/// One pocket worked out from its flows and typed balances.
class PocketSettlement {
  const PocketSettlement({
    required this.outcomes,
    required this.balanceMinor,
    required this.paidInMinor,
    required this.takenOutMinor,
  });

  static const empty = PocketSettlement(
    outcomes: [],
    balanceMinor: 0,
    paidInMinor: 0,
    takenOutMinor: 0,
  );

  /// One per typed balance, oldest first.
  final List<ReadingOutcome> outcomes;

  /// What the pocket holds: the last typed balance and the flows after it,
  /// or before any balance, what was paid in less what was taken out.
  final int balanceMinor;

  /// Everything paid in and taken out, both positive.
  final int paidInMinor;
  final int takenOutMinor;

  int get interestMinor => outcomes.fold(0, (sum, o) => sum + o.interestMinor);

  int get wasThereBeforeMinor =>
      outcomes.fold(0, (sum, o) => sum + o.wasThereBeforeMinor);

  int get otherChangesMinor =>
      outcomes.fold(0, (sum, o) => sum + o.otherChangeMinor);

  /// When the balance was last typed; null when it never was.
  DateTime? get lastSetAt => outcomes.isEmpty ? null : outcomes.last.at;
}

/// The most a balance can plausibly earn in a year, as a share of what it
/// holds: well above any savings or money market rate, so real interest
/// fits under it, and far below a deposit nobody recorded.
const interestCeilingPerYear = 0.25;

/// The most interest [balanceMinor] can plausibly have earned between
/// [from] and [to] ([interestCeilingPerYear]), rounded up.
int interestCeilingMinor(int balanceMinor, DateTime from, DateTime to) {
  if (balanceMinor <= 0 || !to.isAfter(from)) return 0;
  final days = to.difference(from).inSeconds / Duration.secondsPerDay;
  return (balanceMinor * interestCeilingPerYear * days / 365).ceil();
}

/// Works out one pocket from its [flows] and the balances typed for it
/// ([readings]), in time order.
///
/// A balance covers the flows up to and including its own time. What a
/// typed balance shows beyond the balance before it and the flows since
/// (the gap) is sorted with evidence, never just to close it (E1, E2):
///
/// - The first balance is never interest: what it shows beyond the records
///   was there before they start (the messages read may go back only a few
///   months).
/// - A gap the person said is not interest is a correction.
/// - A gap a message balance shows, and one at a time in [noInterestAt]
///   (seconds since the epoch), is a change nothing explains.
/// - A rise nobody has said anything about (owner decision, 23 Dec 2026) is
///   a change nothing explains, never income, until the person answers:
///   a deposit nobody recorded looks exactly like interest. What a rise of
///   that kind could have earned ([interestCeilingMinor]) is kept as a
///   hint for the question only ([ReadingOutcome.withinInterestCeiling]).
/// - Any other gap (a rise the person said is interest, or a fall) first
///   takes back an earlier change nothing explained that went the other
///   way, such as a withdrawal recorded a few minutes after the balance
///   that already showed it. What is left of a rise is interest, whatever
///   its size; what is left of a fall takes back interest shown before (a
///   value that went up and down again earned nothing, E2), then is a
///   correction. A fall never makes interest of its own.
///
/// Nothing here is fixed when a balance is typed: when an older payment
/// turns up later, the interest of the balance that already held it
/// shrinks by that much.
PocketSettlement settlePocket({
  required Iterable<PocketFlow> flows,
  required Iterable<PocketReading> readings,
  Set<int> noInterestAt = const {},
}) {
  final moves = flows.toList()..sort((a, b) => a.at.compareTo(b.at));
  final typed = readings.toList()..sort((a, b) => a.at.compareTo(b.at));
  var paidIn = 0;
  var takenOut = 0;
  for (final m in moves) {
    if (m.amountMinor >= 0) {
      paidIn += m.amountMinor;
    } else {
      takenOut -= m.amountMinor;
    }
  }

  final outcomes = <ReadingOutcome>[];
  var running = 0;
  var next = 0;
  // Interest shown so far, net of what falls took back.
  var shown = 0;
  // Changes nothing explains so far, signed, net of what later gaps took
  // back.
  var unexplained = 0;
  for (final reading in typed) {
    while (next < moves.length && !moves[next].at.isAfter(reading.at)) {
      running += moves[next].amountMinor;
      next++;
    }
    final isFirst = outcomes.isEmpty;
    final gap = reading.balanceMinor - running;
    var interest = 0;
    var unanswered = 0;
    var withinCeiling = false;
    if (isFirst || reading.gapIsInterest == false || gap == 0) {
      // Was there before, or the person's own answer.
    } else if (reading.fromMessage ||
        noInterestAt.contains(_second(reading.at))) {
      unexplained += gap;
    } else if (reading.gapIsInterest == null && gap > 0) {
      // Nobody has said: never income until the person answers. What is
      // asked about is what a Yes would make interest: the rise left once
      // it takes back an earlier unexplained fall.
      final left = unexplained < 0 ? gap + unexplained : gap;
      unexplained += gap;
      if (left > 0) {
        unanswered = left;
        final previous = outcomes.last;
        withinCeiling =
            left <=
            interestCeilingMinor(
              previous.balanceMinor > running ? previous.balanceMinor : running,
              previous.at,
              reading.at,
            );
      }
    } else {
      var left = gap;
      // Takes back an earlier unexplained change the other way.
      if (unexplained != 0 && unexplained.sign != left.sign) {
        final back = left.abs() < unexplained.abs() ? left : -unexplained;
        unexplained += back;
        left -= back;
      }
      if (left > 0) {
        interest = left;
        shown += left;
      } else if (left < 0) {
        final back = -left < shown ? -left : shown;
        interest = -back;
        shown -= back;
        unexplained += left + back;
      }
    }
    outcomes.add(
      ReadingOutcome(
        at: reading.at,
        balanceMinor: reading.balanceMinor,
        expectedMinor: running,
        interestMinor: interest,
        correctionMinor: gap - interest,
        isFirst: isFirst,
        unansweredRiseMinor: unanswered,
        withinInterestCeiling: withinCeiling,
      ),
    );
    running = reading.balanceMinor;
  }
  for (; next < moves.length; next++) {
    running += moves[next].amountMinor;
  }
  return PocketSettlement(
    outcomes: List.unmodifiable(outcomes),
    balanceMinor: running,
    paidInMinor: paidIn,
    takenOutMinor: takenOut,
  );
}

/// What one update of an account's balances showed across its pockets.
class UpdateOutcome {
  const UpdateOutcome({
    required this.at,
    required this.balanceMinor,
    required this.interestMinor,
    required this.wasThereBeforeMinor,
    required this.otherChangesMinor,
    required this.pocketIds,
    this.unansweredRiseMinor = 0,
    this.withinInterestCeiling = false,
  });

  final DateTime at;

  /// The balances typed at this time, added up.
  final int balanceMinor;
  final int interestMinor;
  final int wasThereBeforeMinor;

  /// Signed.
  final int otherChangesMinor;

  /// The pockets a balance was typed for.
  final List<int> pocketIds;

  /// What the update's balances rose by that nobody has said is interest
  /// or not ([ReadingOutcome.unansweredRiseMinor]), added up: the "+X" of
  /// "Was the +X interest?". Part of [otherChangesMinor].
  final int unansweredRiseMinor;

  /// A hint only: whether every unanswered rise is within what its balance
  /// could have earned.
  final bool withinInterestCeiling;

  /// What the update records beside interest, signed: one correction.
  int get correctionMinor => wasThereBeforeMinor + otherChangesMinor;

  /// What the update changed the account by.
  int get changeMinor => interestMinor + correctionMinor;
}

/// Every pocket of an account worked out, and what each update showed.
class AccountSettlement {
  const AccountSettlement({required this.pockets, required this.updates});

  /// By pocket id.
  final Map<int, PocketSettlement> pockets;

  /// One per time balances were typed, oldest first.
  final List<UpdateOutcome> updates;
}

/// Works out each pocket in [flows] and [readings] (both by pocket id) with
/// [settlePocket], and adds up what the balances typed at one time showed,
/// which the account records as one interest entry and one correction.
///
/// When one update shows some pockets above their records and others below,
/// money may simply be in the wrong pocket: none of it is interest, and all
/// of it is left to explain.
///
/// The interest of an update at a time in [interestFiledElsewhereAt]
/// (seconds since the epoch) is shown as another change: the person filed
/// the entry it made as something other than income, so no page counts it
/// as interest.
AccountSettlement settleAccount({
  required Map<int, List<PocketFlow>> flows,
  required Map<int, List<PocketReading>> readings,
  Set<int> interestFiledElsewhereAt = const {},
}) {
  final settled = <int, PocketSettlement>{
    for (final id in {...flows.keys, ...readings.keys})
      id: settlePocket(
        flows: flows[id] ?? const [],
        readings: readings[id] ?? const [],
      ),
  };
  // A gap does not depend on how earlier gaps were sorted, so the first
  // pass finds the mixed updates and the second settles without them.
  final signs = <int, Set<int>>{};
  for (final s in settled.values) {
    for (final o in s.outcomes) {
      if (o.gapMinor != 0) {
        (signs[_second(o.at)] ??= {}).add(o.gapMinor.sign);
      }
    }
  }
  final mixed = {
    for (final MapEntry(key: time, value: set) in signs.entries)
      if (set.length > 1) time,
  };
  final sorted = mixed.isEmpty
      ? settled
      : {
          for (final id in settled.keys)
            id: settlePocket(
              flows: flows[id] ?? const [],
              readings: readings[id] ?? const [],
              noInterestAt: mixed,
            ),
        };
  final pockets = interestFiledElsewhereAt.isEmpty
      ? sorted
      : {
          for (final MapEntry(key: id, value: s) in sorted.entries)
            id: PocketSettlement(
              outcomes: List.unmodifiable([
                for (final o in s.outcomes)
                  interestFiledElsewhereAt.contains(_second(o.at)) &&
                          o.interestMinor != 0
                      ? ReadingOutcome(
                          at: o.at,
                          balanceMinor: o.balanceMinor,
                          expectedMinor: o.expectedMinor,
                          interestMinor: 0,
                          correctionMinor: o.gapMinor,
                          isFirst: o.isFirst,
                          unansweredRiseMinor: o.unansweredRiseMinor,
                          withinInterestCeiling: o.withinInterestCeiling,
                        )
                      : o,
              ]),
              balanceMinor: s.balanceMinor,
              paidInMinor: s.paidInMinor,
              takenOutMinor: s.takenOutMinor,
            ),
        };
  final byTime = <int, List<(int, ReadingOutcome)>>{};
  for (final MapEntry(key: id, value: s) in pockets.entries) {
    for (final outcome in s.outcomes) {
      (byTime[_second(outcome.at)] ??= []).add((id, outcome));
    }
  }
  final times = byTime.keys.toList()..sort();
  return AccountSettlement(
    pockets: pockets,
    updates: [
      for (final time in times)
        UpdateOutcome(
          at: byTime[time]!.first.$2.at,
          balanceMinor: byTime[time]!.fold(
            0,
            (sum, o) => sum + o.$2.balanceMinor,
          ),
          interestMinor: byTime[time]!.fold(
            0,
            (sum, o) => sum + o.$2.interestMinor,
          ),
          wasThereBeforeMinor: byTime[time]!.fold(
            0,
            (sum, o) => sum + o.$2.wasThereBeforeMinor,
          ),
          otherChangesMinor: byTime[time]!.fold(
            0,
            (sum, o) => sum + o.$2.otherChangeMinor,
          ),
          pocketIds: [for (final o in byTime[time]!) o.$1]..sort(),
          unansweredRiseMinor: byTime[time]!.fold(
            0,
            (sum, o) => sum + o.$2.unansweredRiseMinor,
          ),
          withinInterestCeiling: byTime[time]!.every(
            (o) => o.$2.unansweredRiseMinor == 0 || o.$2.withinInterestCeiling,
          ),
        ),
    ],
  );
}

/// Times are kept to the second, so two at the same second are one time.
int _second(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

/// A pocket as the money-back rule sees it.
typedef PocketLock = ({int id, CalendarDate? lockedUntil});

/// The pocket money taken out on [day] came from, among the account's
/// [pockets], or null when the records cannot say: the only pocket, else
/// the only pocket not locked that day. A pocket locked until a day is open
/// from that day.
int? pocketForMoneyBack(Iterable<PocketLock> pockets, CalendarDate day) {
  final all = pockets.toList();
  if (all.length == 1) return all.single.id;
  final open = [
    for (final p in all)
      if (p.lockedUntil == null || !day.isBefore(p.lockedUntil!)) p,
  ];
  return open.length == 1 ? open.single.id : null;
}
