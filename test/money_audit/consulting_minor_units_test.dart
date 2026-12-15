import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_posting.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Release gate §1 (2026-12-15): minor units per currency through the
// repository's Books and settlement (JPY 0 decimals, KWD 3), with a
// receipt in a third currency. Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  final at = DateTime.utc(2026, 11, 1, 9);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
  });
  tearDown(() => db.close());

  /// A JPY invoice: one day at JPY 100,000, issued 31 Oct 2026 at
  /// 0.88 KES/JPY (KES 88,000.00).
  Future<int> yenInvoice() async {
    final client = await repo.addClient(
      name: 'Kitsune Sample',
      defaultCurrency: 'JPY',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 100000,
      currency: 'JPY',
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
      requestId: 'yen',
      at: at,
      reference: 'KES',
    );
    await repo.confirmRates(
      id,
      fees: RateChoice(
        from: 'JPY',
        to: 'KES',
        rateMicros: 880000,
        source: RateSource.manual,
        effectiveFrom: CalendarDate(2026, 10, 31),
      ),
      at: at,
    );
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    return id;
  }

  test('JPY invoice settled in KWD: Books and settlement agree', () async {
    final id = await yenInvoice();
    // KWD 210.000 arrives for JPY 100,000; KWD 1 = KES 420.00, so the
    // receipt is worth KES 88,200.00: a KES 200.00 gain.
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      amountMinor: 100000,
      receivedMinor: 210000,
      receivedCurrency: 'KWD',
      receivedToBase: RateChoice(
        from: 'KWD',
        to: 'KES',
        rateMicros: 420000000,
        source: RateSource.manual,
        effectiveFrom: CalendarDate(2026, 11, 20),
      ),
    );
    final books = await repo.booksOf(id);
    expect(books.gaps, isEmpty);
    for (final p in books.postings) {
      expect(p.functionalTotal, 0, reason: p.source);
    }
    expect(books.balance(ConsultingBook.professionalFees, 'JPY'), (
      -100000,
      -8800000,
    ));
    expect(books.balance(ConsultingBook.owedToYou, 'JPY'), (0, 0));
    expect(books.balance(ConsultingBook.paymentsToMatch, 'KWD'), (
      210000,
      8820000,
    ));
    expect(books.balance(ConsultingBook.realisedFxGain, 'KES'), (
      -20000,
      -20000,
    ));
    expect(await repo.realisedFx(id), 20000);
  });
}
