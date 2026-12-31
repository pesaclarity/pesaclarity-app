// One savings account per M-Pesa line (decision D-31): M-Shwari and Ziidi
// are known by their product and the line whose wallet moves money to and
// from them. Two lines are never put in one account without the person's
// answer.

import 'savings_product.dart';

/// Whether [product]'s accounts are kept one per M-Pesa line (D-31): an
/// M-Pesa product such as M-Shwari or Ziidi, whose money moves only
/// through one line's wallet. A fund read from its own messages (Etica) or
/// an app any account pays (Chumz) is told apart as before.
bool keptPerLine(SavingsProduct? product) =>
    product != null && product.inMpesaFamily && product.institutionId == null;

/// The reference of [productId]'s account on line [lineId] (D-31), as
/// D-27 keys Pochi la Biashara: the first line's, or one on M-Pesa not
/// split into lines, has none, as every such account always had; another
/// line's is `ziidi:N`. With [plainTaken], when the account with no
/// reference already holds another line's money, the first line's is
/// `ziidi:1`. Nothing kept is rewritten.
String? savingsReferenceOn(
  String productId,
  String? lineId, {
  bool plainTaken = false,
}) => (lineId == null || lineId == '1') && !plainTaken
    ? null
    : '$productId:${lineId ?? '1'}';

/// The line a savings account of [productId] names in its [reference]:
/// `N` for `ziidi:N`; null for the account with no line in its reference,
/// whose line is the wallet it belongs to (see [savingsReferenceOn]).
String? savingsLineOfReference(String productId, String? reference) {
  final prefix = '$productId:';
  if (reference == null || !reference.startsWith(prefix)) return null;
  final line = reference.substring(prefix.length);
  return RegExp(r'^\d+$').hasMatch(line) ? line : null;
}

/// What a savings account of [productId] is called in every space's
/// database (D-31): `ziidi` for the account with no line in its reference,
/// as before; `ziidi:N` for line N's.
String savingsIdentityValue(String productId, String? reference) =>
    savingsLineOfReference(productId, reference) == null
    ? productId
    : reference!;

/// A savings account's name once its product has an account on another
/// line too: `Ziidi · Line 2`.
String savingsNameOnLine(String name, String lineId) => '$name · Line $lineId';

/// The setting that keeps the answers to "Ziidi messages came from Line 1
/// and Line 2. Are they two accounts?", by product id: [linesTogether] or
/// [linesApart].
const savingsLinesKey = 'savings.lineAnswers';

/// "Same account": every line's moves keep going to the one account.
const linesTogether = 'same';

/// "Keep two": each line has its own account from now on.
const linesApart = 'two';

/// One line whose moves landed in a savings account that holds more than
/// one line's: its id and the last balance its messages printed, if any
/// did (M-Shwari's do; Ziidi's never do).
class SavingsLineSeen {
  const SavingsLineSeen({required this.lineId, this.reportedMinor, this.at});

  final String lineId;

  /// The last balance of the account a message on this line printed, in
  /// minor units; null when none printed one.
  final int? reportedMinor;

  /// When that message was.
  final DateTime? at;

  @override
  bool operator ==(Object other) =>
      other is SavingsLineSeen &&
      other.lineId == lineId &&
      other.reportedMinor == reportedMinor &&
      other.at?.millisecondsSinceEpoch == at?.millisecondsSinceEpoch;

  @override
  int get hashCode =>
      Object.hash(lineId, reportedMinor, at?.millisecondsSinceEpoch);

  @override
  String toString() => 'SavingsLineSeen($lineId, $reportedMinor)';
}

/// "Ziidi messages came from Line 1 and Line 2. Are they two accounts?"
/// (D-31): one savings account of [product] already holds moves from more
/// than one line, and the person has not said whether they are one
/// account. Nothing is split or merged until they do.
class SavingsLineQuestion {
  const SavingsLineQuestion({
    required this.product,
    required this.accountId,
    required this.currency,
    required this.lines,
  });

  final SavingsProduct product;

  /// The account that holds them.
  final int accountId;
  final String currency;

  /// The lines its moves came on, in order.
  final List<SavingsLineSeen> lines;
}
