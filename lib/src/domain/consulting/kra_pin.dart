/// A KRA PIN's shape: A or P, nine digits, a letter. The shape only;
/// whether the PIN is real is for KRA to confirm.
bool isKraPinShape(String s) => RegExp(r'^[AP][0-9]{9}[A-Z]$').hasMatch(s);

/// A typed PIN as kept: trimmed, upper case, no spaces; null when empty.
String? normalKraPin(String? pin) {
  final p = pin?.trim().toUpperCase().replaceAll(' ', '');
  return p == null || p.isEmpty ? null : p;
}

/// `P05•••••1K`: the PIN shown on screens, not in full.
String maskedKraPin(String pin) => pin.length < 6
    ? pin
    : '${pin.substring(0, 3)}•••••${pin.substring(pin.length - 2)}';

/// How long a client merge can be undone (mockup 05 B, decision D4).
const mergeUndoDays = 30;
