import 'kra_pin.dart';

/// The rules a client's and a vendor's typed details share.
abstract final class ContactFields {
  /// [name] trimmed; refused when empty.
  static String name(String name) {
    final t = name.trim();
    if (t.isEmpty) throw ArgumentError.value(name, 'name', 'Must not be empty');
    return t;
  }

  /// [s] trimmed, or null when blank.
  static String? blank(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  /// A 3-letter currency code in capitals, or null when blank.
  static String? currency(String? c) {
    final t = blank(c)?.toUpperCase();
    if (t == null) return null;
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(t)) {
      throw ArgumentError.value(c, 'currency', 'Expected a 3-letter code');
    }
    return t;
  }

  /// [pin] normalised, or null when blank; refused when its shape is
  /// wrong.
  static String? kraPin(String? pin) {
    final value = normalKraPin(pin);
    if (value == null) return null;
    if (!isKraPinShape(value)) {
      throw ArgumentError.value(
        pin,
        'kraPin',
        'Expected A or P, nine digits and a letter',
      );
    }
    return value;
  }
}
