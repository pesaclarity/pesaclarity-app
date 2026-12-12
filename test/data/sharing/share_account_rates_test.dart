import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/account_rates_repository.dart';
import 'package:pesaclarity/src/domain/sharing/share_model.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../domain/fixtures.dart';
import '../../helpers/share_phones.dart';

// Savings rates and fixed deposits in a shared space. Made-up members,
// banks and amounts.

Future<int> _fixedDeposit(Phone p) async {
  final id = await p.db
      .into(p.db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'Test Bank fixed deposit',
          type: AccountType.fixedDeposit,
          openingDate: eat(2026, 11, 1),
          openingBalanceMinor: Value(kes(100000)),
        ),
      );
  await AccountRatesRepository(p.db).setFixedDeposit(
    id,
    basisPoints: 1050,
    start: CalendarDate(2026, 11, 1),
    termMonths: 6,
    paidMonthly: false,
    at: eat(2026, 11, 1, 9),
  );
  return id;
}

Future<Account> _account(Phone p, String name) =>
    (p.db.select(p.db.accounts)..where((a) => a.name.equals(name))).getSingle();

Future<AccountRateRow?> _rate(Phone p, String name) async {
  final account = await _account(p, name);
  return (p.db.select(
    p.db.accountRates,
  )..where((r) => r.accountId.equals(account.id))).getSingleOrNull();
}

void main() {
  test('a fixed deposit and its terms reach the others, and a changed or '
      'cleared rate follows', () async {
    final me = Phone('Achieng');
    final jane = Phone('Jane Wairimu');
    final mmf = await me.account('Test money market');
    await (me.db.update(me.db.accounts)..where((a) => a.id.equals(mmf))).write(
      const AccountsCompanion(type: Value(AccountType.moneyMarket)),
    );
    await AccountRatesRepository(me.db)
        .setYield(mmf, 1120, eat(2026, 11, 2, 9));
    await _fixedDeposit(me);
    await share(me, {jane: ShareRole.member});

    final there = await _account(jane, 'Test Bank fixed deposit');
    expect(there.type, AccountType.fixedDeposit);
    final terms = (await _rate(jane, 'Test Bank fixed deposit'))!;
    expect(terms.rateBasisPoints, 1050);
    expect(terms.startDay, 20261101);
    expect(terms.termMonths, 6);
    expect(terms.paidMonthly, isFalse);
    expect(terms.rateSetAt.toUtc(), eat(2026, 11, 1, 9));
    expect((await _rate(jane, 'Test money market'))!.rateBasisPoints, 1120);
    expect((await _rate(jane, 'Test money market'))!.startDay, isNull);

    // The yield changes, then is cleared: each change travels.
    await AccountRatesRepository(me.db)
        .setYield(mmf, 980, eat(2026, 11, 20, 9));
    me.now += const Duration(minutes: 5).inMilliseconds;
    await me.repo.recordLocalChanges();
    await me.sendTo(jane);
    expect((await _rate(jane, 'Test money market'))!.rateBasisPoints, 980);

    await AccountRatesRepository(me.db).setYield(mmf, null, eat(2026, 11, 21));
    me.now += const Duration(minutes: 5).inMilliseconds;
    await me.repo.recordLocalChanges();
    await me.sendTo(jane);
    expect(await _rate(jane, 'Test money market'), isNull);
    // The fixed deposit is untouched.
    expect(await _rate(jane, 'Test Bank fixed deposit'), isNotNull);
  });

  test('older versions are sent a type they know: a fixed deposit goes as '
      'a money market account, with its own type beside it', () async {
    final me = Phone('Achieng');
    final jane = Phone('Jane Wairimu');
    await _fixedDeposit(me);
    await share(me, {jane: ShareRole.member});
    final account = await _account(me, 'Test Bank fixed deposit');
    final fields = (await me.repo.log()).fields(
      ShareEntity.account,
      account.shareUid!,
    )!;
    // What a version before fixed deposits reads and stores.
    expect(fields['type'], 'moneyMarket');
    expect(fields[accountTypeField], 'fixedDeposit');
    // Jane's phone sends it back the same way, so nothing flip-flops.
    expect(await jane.repo.recordLocalChanges(), 0);
  });

  group('an account type received from another version', () {
    test('its own type when known', () {
      expect(
        receivedAccountType({
          'type': 'moneyMarket',
          accountTypeField: 'fixedDeposit',
        }),
        'fixedDeposit',
      );
      expect(receivedAccountType({'type': 'bank'}), 'bank');
    });

    test('a type this version does not know falls back to the one beside '
        'it, then to Other, never stored as it came', () {
      expect(
        receivedAccountType({
          'type': 'moneyMarket',
          accountTypeField: 'pension',
        }),
        'moneyMarket',
      );
      expect(receivedAccountType({'type': 'pension'}), 'other');
      expect(receivedAccountType({'type': 7}), 'other');
      expect(receivedAccountType(const {}), 'other');
    });

    test('only newer types are sent as another', () {
      expect(sharedAccountType('fixedDeposit'), 'moneyMarket');
      for (final t in AccountType.values) {
        if (t == AccountType.fixedDeposit) continue;
        expect(sharedAccountType(t.name), t.name);
      }
    });
  });
}
