import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_posting.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Doc 18 §6 and §12 (approved 2026-12-14): the Books for consulting
// invoices, asserted as account balances, not only balanced journals.
// Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  final at = DateTime.utc(2026, 11, 1, 9);
  const owed = ConsultingBook.owedToYou;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
  });
  tearDown(() => db.close());

  /// The golden invoice: EUR 1,000.00 (one day at EUR 1,000), issued
  /// 31 Oct 2026 at the consultant-approved rate 147.34 (KES 147,340.00).
  /// With [currency] KES, a KES 100,000.00 invoice instead.
  Future<int> golden({String currency = 'EUR'}) async {
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: currency,
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: currency == 'EUR' ? 100000 : 10000000,
      currency: currency,
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'golden',
      at: at,
      reference: 'KES',
    );
    if (currency == 'EUR') {
      await repo.confirmRates(
        id,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 10, 31),
        ),
        at: at,
      );
    }
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    return id;
  }

  /// Every posting balances in the functional currency; the bridge and
  /// Payments to match are zero once settled.
  void sound(InvoiceBooks books) {
    for (final p in books.postings) {
      expect(p.functionalTotal, 0, reason: p.source);
    }
    for (final c in ['EUR', 'KES']) {
      expect(books.balance(ConsultingBook.moneyInTransit, c), (0, 0));
    }
  }

  test('golden: EUR 1,000 at 147.34 settled by KES 150,000', () async {
    final id = await golden();
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
      transactionId: 1,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    );
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.gaps, isEmpty);
    expect(books.balance(owed, 'EUR'), (0, 0)); // owed to you
    // Revenue stays at the accounting rate: no extra revenue.
    expect(books.balance(ConsultingBook.professionalFees, 'EUR'), (
      -100000,
      -14734000,
    ));
    expect(books.balance(ConsultingBook.bank, 'KES'), (15000000, 15000000));
    expect(books.balance(ConsultingBook.realisedFxGain, 'KES'), (
      -266000,
      -266000,
    ));
    expect(books.balance(ConsultingBook.realisedFxLoss, 'KES'), (0, 0));
    expect(books.balance(ConsultingBook.paymentsToMatch, 'KES'), (0, 0));
    // As at the day before payment: still owed at carrying value.
    expect(books.balance(owed, 'EUR', asAt: 20261119), (100000, 14734000));
  });

  test('partial payments at different rates leave no residue', () async {
    final id = await golden();
    for (final (day, eur, kes) in [
      (10, 40000, 5920000),
      (25, 60000, 8760000),
    ]) {
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, day),
        at: at,
        paidMinor: eur,
        transactionId: day,
        receivedMinor: kes,
        receivedCurrency: 'KES',
      );
    }
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(owed, 'EUR'), (0, 0));
    expect(books.balance(ConsultingBook.bank, 'KES'), (14680000, 14680000));
    expect(books.balance(ConsultingBook.realisedFxGain, 'KES').$2, -26400);
    expect(books.balance(ConsultingBook.realisedFxLoss, 'KES').$2, 80400);
  });

  test('a confirmed, unlinked receipt waits in Payments to match', () async {
    final id = await golden();
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    );
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(ConsultingBook.paymentsToMatch, 'KES').$1, 15000000);
    expect(books.balance(ConsultingBook.bank, 'KES'), (0, 0));
  });

  test('a client saying they paid posts nothing', () async {
    final id = await golden();
    await repo.noteClientReportedPaid(
      id,
      on: CalendarDate(2026, 11, 20),
      note: 'Client emailed: paid last week',
    );
    final books = await repo.booksOf(id);
    expect(books.postings, hasLength(1)); // the issue only
    expect(books.balance(owed, 'EUR'), (100000, 14734000));
    expect(
      (await repo.account(id)).statusOn(CalendarDate(2026, 11, 20)),
      InvoiceStatus.overdue,
    );
  });

  test('withholding at the certificate amount; the difference is FX', () async {
    final id = await golden();
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      amountMinor: 6600,
      kind: AllocationKind.withheldTax,
      receivedMinor: 969540,
      receivedCurrency: 'KES',
    );
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(ConsultingBook.withholdingTaxCredit, 'KES'), (
      969540,
      969540,
    ));
    expect(books.balance(ConsultingBook.realisedFxLoss, 'KES').$2, 2904);
    expect(books.balance(owed, 'EUR'), (93400, 14734000 - 972444));
  });

  test('withholding with no certificate amount stays owed', () async {
    final id = await golden();
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      amountMinor: 6600,
      kind: AllocationKind.withheldTax,
    );
    final books = await repo.booksOf(id);
    expect(books.gaps, hasLength(1));
    expect(books.balance(owed, 'EUR'), (100000, 14734000));
    expect(books.balance(ConsultingBook.withholdingTaxCredit, 'KES'), (0, 0));
  });

  test('a bank charge in the invoice currency at carrying value', () async {
    final id = await golden();
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      amountMinor: 500,
      kind: AllocationKind.bankCharge,
    );
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(ConsultingBook.bankCharges, 'EUR'), (500, 73670));
  });

  test('write-off and its dated reversal', () async {
    final id = await golden();
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 80000,
      transactionId: 1,
      receivedMinor: 11787200,
      receivedCurrency: 'KES',
    );
    final w = await repo.forfeit(
      id,
      on: CalendarDate(2027, 1, 15),
      reason: 'Client closed',
      at: at,
    );
    var books = await repo.booksOf(id);
    expect(books.balance(ConsultingBook.badDebt, 'KES'), (2946800, 2946800));
    expect(books.balance(owed, 'EUR'), (0, 0));
    await repo.reverseWriteOff(
      w,
      on: CalendarDate(2027, 2, 1),
      reason: 'Client paid after all',
    );
    books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(ConsultingBook.badDebt, 'KES'), (0, 0));
    expect(books.balance(owed, 'EUR'), (20000, 2946800));
    // As at before the reversal, the write-off still shows.
    expect(
      books.balance(ConsultingBook.badDebt, 'KES', asAt: 20270131).$2,
      2946800,
    );
  });

  test('a reversed payment posts the exact opposite', () async {
    final id = await golden();
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
      transactionId: 1,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    );
    final paid = (await repo.paymentsOf(id)).single;
    await repo.reverseAllocation(
      paid.id,
      on: CalendarDate(2026, 11, 22),
      reason: 'Bank returned it',
      at: at,
    );
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(owed, 'EUR'), (100000, 14734000));
    expect(books.balance(ConsultingBook.bank, 'KES'), (0, 0));
    expect(books.balance(ConsultingBook.realisedFxGain, 'KES'), (0, 0));
  });

  test('same currency: KES 100,000 settled, no FX, no bridge', () async {
    final id = await golden(currency: 'KES');
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 10000000,
      transactionId: 1,
    );
    final books = await repo.booksOf(id);
    sound(books);
    expect(books.balance(owed, 'KES'), (0, 0));
    expect(books.balance(ConsultingBook.bank, 'KES'), (10000000, 10000000));
    expect(books.balance(ConsultingBook.realisedFxGain, 'KES'), (0, 0));
    expect(books.balance(ConsultingBook.professionalFees, 'KES').$2, -10000000);
  });
}
