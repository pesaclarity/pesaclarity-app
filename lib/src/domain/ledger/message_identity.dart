import '../enums.dart';

/// How far apart two reads of one message can say it arrived. The live
/// stream gives the time the network stamped on it; the inbox gives the
/// same, or, on phones that keep no such stamp, the time the phone got it,
/// seconds or a few minutes later.
const sameArrivalWindow = Duration(minutes: 5);

/// Whether a stored transaction, read from a message with the same text as
/// a message read now, is that same message read again.
///
/// The text alone tells when it prints its own time or code ([namesItself]):
/// no two payments print the same. A message that prints neither, such as
/// Standard Chartered's "KES 25000.00 has been deposited to Acc. ending
/// with 0000", reads the same for every payment like it, so when it arrived
/// tells two apart: the stored one at [storedAt] is the message arriving at
/// [at] only within [sameArrivalWindow].
bool isSameMessage({
  required DateTime storedAt,
  required DateTime at,
  required bool namesItself,
}) => namesItself || storedAt.difference(at).abs() <= sameArrivalWindow;

/// Whether [receipt] is a code a message printed.
bool printsCode(String? receipt) => receipt?.trim().isNotEmpty ?? false;

/// Whether two transactions with one code, amount and minute (one dedupe
/// key) on one account can be the same money: the same way, and the same
/// kind or one of them a plain bank alert, as a bank's confirmation of an
/// M-Pesa payment and M-Pesa's own message are. A payment and the Fuliza
/// draw that paid for it, or money out and the same money back, are two.
bool sameMoneyKind(
  TransactionDirection a,
  TransactionKind? aKind,
  TransactionDirection b,
  TransactionKind? bKind,
) {
  if (a != b) return false;
  final x = aKind ?? TransactionKind.bank;
  final y = bKind ?? TransactionKind.bank;
  return x == y || x == TransactionKind.bank || y == TransactionKind.bank;
}

/// The dedupe key of a transaction whose code, amount and minute ([key])
/// another transaction on its account has, but which is other money (see
/// [sameMoneyKind]): its own way and kind keep the two apart.
String keyOfItsOwn(
  String key,
  TransactionDirection direction,
  TransactionKind? kind,
) => '$key|${direction.name}|${(kind ?? TransactionKind.bank).name}';

/// Whether [stored] is [key] made a key of its own (see [keyOfItsOwn]).
bool isKeyOfItsOwn(String? stored, String? key) =>
    stored != null && key != null && stored.startsWith('$key|');
