import 'dart:convert';

import 'package:crypto/crypto.dart';

/// An amount of money in a message: a number after a currency, such as
/// "Ksh250.00", "KES 3,000" or "USD 20", or one with cents, "1,250.00".
final _money = RegExp(
  r'(?:\b(?:KES|KSHS?|SHS?|TZS|TSHS?|UGX|USHS?|RWF|USD|EUR|GBP)\.?\s?|[$€£]\s?)\d'
  r'|\d\.\d\d\b',
  caseSensitive: false,
);

/// The format of a notice, such as an offer or a service message, that
/// the person said is not money: kept as a fingerprint, never as its text.
///
/// Two messages are in the same format when they are the same word for
/// word, with the same punctuation, and differ only in their numbers, such
/// as a reference: "Ref 1000" and "Ref 1001". Spaces count only as spaces.
///
/// Null for a message that shows an amount of money, so a payment is never
/// taken for a notice: such a message is cleared on its own.
String? noticeFormat(String message) {
  if (_money.hasMatch(message)) return null;
  final shape = message
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\d+'), '#');
  if (shape.isEmpty) return null;
  return sha256.convert(utf8.encode(shape)).toString();
}
