import 'package:material_ui/material_ui.dart';

import '../../../domain/enums.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figure_box.dart';

/// Words for the interest part of a loan payment.
abstract final class InterestText {
  static const interestInIt = 'Interest in it (optional)';
  static const interestHint =
      'On your loan statement. Only the rest lowers what you owe.';
  static const lowers = 'Lowers what you owe';
  static const spending = 'Loan interest (spending)';
  static const tooMuch = 'Interest cannot be more than the payment.';
  static const allPrincipal = 'All counted as principal';
  static const addInterest = 'Add interest';
  static const editInterest = 'Change';
  static String interestOf(String amount) => 'Interest $amount';
  static const sheetTitle = 'Interest in this payment';
  static const interest = 'Interest';
  static const clear = 'Clear interest';
  static String suggested({
    required String amount,
    required String rate,
    required InterestMethod method,
    required String on,
  }) =>
      'Suggested $amount: $rate '
      '${method == InterestMethod.flat ? 'flat' : 'reducing balance'} on '
      '$on for one month. Your statement wins.';
  static const howCharged = 'How it is charged';
  static String method(InterestMethod m) => switch (m) {
    InterestMethod.reducing => 'Reducing balance (compounds monthly)',
    InterestMethod.flat => 'Flat rate (simple)',
  };
  static String otherMethod(InterestMethod m) =>
      'Other choice: ${switch (m) {
        InterestMethod.reducing => 'Reducing balance (on what is still owed, '
            'compounds monthly)',
        InterestMethod.flat => 'Flat rate (simple, on the amount first '
            'borrowed)',
      }}. Check your loan agreement.';
}

/// Whether [interestMinor] fits in a payment of [paymentMinor]: null when
/// it does, else what to say.
String? interestError(int? interestMinor, int paymentMinor) =>
    interestMinor != null && interestMinor > paymentMinor
    ? InterestText.tooMuch
    : null;

/// How a payment of [paymentMinor] splits once [interestMinor] of it is
/// interest: what comes off the debt and what is spending.
class InterestSplit extends StatelessWidget {
  const InterestSplit({
    required this.paymentMinor,
    required this.interestMinor,
    super.key,
  });

  final int paymentMinor;
  final int interestMinor;

  @override
  Widget build(BuildContext context) => FigureBox(
    key: const Key('interest-split'),
    rows: [
      (InterestText.lowers, shownMoney(context, paymentMinor - interestMinor)),
      (InterestText.spending, shownMoney(context, interestMinor)),
    ],
  );
}
