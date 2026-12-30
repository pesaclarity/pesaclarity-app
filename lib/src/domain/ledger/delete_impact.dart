/// What deleting a transaction changes beyond its own account (Phase 1,
/// screen 3): the other side of its own transfer, what is owed on a debt
/// it repaid, a tax or bills it paid; or the record that holds it, so it
/// cannot be deleted at all (decision D-13).
library;

/// A record that holds a transaction, so it cannot be deleted until that
/// record changes first (D-13; a reimbursable expense's payment, D-16).
/// Nothing cascades.
enum HeldBy { invoicePayment, clientReceipt, clientCredit, reimbursableExpense }

class DeleteHold {
  const DeleteHold(this.by, {required this.recordId, this.label, this.party});

  final HeldBy by;

  /// The holding record's id: the invoice for a payment, else the receipt,
  /// credit or expense itself.
  final int recordId;

  /// The invoice's number, or the expense's supplier.
  final String? label;

  /// The client's name.
  final String? party;
}

/// The other side of its own transfer, which goes with it.
class OtherSide {
  const OtherSide({
    required this.id,
    required this.accountName,
    required this.amountMinor,
    required this.currency,
    required this.outflow,
  });

  final int id;
  final String accountName;
  final int amountMinor;
  final String currency;

  /// Whether the other side is money out of its account.
  final bool outflow;
}

/// What is owed on a debt before and after it goes.
class OwedChange {
  const OwedChange({
    required this.lender,
    required this.beforeMinor,
    required this.afterMinor,
    required this.currency,
  });

  final String lender;
  final int beforeMinor;
  final int afterMinor;
  final String currency;
}

class DeleteImpact {
  const DeleteImpact({
    this.hold,
    this.otherSide,
    this.owed,
    this.taxPaid = false,
    this.billsPlaced = 0,
  });

  /// Set when it cannot be deleted (D-13).
  final DeleteHold? hold;
  final OtherSide? otherSide;
  final OwedChange? owed;

  /// Whether it is allocated to a tax.
  final bool taxPaid;

  /// How many bills it is placed on.
  final int billsPlaced;

  bool get refused => hold != null;

  /// Whether the delete reaches past its own account, so the sheet says
  /// what changes first; else a plain one-line confirm.
  bool get linked =>
      refused ||
      otherSide != null ||
      owed != null ||
      taxPaid ||
      billsPlaced > 0;
}

/// Thrown by a delete that a record holds (D-13); nothing was changed.
class DeleteRefused implements Exception {
  const DeleteRefused(this.hold);

  final DeleteHold hold;

  @override
  String toString() => 'DeleteRefused(${hold.by.name} ${hold.recordId})';
}
