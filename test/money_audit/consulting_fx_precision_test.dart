// Exchange-rate arithmetic: exact, overflow-safe, pairs checked, typed
// inverse rates kept as typed. Synthetic values only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/billing.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  final day = CalendarDate(2026, 10, 31);

  group('no 64-bit overflow', () {
    test('a large amount times a rate converts exactly', () {
      // EUR 90 billion at 147.34: the product needs more than 64 bits.
      expect(
        convertMinor(9000000000000, 'EUR', 'KES', 147340000),
        1326060000000000,
      );
      // Rounded half up once, on the exact product.
      expect(convertMinor(1, 'EUR', 'KES', 147345000), 147);
      expect(
        convertMinor(-9000000000000, 'EUR', 'KES', 147340000),
        -1326060000000000,
      );
    });

    test('an implied rate from large amounts is exact', () {
      expect(
        impliedRateMicros(9000000000000, 'EUR', 1326060000000000, 'KES'),
        147340000,
      );
    });

    test('mulDivRound is exact past 64 bits and rounds half away', () {
      expect(
        mulDivRound(9000000000000, 9000000000000, 9000000000000),
        9000000000000,
      );
      expect(mulDivRound(5, 1, 2), 3);
      expect(mulDivRound(-5, 1, 2), -3);
      expect(() => mulDivRound(1, 1, 0), throwsArgumentError);
    });

    test('currency digit shifts never multiply natively', () {
      // KWD (3 digits) from JPY (0 digits): a 10^3 shift on a huge amount
      // would overflow before the exact step.
      expect(
        convertMinor(9300000000000000, 'JPY', 'KWD', 2000),
        18600000000000000,
      );
      // And the other way: KWD to JPY divides by 10^3 exactly.
      expect(
        convertMinor(9000000000000, 'KWD', 'JPY', 500000000),
        4500000000000,
      );
      expect(
        impliedRateMicros(9300000000000000, 'JPY', 18600000000000000, 'KWD'),
        2000,
      );
    });

    test('a fee line prices a huge day rate exactly', () {
      final line = BillingRegister()
          .bill(
            invoiceKey: 1,
            entries: [TimeEntry(id: 1, date: day, minutes: 9000, task: 'T')],
            schedule: RateSchedule([
              DayRate(
                amountMinor: 4000000000000000,
                currency: 'EUR',
                effectiveFrom: CalendarDate(2026, 1, 1),
              ),
            ]),
          )
          .single;
      // 9,000 minutes × 4e15 ÷ 480 = 7.5e16, past 64 bits before dividing.
      expect(line.amountMinor, 75000000000000000);
    });

    test('a foreign holding keeps its cost exactly at scale', () {
      final h = ForeignHolding('USD', 'KES')
        ..add(9000000000000, 1170000000000000);
      expect(h.convert(3000000000000, 400000000000000), 10000000000000);
    });
  });

  group('currency pairs', () {
    RateChoice pair(String from, String to) => RateChoice(
      from: from,
      to: to,
      rateMicros: 1000000,
      source: RateSource.manual,
      effectiveFrom: day,
    );

    test('the same currency on both sides is refused', () {
      expect(() => pair('KES', 'KES'), throwsA(isA<InvalidCurrencyError>()));
    });

    test('an unknown or malformed code is refused', () {
      for (final (f, t) in [('XYZ', 'KES'), ('EUR', 'kes'), ('EU', 'KES')]) {
        expect(
          () => pair(f, t),
          throwsA(isA<InvalidCurrencyError>()),
          reason: '$f/$t',
        );
      }
    });

    test('a known pair is accepted', () {
      expect(pair('EUR', 'KES').label, startsWith('1 EUR = 1 KES'));
    });
  });

  group('typed the other way round', () {
    test('kept canonically; the typed rate and direction exactly', () {
      final r = RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '0.006787',
        inverse: true,
        effectiveFrom: day,
      );
      // 1 / 0.006787 = 147.340504..., to six decimals half up.
      expect(r.rateMicros, 147340504);
      expect((r.enteredText, r.enteredInverse), ('0.006787', true));
      expect(r.typedRateMicros, 6787);
      // Typed one way, the canonical rate is the typed one.
      final s = RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '147.34',
        effectiveFrom: day,
      );
      expect((s.rateMicros, s.typedRateMicros), (147340000, 147340000));
    });

    test('1,234 keeps the convention it was typed in, never re-parsed', () {
      final comma = RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '1,234',
        decimal: RateDecimal.comma,
        effectiveFrom: day,
      );
      expect((comma.rateMicros, comma.typedRateMicros), (1234000, 1234000));
      expect(comma.enteredDecimal, RateDecimal.comma);
      final point = RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '1,234',
        effectiveFrom: day,
      );
      expect(
        (point.rateMicros, point.typedRateMicros),
        (1234000000, 1234000000),
      );
      expect(point.enteredDecimal, RateDecimal.point);
      // Typed the other way round in decimal comma: direction and figure
      // kept exactly.
      final inverse = RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '0,006787',
        decimal: RateDecimal.comma,
        inverse: true,
        effectiveFrom: day,
      );
      expect(
        (inverse.typedRateMicros, inverse.enteredInverse, inverse.rateMicros),
        (6787, true, 147340504),
      );
    });

    test('a rate not typed has no typed figure', () {
      final r = RateChoice(
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        source: RateSource.client,
        effectiveFrom: day,
      );
      expect((r.typedRateMicros, r.enteredDecimal), (null, null));
    });

    test('an inverse too small to express is refused, not zero', () {
      expect(
        () => RateChoice.entered(
          from: 'KES',
          to: 'EUR',
          text: '999999999',
          inverse: true,
          effectiveFrom: day,
        ),
        throwsA(isA<InvalidRateError>()),
      );
    });
  });
}
