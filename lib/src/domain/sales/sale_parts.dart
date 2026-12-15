import '../enums.dart';
import '../money/amount_checks.dart';
import '../time/calendar.dart';

/// One way a new sale is paid, and how much.
class SalePart {
  SalePart(this.method, int amountMinor)
    : amountMinor = positive(amountMinor, 'amountMinor');

  final SalePaymentMethod method;
  final int amountMinor;
}

/// Who pays later for a credit part, and when they said they would.
class CreditTerms {
  const CreditTerms({required this.customer, this.dueDate});

  final String customer;
  final CalendarDate? dueDate;
}
