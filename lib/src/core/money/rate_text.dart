/// A yearly rate in basis points as the app shows it, such as `12.5%`.
String ratePercent(int basisPoints) {
  final whole = basisPoints ~/ 100;
  final hundredths = basisPoints % 100;
  if (hundredths == 0) return '$whole%';
  final text = hundredths.toString().padLeft(2, '0');
  return '$whole.${text.endsWith('0') ? text[0] : text}%';
}

/// A yearly rate in basis points as typed into a rate field, such as
/// `12.5`; empty for none.
String rateFieldText(int? basisPoints) {
  if (basisPoints == null || basisPoints == 0) return '';
  return ratePercent(basisPoints).replaceAll('%', '');
}

/// A yearly rate in basis points: 0 for an empty field, null when it is not
/// a rate.
int? rateFrom(String text) {
  final clean = text.trim().replaceAll('%', '');
  if (clean.isEmpty) return 0;
  final match = RegExp(r'^(\d{1,3})(?:\.(\d{1,2}))?$').firstMatch(clean);
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  return whole * 100 + int.parse(fraction);
}
