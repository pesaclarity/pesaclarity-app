// Typed exchange rates: a comma is never guessed. Synthetic values only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  final bad = throwsA(isA<InvalidRateError>());

  group('decimal point (1,234.56)', () {
    test('plain and grouped rates parse exactly', () {
      expect(parseRateMicros('147.34'), 147340000);
      expect(parseRateMicros(' 147.34 '), 147340000);
      expect(parseRateMicros('1,234.5'), 1234500000);
      expect(parseRateMicros('1,234,567'), 1234567000000);
      expect(parseRateMicros('0.000001'), 1);
    });

    test('a comma that is not a thousands group is refused', () {
      for (final t in [
        '147,34',
        '1,47.34',
        '1,2345',
        ',5',
        '1,,234',
        '1.234,5',
      ]) {
        expect(() => parseRateMicros(t), bad, reason: t);
      }
    });
  });

  group('decimal comma (1.234,56)', () {
    const comma = RateDecimal.comma;
    test('decimal comma and dot groups parse exactly', () {
      expect(parseRateMicros('147,34', decimal: comma), 147340000);
      expect(parseRateMicros('1.234,5', decimal: comma), 1234500000);
      expect(parseRateMicros('1 234,5', decimal: comma), 1234500000);
      expect(parseRateMicros('129', decimal: comma), 129000000);
    });

    test('a dot that is not a thousands group is refused', () {
      for (final t in ['147.34', '1.47,34', '1,2,3', '1.234.5', '1,234.5']) {
        expect(() => parseRateMicros(t, decimal: comma), bad, reason: t);
      }
    });
  });

  test('the error says why', () {
    expect(
      () => parseRateMicros('147,34'),
      throwsA(
        isA<InvalidRateError>().having(
          (e) => e.message,
          'message',
          contains('comma'),
        ),
      ),
    );
  });

  test('a typed rate keeps its text and separator', () {
    final r = RateChoice.entered(
      from: 'EUR',
      to: 'KES',
      text: '147,34',
      decimal: RateDecimal.comma,
      effectiveFrom: CalendarDate(2026, 10, 31),
    );
    expect((r.rateMicros, r.enteredText), (147340000, '147,34'));
  });
}
