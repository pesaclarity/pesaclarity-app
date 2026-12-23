/// The colour the person gives one item on a calendar (Plan's bills
/// calendar, the Work calendar), kept as a key into the app's own palette,
/// such as `teal`: never a colour value, so the Classic and Glass
/// appearances, light and dark, each draw it their own way. Null is the
/// item's default colour.
library;

final _key = RegExp(r'^[a-z][a-z0-9_]{0,23}$');

/// Whether [key] has the form of a palette key: lower-case letters, digits
/// and underscores, starting with a letter, at most 24 characters.
bool isCalendarColourKey(String key) => _key.hasMatch(key);

/// Throws an [ArgumentError] for a [colour] that is not null and not a
/// palette key (such as `#FF0000` or `0xFF00FF00`).
void checkCalendarColour(String? colour) {
  if (colour != null && !isCalendarColourKey(colour)) {
    throw ArgumentError.value(colour, 'colour', 'not a palette key');
  }
}
