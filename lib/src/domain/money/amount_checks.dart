/// Runtime checks for money values. Unlike `assert`, these run in release
/// builds too, so a bad amount is refused everywhere, not only in tests.
library;

import '../../core/money/currency_data.dart';

/// An amount, rate or term that breaks its rule (negative, zero where a
/// positive value is required, or an impossible combination).
class InvalidAmountError extends ArgumentError {
  InvalidAmountError(Object? super.value, String super.name, String super.rule)
    : super.value();
}

/// [value] when it is above zero; otherwise an [InvalidAmountError].
int positive(int value, String name) => value > 0
    ? value
    : throw InvalidAmountError(value, name, 'must be positive');

/// [value] when it is zero or more; otherwise an [InvalidAmountError].
int notNegative(int value, String name) => value >= 0
    ? value
    : throw InvalidAmountError(value, name, 'must not be negative');

/// [value] when null or zero or more; otherwise an [InvalidAmountError].
int? notNegativeOrNull(int? value, String name) =>
    value == null ? null : notNegative(value, name);

/// Refuses with an [InvalidAmountError] unless [rule] holds.
void require(bool rule, Object? value, String name, String message) {
  if (!rule) throw InvalidAmountError(value, name, message);
}

/// [code] when it is a known ISO 4217 code (upper case, as kept);
/// otherwise an [InvalidAmountError].
String currencyCode(String code, String name) =>
    currencyCatalogue.containsKey(code)
    ? code
    : throw InvalidAmountError(code, name, 'not a known ISO 4217 code');

/// [text] trimmed when it has something in it; otherwise an
/// [InvalidAmountError].
String notBlank(String text, String name) {
  final t = text.trim();
  return t.isEmpty ? throw InvalidAmountError(text, name, 'is empty') : t;
}
