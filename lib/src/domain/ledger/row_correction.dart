/// What a person can say a row read from a message or a statement really
/// is (Phase 1, screen 5; decision D-11). The message's own amount, date
/// and code stay; the change is kept apart from them, in the row's edit
/// history, and can be undone.
library;

enum RowType { moneyOut, ownMove, moneyIn }

class RowCorrection {
  const RowCorrection(this.type, {this.otherAccountId, this.categoryId});

  final RowType type;

  /// For an own move: the account the money went to or came from.
  final int? otherAccountId;

  /// The category chosen; null leaves it to be predicted. Not used for an
  /// own move, which is not spending or income.
  final int? categoryId;
}

/// Why a row marked "Not a transaction" waits in Recently deleted (D-11).
const notTransactionReason = 'Not a transaction';
