/// [amounts], the lines of one entry at one rate, each converted with
/// [convert], adjusted so they add up to the converted total exactly
/// (Phase 1, FX-4). Each line rounds on its own; when that leaves the
/// entry a unit or more over the total, the lines whose rounding moved
/// furthest give it back, one unit each (largest remainder), so no line
/// is off by more than its own rounding. Fractions are read by converting
/// the amount scaled up, as a conversion is a rate times the amount.
/// Null when any conversion is null.
List<int>? convertLines(List<int> amounts, int? Function(int minor) convert) {
  const scale = 10000;
  final rounded = <int>[];
  final fine = <int>[];
  for (final a in amounts) {
    final r = convert(a);
    final f = convert(a * scale);
    if (r == null || f == null) return null;
    rounded.add(r);
    fine.add(f);
  }
  final total = convert(amounts.fold(0, (sum, a) => sum + a));
  if (total == null) return null;
  var over = rounded.fold(0, (sum, m) => sum + m) - total;
  while (over != 0) {
    final down = over > 0;
    var pick = -1;
    var furthest = 0;
    for (var k = 0; k < rounded.length; k++) {
      final moved = rounded[k] * scale - fine[k];
      final gives = down ? moved : -moved;
      // Ties go to the later line, so the first, usually the account's
      // own, keeps its exact conversion.
      if (pick < 0 || gives >= furthest) {
        furthest = gives;
        pick = k;
      }
    }
    rounded[pick] += down ? -1 : 1;
    over += down ? -1 : 1;
  }
  return rounded;
}
