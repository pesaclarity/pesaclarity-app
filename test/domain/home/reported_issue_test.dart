import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/home/reported_issue.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

LedgerEntry _e(int id, int amount, {int account = 1, int day = 10}) =>
    LedgerEntry(
      id: id,
      accountId: account,
      occurredAt: eat(2026, 12, day, 9),
      amountMinor: amount,
      direction: TransactionDirection.outflow,
      kind: TransactionKind.till,
    );

void main() {
  final issue = ReportedIssue(
    id: 'a1',
    subject: IssueSubject.moneyOut,
    accountId: 1,
    accountName: 'M-Pesa',
    from: CalendarDate(2026, 11, 25),
    to: CalendarDate(2026, 12, 16),
    shownMinor: kes(61420),
    expectedMinor: kes(59420),
    currency: 'KES',
    note: 'Looks high',
    fingerprint: 'f',
    createdAt: DateTime.utc(2026, 12, 14, 9),
  );

  test('round-trips through JSON; a bad entry reads as null', () {
    final back = ReportedIssue.fromJson(issue.toJson())!;
    expect(back.toJson(), issue.toJson());
    expect(ReportedIssue.fromJson({'id': 'x'}), isNull);
    expect(ReportedIssue.fromJson('nope'), isNull);
  });

  test('hide keeps it open; resolve and reopen are the person\'s', () {
    final hidden = issue.copyWith(hiddenFromHome: true);
    expect(hidden.open, isTrue);
    final done = hidden.copyWith(
      status: IssueStatus.resolved,
      resolvedAt: () => DateTime.utc(2026, 12, 15),
    );
    expect(done.open, isFalse);
    final again = done.copyWith(
      status: IssueStatus.open,
      hiddenFromHome: false,
      resolvedAt: () => null,
    );
    expect(again.open, isTrue);
    expect(again.resolvedAt, isNull);
  });

  test('the fingerprint changes when records in scope change, not '
      'outside it', () {
    final a = [_e(1, kes(100)), _e(2, kes(200))];
    String scoped(List<LedgerEntry> es) => ledgerFingerprint(
      issueScope(
        es,
        accountId: 1,
        from: CalendarDate(2026, 12, 1),
        to: CalendarDate(2026, 12, 31),
      ),
    );
    final base = scoped(a);
    expect(scoped(a.reversed.toList()), base, reason: 'order does not matter');
    expect(scoped([...a, _e(3, kes(5), account: 2)]), base);
    expect(scoped([...a, _e(4, kes(5), day: 1).copyWithDay(11, 30)]), base);
    expect(scoped([_e(1, kes(100)), _e(2, kes(201))]), isNot(base));
    expect(scoped([...a, _e(5, kes(5))]), isNot(base));
    expect(scoped([a.first]), isNot(base));
  });
}

extension on LedgerEntry {
  LedgerEntry copyWithDay(int month, int day) => LedgerEntry(
    id: id,
    accountId: accountId,
    occurredAt: eat(2026, month, day, 9),
    amountMinor: amountMinor,
    direction: direction,
    kind: kind,
  );
}
