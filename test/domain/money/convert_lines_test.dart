import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/money/convert_lines.dart';

// Phase 1, FX-4: the lines of one entry in another currency, converted at
// one rate, add up to the converted total, and the rounding falls on the
// lines that rounded furthest, not on the largest line.

/// USD cents to KES cents at 129.2025, half away from zero.
int? _atRate(int cents) {
  final n = cents * 1292025;
  final q = (n.abs() * 2 + 10000) ~/ 20000;
  return n < 0 ? -q : q;
}

void main() {
  test('USD −0.06, 0.03 and 0.03 at 129.2025: exactly −775, 388, 387', () {
    // Alone they round to −775, 388 and 388: one over. Before, the largest
    // line took it (−776).
    expect(convertLines([-6, 3, 3], _atRate), [-775, 388, 387]);
  });

  test('lines that already add up are left as they round', () {
    expect(convertLines([-1000, 400, 600], _atRate), [
      _atRate(-1000),
      _atRate(400),
      _atRate(600),
    ]);
  });

  test('a balanced entry stays balanced for any split', () {
    for (var a = 1; a < 200; a += 7) {
      for (var b = 1; b < 200; b += 11) {
        final lines = convertLines([-(a + b), a, b], _atRate)!;
        expect(lines.fold(0, (s, m) => s + m), 0, reason: '$a + $b');
        for (final (k, m) in lines.indexed) {
          final exact = [-(a + b), a, b][k] * 129.2025;
          expect((m - exact).abs(), lessThan(1), reason: '$a + $b line $k');
        }
      }
    }
  });

  test('no rate for a line: null, never a part converted', () {
    expect(convertLines([-6, 3, 3], (m) => m == 3 ? null : m), isNull);
  });
}
