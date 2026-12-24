import '../../core/money/money.dart';
import '../../core/money/money_format.dart';
import '../debts/debt.dart';
import '../debts/family_loan.dart';
import '../money/amount_checks.dart';
import '../time/calendar.dart';
import '../time/date_labels.dart';

/// Money the user lent to a friend or relative, with the part payments they
/// have made back. No interest, like a family loan the user owes.
class LentLoan {
  LentLoan({
    required this.id,
    required this.person,
    required int amountMinor,
    required this.lentOn,
    this.dueDate,
    this.note,
    String? currency,
    this.payments = const [],
    this.ledger,
  }) : currency = currency ?? BaseCurrency.code,
       amountMinor = positive(amountMinor, 'amountMinor');

  /// The loan's sub-ledger in the journal, `OwedToYou(loan)` (D2, doc 20
  /// §5): each line what it added to what is owed back, dated. What is
  /// outstanding is read from it; [payments] stay as the register's
  /// cross-check and for the history shown. Null where the register is
  /// the figure itself (a Business's customers).
  final List<({CalendarDate date, int amountMinor})>? ledger;

  /// What the register works out is still owed: the amount less what was
  /// paid back.
  int get registerOutstandingMinor {
    final paid = payments.fold(0, (sum, p) => sum + p.amountMinor);
    return paid >= amountMinor ? 0 : amountMinor - paid;
  }

  final int id;
  final String person;
  final int amountMinor;
  final CalendarDate lentOn;

  /// When they agreed to pay it all back; null when no date was agreed.
  final CalendarDate? dueDate;
  final String? note;
  final String currency;
  final List<LoanPayment> payments;

  /// Where the loan stands on [today], with the due date as the one agreed
  /// instalment.
  /// With a [ledger], what the journal holds as paid back is the amount
  /// less what it holds outstanding.
  FamilyLoanStatus status(CalendarDate today) {
    final ledger = this.ledger;
    final repaid = ledger == null
        ? null
        : amountMinor - ledger.fold<int>(0, (s, l) => s + l.amountMinor);
    return FamilyLoanStatus.of(
      amountMinor: amountMinor,
      agreed: [
        if (dueDate case final due?)
          DebtInstalment(dueDate: due, amountMinor: amountMinor),
      ],
      payments: repaid == null
          ? payments
          : [
              if (repaid > 0)
                LoanPayment(
                  date: payments.lastOrNull?.date ?? lentOn,
                  amountMinor: repaid,
                ),
            ],
      today: today,
    );
  }

  /// Still owed at the start of [date]: nothing before it was lent.
  int outstandingAt(CalendarDate date) {
    if (ledger case final lines?) {
      final held = lines
          .where((l) => l.date.isBefore(date))
          .fold<int>(0, (s, l) => s + l.amountMinor);
      return held > 0 ? held : 0;
    }
    if (!lentOn.isBefore(date)) return 0;
    final paid = payments
        .where((p) => p.date.isBefore(date))
        .fold(0, (sum, p) => sum + p.amountMinor);
    return paid >= amountMinor ? 0 : amountMinor - paid;
  }
}

/// A polite reminder for [loan], ready to send on WhatsApp.
String lentReminderMessage(LentLoan loan, {required CalendarDate today}) {
  final status = loan.status(today);
  String kes(int minor) => formatMoney(Money(minor, currency: loan.currency));
  String day(CalendarDate date) => dayLabel(date, thisYear: today.year);

  final firstName = loan.person.trim().split(RegExp(r'\s+')).first;
  final buffer = StringBuffer(
    'Hi $firstName, hope you are well. A gentle reminder about the '
    '${kes(loan.amountMinor)} I lent you on ${day(loan.lentOn)}.',
  );
  if (status.paidMinor > 0) {
    buffer.write(
      ' Thank you for the ${kes(status.paidMinor)} so far; '
      '${kes(status.remainingMinor)} is left.',
    );
  }
  final due = loan.dueDate;
  if (due != null) {
    buffer.write(
      due.isBefore(today)
          ? ' We had agreed on ${day(due)}.'
          : ' We agreed on ${day(due)}.',
    );
  }
  buffer.write(' Let me know when works for you. Thanks!');
  return buffer.toString();
}
