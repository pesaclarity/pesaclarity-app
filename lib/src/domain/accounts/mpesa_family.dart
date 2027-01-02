// The M-Pesa family of accounts (decision 0026): the wallet at its head,
// and the accounts money moves to and from through it. M-Shwari, Ziidi and
// Etica MMF are savings products the app keeps (`savings_product.dart`);
// Pochi la Biashara, the person's own business wallet, is read from its
// own messages.

import 'mpesa_lines.dart' show lineReference;

/// The account reference of the person's own Pochi la Biashara: M-Pesa's
/// messages for money paid into it print "New Pochi balance", which the
/// readers keep as its own account, `Pochi`.
const pochiReference = 'pochi';

/// What a Pochi la Biashara account is called.
const pochiName = 'Pochi la Biashara';

/// Whether [reference] is a Pochi la Biashara account's: the first line's
/// `pochi`, or another line's `pochi:N` (D-27).
bool isPochiReference(String? reference) => pochiLineOf(reference) != null;

/// The reference of the Pochi la Biashara on line [lineId] (D-27): the
/// first line's, or one on M-Pesa not split into lines, is `pochi`, as it
/// always was; another line's is `pochi:N`. Nothing kept is rewritten.
String pochiReferenceOn(String? lineId) => lineId == null || lineId == '1'
    ? pochiReference
    : '$pochiReference:$lineId';

/// The line account reference a Pochi la Biashara [reference] is on, kept
/// with a message into it that waits ([pochiAskReason]): null for the
/// first line's, which may be M-Pesa not split into lines.
String? lineReferenceOfPochi(String? reference) =>
    switch (pochiLineOf(reference)) {
      null || '1' => null,
      final line => lineReference(line),
    };

/// The line a Pochi la Biashara [reference] is on: `1` for `pochi`, `N`
/// for `pochi:N` (D-27); null for any other reference.
String? pochiLineOf(String? reference) {
  if (reference == pochiReference) return '1';
  const prefix = '$pochiReference:';
  if (reference != null && reference.startsWith(prefix)) {
    final line = reference.substring(prefix.length);
    return line.isEmpty ? null : line;
  }
  return null;
}

/// Whether [ownAccount], the own account a message rule read, is the
/// person's Pochi la Biashara.
bool isPochiOwnAccount(String? ownAccount) =>
    ownAccount?.trim().toLowerCase() == pochiReference;

/// The account reference a message's [ownAccount] keys: [pochiReference]
/// for Pochi la Biashara, otherwise the number as printed.
String? ownAccountReference(String? ownAccount) =>
    isPochiOwnAccount(ownAccount) ? pochiReference : ownAccount;

/// Why a message into the person's Pochi la Biashara waits in the review
/// inbox, the one place its text is kept: Pochi is not an account in the
/// space that read it yet. It waits there, never income, spending or
/// M-Pesa's money, until the person answers "You have Pochi la Biashara.
/// Add it?" (decision 0026 item 5) and is read onto its account on Add.
const pochiAskReason = 'mpesa_pochi_not_added';

/// The setting that keeps "Not now" about Pochi la Biashara in a space, so
/// it is not asked again there.
const pochiDeclinedKey = 'mpesa.pochiDeclined';
