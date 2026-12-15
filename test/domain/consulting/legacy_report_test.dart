import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/legacy_report.dart';

// Doc 18 §11: pairs by exact facts only, never merges. Synthetic data.
void main() {
  LegacyInvoiceFacts f(
    int id, {
    bool consulting = false,
    String number = 'INV-1',
    String client = 'Northwind Sample',
    int total = 10000000,
    int day = 20261031,
    int? dup,
    String? resolution,
  }) => LegacyInvoiceFacts(
    id: id,
    number: number,
    client: client,
    clientId: null,
    issuedDay: day,
    currency: 'KES',
    totalMinor: total,
    consulting: consulting,
    duplicateOfId: dup,
    resolution: resolution,
  );

  test('same client and number is a possible duplicate', () {
    final r = legacyReport([f(1), f(2, consulting: true)]);
    expect(r.single.status, LegacyStatus.possibleDuplicate);
    expect(r.single.consulting!.id, 2);
  });

  test('same client, amount and day is a possible duplicate', () {
    final r = legacyReport([
      f(1, number: 'OLD-7'),
      f(2, consulting: true, number: 'INV-2026-047'),
    ]);
    expect(r.single.status, LegacyStatus.possibleDuplicate);
    expect(r.single.why, 'same client, amount and day');
  });

  test('another client or amount is legacy only', () {
    final r = legacyReport([
      f(1, number: 'OLD-7', total: 1),
      f(2, consulting: true, client: 'Other Sample'),
    ]);
    expect(r.single.status, LegacyStatus.legacyOnly);
  });

  test('a resolution is shown as resolved', () {
    final r = legacyReport([
      f(1, dup: 2, resolution: 'kept_both'),
      f(2, consulting: true),
    ]);
    expect(r.single.status, LegacyStatus.linkedResolved);
  });
}
