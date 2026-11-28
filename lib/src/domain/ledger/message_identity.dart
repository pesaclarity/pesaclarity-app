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
