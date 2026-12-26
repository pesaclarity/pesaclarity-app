import 'package:flutter/painting.dart';

/// The Ledger design's item colours, by the key a calendar item keeps
/// (`recurring.colour`, `hour_entries.colour`; see `checkCalendarColour`).
/// The clients' colours on the timesheet and the Work calendar are these,
/// in this order. The keys are stored: never rename one.
const calendarPalette = <String, Color>{
  'blue': Color(0xFF2563EB),
  'green': Color(0xFF059669),
  'amber': Color(0xFFCA8A04),
  'purple': Color(0xFF7C3AED),
  'pink': Color(0xFFDB2777),
  'cyan': Color(0xFF0891B2),
};

/// The palette's keys, in order.
final calendarPaletteKeys = List<String>.unmodifiable(calendarPalette.keys);

/// The colour of palette key [key]; null for null or a key not in the
/// palette, which then shows as its item's default.
Color? calendarColour(String? key) => calendarPalette[key];
