import 'package:ujumbe/ujumbe.dart';

// Phase 3 (doc 26 §1): the owner's six M-Pesa messages of 29 Dec 2026, in
// their wording, spacing, line breaks, amounts and dates, with every
// receipt, name, number and link replaced (D-26). The send and its Fuliza
// draw share a receipt; the money in and the repayment it paid do not.

int kes(int shillings, [int cents = 0]) => shillings * 100 + cents;

/// 29 Dec 2026 (or [day] of December) in Nairobi, as UTC.
DateTime eat(int hour, int minute, [int second = 0, int day = 29]) =>
    DateTime.utc(2026, 12, day, hour - 3, minute, second);

SmsMessage mpesa(String body, DateTime at) =>
    SmsMessage(sender: 'MPESA', body: body, receivedAt: at);

/// S3: KES 400.00 sent, cost 7.00, the wallet at 0.00: Fuliza covered it.
SmsMessage send([DateTime? at]) => mpesa(
  'TJA0000103 Confirmed. Ksh400.00 sent to JOHN  DOE 0700000101 on 29/12/26 '
  'at 4:15 PM. New M-PESA balance is Ksh0.00. Transaction cost, Ksh7.00.  '
  'Amount you can transact within the day is 498,391.00. See all your '
  'balances now https://example.com/bbbbb',
  at ?? eat(16, 15, 5),
);

/// S4: the draw, with the send's receipt. 871.12 − 407.00 − 4.07 = 460.05
/// was owed before it.
SmsMessage draw([DateTime? at]) => mpesa(
  'TJA0000103 Confirmed. Fuliza M-PESA amount is Ksh 407.00. Access Fee '
  'charged Ksh 4.07. Total Fuliza M-PESA outstanding amount is Ksh871.12 '
  'due on 28/01/27. To check daily charges, Dial *000#OK Select Query '
  'Charges',
  at ?? eat(16, 15, 30),
);

/// S1: money in, printing the balance before Fuliza took its share.
SmsMessage moneyIn([DateTime? at]) => mpesa(
  'TJA0000101 Confirmed.You have received Ksh2,900.00 from Example Mutual '
  'Mobile Services 600000 on 29/12/26 at 4:16 PM New M-PESA balance is '
  'Ksh2,900.00.  See all your balances now https://example.com/aaaaa',
  at ?? eat(16, 16, 20),
);

/// S2: the automatic repayment, its own receipt, a line break after it and
/// no Ksh before the balance printed after it. No time of its own.
SmsMessage repaid(DateTime at) => mpesa(
  'TJA0000102\n Confirmed. Ksh 871.12 from your M-PESA has been used to '
  'fully pay your outstanding Fuliza M-PESA. Available Fuliza M-PESA limit '
  'is Ksh 5000.00. Your M-PESA balance is 2028.88.',
  at,
);

/// S5: a later send. 2,028.88 − 813.00 = 1,215.88, but 1,578.05 is
/// printed: 362.17 came in that no message shows.
SmsMessage laterSend() => mpesa(
  'TJA0000104 Confirmed. Ksh800.00 sent to MARY  ROE 0700000102 on 29/12/26 '
  'at 9:39 PM. New M-PESA balance is Ksh1,578.05. Transaction cost, '
  'Ksh13.00.  Amount you can transact within the day is 481,953.17. See all '
  'your balances now https://example.com/bbbbb',
  eat(21, 39, 5),
);

/// S6: saving into Ziidi, an own transfer: 1,578.05 − 80.00 = 1,498.05.
SmsMessage ziidi() => mpesa(
  'TJA0000105 Confirmed. Ksh80.00 sent to ZIIDI on 29/12/26 at 9:40 PM New '
  'M-PESA balance is Ksh1,498.05. Transaction cost, Ksh0.00.Amount you can '
  'transact within the day is 481,873.17. See all your balances now '
  'https://example.com/aaaaa',
  eat(21, 40, 5),
);

List<SmsMessage> sequence({DateTime? repaidAt}) => [
  send(),
  draw(),
  moneyIn(),
  repaid(repaidAt ?? eat(16, 16, 40)),
  laterSend(),
  ziidi(),
];
