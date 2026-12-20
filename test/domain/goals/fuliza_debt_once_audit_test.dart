// Audit D11 (P0.8; D13 in the reviewer's file): Fuliza registered as a debt counts once in net worth.
// Audit D: debts register defects. Each test asserts the CORRECT behaviour,
// so a failure proves the defect. Synthetic data only.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/goals/debt_progress.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_audit.dart' as h;

void main() {
  late AppDatabase db;
  late DriftDebtsRepository debts;
  final today = CalendarDate(2026, 11, 20);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    debts = DriftDebtsRepository(db);
  });
  tearDown(() => db.close());

  test('D13 Fuliza registered as a debt is not subtracted twice from net '
      'worth', () async {
    // M-Pesa: a 1,000 payment Fuliza funded, owed 1,010 (journal).
    final entries = [
      h.msg(1, h.eat(2026, 11, 3, 9), h.kes(1000), balance: 0),
      h.draw(
        2,
        h.eat(2026, 11, 3, 9, 0, 20),
        h.kes(1000),
        h.kes(10),
        owed: h.kes(1010),
      ),
    ];
    final journal = JournalBalances.ofRecords([h.mpesa], entries);
    // The person adds "Fuliza" under Debts (a type the debt sheet offers
    // and that Fuliza repayments are suggested to link to).
    await debts.add(
      DebtsCompanion.insert(
        lender: 'Fuliza',
        type: DebtType.fuliza,
        startingBalanceMinor: h.kes(1010),
      ),
    );
    final list = await debts.debts(today: today);
    final progress = DebtProgress.of(list, await debts.startingBalances());
    final nw = NetWorth.at(
      now: h.eat(2026, 11, 20),
      accounts: [h.mpesa],
      balances: journal,
      debtsOwedMinor: progress.remainingMinor,
      fulizaInDebtsMinor: progress.fulizaMinor,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    expect(nw.valueMinor, -h.kes(1010), reason: 'one Fuliza debt of 1,010');
  });
}
