import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/tax/kenyan_rules.dart';
import 'package:pesaclarity/src/domain/tax/tax_pack.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Doc 15 §D: known Kenyan rules as dated, versioned working assumptions,
// each marked "verify with KRA". Synthetic figures for credits.
void main() {
  final pack = TaxPack.fromJson(
    (jsonDecode(File('assets/tax/tax_pack.json').readAsStringSync()) as Map)
        .cast<String, Object?>(),
  );

  test('every rule is dated, versioned, sourced and unverified', () {
    final rules = kenyanRules(pack, CalendarDate(2026, 12, 14));
    expect(rules.map((r) => r.key), contains('wht-professional'));
    for (final r in rules) {
      expect(r.verified, isFalse);
      expect(r.note, contains('Verify with KRA'));
      expect(r.source, isNotEmpty);
      expect(r.version, pack.version);
    }
    final wht = rules.firstWhere((r) => r.key == 'wht-professional');
    expect(wht.value, startsWith('5%'));
  });

  test('a rule does not reach back before its date', () {
    expect(kenyanRules(pack, CalendarDate(2026, 6, 30)), isEmpty);
  });

  test('consultancy and professional income are not under TOT', () {
    expect(totEligible(IncomeClass.professional), isFalse);
    expect(totEligible(IncomeClass.goods), isTrue);
  });

  test('WHT credits count in KES; other currencies need a rate', () {
    final c = whtCreditsInKes([
      (amountMinor: 1200000, currency: 'KES'),
      (amountMinor: 6600, currency: 'EUR'),
      (amountMinor: 300000, currency: 'KES'),
    ]);
    expect(c.kesMinor, 1500000);
    expect(c.needsRate, {'EUR': 6600});
  });
}
