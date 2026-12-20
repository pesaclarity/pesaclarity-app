// E1 (fixed, automatic variant): M-Shwari's balance printed in M-Pesa's messages
// becomes a savings reading by itself (fromMessage, gapIsInterest = true).
// When one M-Shwari deposit message is missing, the next printed balance
// is above the records and the gap is posted as M-Shwari interest income
// with no input from the person. Synthetic messages and receipts.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/savings_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/savings/savings_product.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../../helpers/test_app.dart';

final _mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');

SmsMessage _sms(String body, DateTime at) => SmsMessage(
  sender: 'MPESA',
  body: body,
  receivedAt: at.add(const Duration(seconds: 5)),
);

void main() {
  test(
    'a missing M-Shwari deposit message does not become interest income',
    () async {
      final db = openTestDatabase();
      final transactions = DriftTransactionsRepository(db);
      final savings = DriftSavingsRepository(db);
      addTearDown(savings.dispose);
      final ingestor = SmsIngestor(
        accounts: DriftAccountsRepository(db),
        transactions: transactions,
        reviewInbox: DriftReviewInboxRepository(
          db,
          clock: () => DateTime.utc(2026, 11, 21),
        ),
        reads: MessageReadsRepository(db),
        parse: (packs, messages) async => parseAll(packs, messages),
      );
      final first = _sms(
        'TJA0000016 Confirmed.Ksh500.00 transferred to M-Shwari account on '
        '26/10/26 at 4:00 PM. M-PESA balance is Ksh247.50 .New M-Shwari saving '
        'account balance is Ksh1,500.00. Transaction cost Ksh.0.00',
        DateTime.utc(2026, 10, 26, 13),
      );
      // TJA0000018 (Ksh2,000.00 to M-Shwari on 27/10) never reached the
      // phone. The next message prints the true balance.
      final third = _sms(
        'TJA0000019 Confirmed.Ksh100.00 transferred to M-Shwari account on '
        '28/10/26 at 9:00 AM. M-PESA balance is Ksh147.50 .New M-Shwari saving '
        'account balance is Ksh3,600.00. Transaction cost Ksh.0.00',
        DateTime.utc(2026, 10, 28, 6),
      );
      await ingestor.ingest([first, third], [_mpesa]);
      await savings.add(mshwari, at: DateTime.utc(2026, 11, 20, 6));
      final entries = await transactions.ledgerEntries(
        from: DateTime.utc(2026),
        to: DateTime.utc(2027),
      );
      final totals = LedgerTotals.of(
        entries,
        from: DateTime.utc(2026),
        to: DateTime.utc(2027),
        currency: 'KES',
      );
      final interest = (await db.select(db.transactions).get())
          .where((r) => (r.counterpartyName ?? '').contains('interest'))
          .map((r) => r.amountMinor / 100)
          .toList();
      expect(
        totals.incomeMinor,
        0,
        reason: 'income ${totals.incomeMinor / 100}; interest rows $interest',
      );
    },
  );
}
