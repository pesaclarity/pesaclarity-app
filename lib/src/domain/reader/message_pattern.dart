import 'dart:convert';

import 'reader_tokens.dart';

/// A part of a message that a [MessagePattern] lets take any value.
enum PatternField { amount, date, time, code }

/// What a message rule is about (Phase 1, S5): its kind, guessed from the
/// message and shown on the rule.
enum RuleKind {
  balanceEnquiry('balance_enquiry', 'balance enquiry'),
  promotion('promotion', 'offer'),
  loanOffer('loan_offer', 'loan offer'),
  failure('failure', 'failed payment notice'),
  otp('otp', 'one-time code'),
  reminder('reminder', 'reminder'),
  other('other', 'notice');

  const RuleKind(this.key, this.label);

  /// As `message_rules.kind` stores it.
  final String key;

  /// As a rule's name says it, after the institution: "M-Pesa balance
  /// enquiry".
  final String label;

  static RuleKind of(String key) =>
      values.firstWhere((k) => k.key == key, orElse: () => other);

  /// A guess from [message]'s words. A message no reader read is never a
  /// payment here: the readers would have read it.
  static RuleKind guess(String message) {
    final m = message.toLowerCase();
    bool has(String w) => m.contains(w);
    if (has('one-time') ||
        has('one time') ||
        has('otp') ||
        has('verification code') ||
        has('code is')) {
      return otp;
    }
    if (has('balance') &&
        !has('received') &&
        !has('sent to') &&
        !has('paid to')) {
      return balanceEnquiry;
    }
    if (has('failed') ||
        has('unsuccessful') ||
        has('declined') ||
        has('insufficient')) {
      return failure;
    }
    if (has('limit') || has('qualify') || has('borrow') || has('loan')) {
      return loanOffer;
    }
    if (has('reminder') || has('is due') || has('due on')) return reminder;
    if (has('offer') || has('bonga') || has('win ') || has('dial ')) {
      return promotion;
    }
    return other;
  }
}

/// One part of a [MessagePattern]: words that must appear as they are
/// (any letter case), or a field that takes any value of its kind. [gap]
/// is the text after it, as in the message, for showing the pattern.
class PatternPart {
  const PatternPart.words(String this.text, this.gap) : field = null;
  const PatternPart.field(PatternField this.field, this.gap) : text = null;

  final String? text;
  final PatternField? field;
  final String gap;

  Map<String, Object?> toJson() => {
    if (text != null) 't': text,
    if (field != null) 'f': field!.name,
    if (gap.isNotEmpty) 'g': gap,
  };

  static PatternPart fromJson(Map<String, Object?> json) {
    final gap = json['g'] as String? ?? '';
    final field = json['f'] as String?;
    return field != null
        ? PatternPart.field(PatternField.values.byName(field), gap)
        : PatternPart.words(json['t']! as String, gap);
  }
}

/// "Ignore similar messages" (Phase 1, S5; screen 1): a message's words, with
/// its amounts, dates, times and codes as fields that take any value. A
/// later message fits when it has the same words in the same order and a
/// value of the same kind in each field.
class MessagePattern {
  const MessagePattern(this.parts);

  /// The pattern of [message].
  factory MessagePattern.of(String message) {
    final tokens = tokenise(message);
    final parts = <PatternPart>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final gap = message.substring(
        token.end,
        i + 1 < tokens.length ? tokens[i + 1].start : message.length,
      );
      final field = _fieldOf(token.text);
      // "9:14 AM": the AM or PM goes with the time.
      if (field == null &&
          _meridiem(token.text) &&
          parts.isNotEmpty &&
          parts.last.field == PatternField.time) {
        parts.last = PatternPart.field(
          PatternField.time,
          '${parts.last.gap}${token.text}$gap',
        );
        continue;
      }
      parts.add(
        field == null
            ? PatternPart.words(token.text, gap)
            : PatternPart.field(field, gap),
      );
    }
    return MessagePattern(parts);
  }

  final List<PatternPart> parts;

  /// The value in each field of [message], in order, when it fits; null
  /// when it does not.
  List<(PatternField, String)>? read(String message) {
    final tokens = tokenise(message);
    final values = <(PatternField, String)>[];
    var t = 0;
    for (final part in parts) {
      if (t >= tokens.length) return null;
      final token = tokens[t];
      if (part.field case final field?) {
        if (_fieldOf(token.text) != field) return null;
        var text = token.text;
        t++;
        if (field == PatternField.time &&
            t < tokens.length &&
            _meridiem(tokens[t].text) &&
            _hasMeridiem(part)) {
          text = message.substring(token.start, tokens[t].end);
          t++;
        }
        values.add((field, text));
      } else {
        if (token.text.toLowerCase() != part.text!.toLowerCase()) return null;
        t++;
      }
    }
    return t == tokens.length ? values : null;
  }

  /// Whether [message] fits.
  bool fits(String message) => read(message) != null;

  /// Whether it has any field at all: one without is a single message,
  /// word for word.
  bool get hasFields => parts.any((p) => p.field != null);

  /// Whether any of its words stay fixed: a word of letters that a later
  /// message must have as it is. One made only of amounts, dates, times,
  /// codes and punctuation fits almost any message of its length, so no
  /// rule is made from it (HX-55).
  bool get hasFixedWords => parts.any(
    (p) => switch (p.text) {
      final text? => switch (shapeOf(text)) {
        TokenShape.upper || TokenShape.lower || TokenShape.title => true,
        _ => false,
      },
      null => false,
    },
  );

  /// The pattern to show (screen 2): its words, and each field by name,
  /// with the text between as in the message.
  List<(String text, PatternField? field)> get shown => [
    for (final p in parts)
      if (p.field case final field?) ...[
        (field.name, field),
        (
          field == PatternField.time && _hasMeridiem(p)
              ? p.gap.replaceFirst(
                  RegExp(r'^\s*(am|pm)', caseSensitive: false),
                  '',
                )
              : p.gap,
          null,
        ),
      ] else
        ('${p.text}${p.gap}', null),
  ];

  /// [message] in pieces, each field's text marked with its kind, as the
  /// "Not a transaction" sheet shows it (screen 1).
  static List<(String text, PatternField? field)> marked(String message) {
    final pieces = <(String, PatternField?)>[];
    final tokens = tokenise(message);
    var at = 0;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final field = _fieldOf(token.text);
      if (field == null) continue;
      var end = token.end;
      // "9:14 AM" is one time.
      if (field == PatternField.time &&
          i + 1 < tokens.length &&
          _meridiem(tokens[i + 1].text)) {
        end = tokens[++i].end;
      }
      if (token.start > at) {
        pieces.add((message.substring(at, token.start), null));
      }
      pieces.add((message.substring(token.start, end), field));
      at = end;
    }
    if (at < message.length) pieces.add((message.substring(at), null));
    return pieces;
  }

  String toJson() => jsonEncode([for (final p in parts) p.toJson()]);

  static MessagePattern fromJson(String json) => MessagePattern([
    for (final p in jsonDecode(json) as List<Object?>)
      PatternPart.fromJson((p! as Map).cast<String, Object?>()),
  ]);
}

/// The balance a balance enquiry shows, in minor units of a currency with
/// two minor digits: the first amount after the word "balance". Null when
/// there is none.
int? enquiryBalanceMinor(String message) {
  final match = RegExp(
    r'balance\D{0,40}?(-?\d[\d,]*(?:\.\d{1,2})?)',
    caseSensitive: false,
  ).firstMatch(message);
  if (match == null) return null;
  final text = match.group(1)!.replaceAll(',', '');
  final negative = text.startsWith('-');
  final parts = (negative ? text.substring(1) : text).split('.');
  final major = int.tryParse(parts[0]);
  if (major == null) return null;
  final cents = parts.length > 1 ? int.parse(parts[1].padRight(2, '0')) : 0;
  final minor = major * 100 + cents;
  return negative ? -minor : minor;
}

bool _meridiem(String text) {
  final t = text.toLowerCase();
  return t == 'am' || t == 'pm';
}

/// Whether a time field took its AM or PM with it ([MessagePattern.of]
/// keeps it at the start of the field's gap).
bool _hasMeridiem(PatternPart part) =>
    RegExp(r'^\s*(am|pm)\b', caseSensitive: false).hasMatch(part.gap);

PatternField? _fieldOf(String text) => switch (shapeOf(text)) {
  TokenShape.integer ||
  TokenShape.decimal ||
  TokenShape.grouped => PatternField.amount,
  TokenShape.date => PatternField.date,
  TokenShape.time => PatternField.time,
  TokenShape.mixed || TokenShape.mask => PatternField.code,
  _ => null,
};

/// Why "Ignore similar messages" makes no rule from a message (HX-55).
enum RuleRefusal {
  /// It says money moved ([movesMoney]), or it waits for an answer about
  /// its line: it is cleared on its own.
  movesMoney,

  /// Nothing but amounts, dates, times and codes: no word stays fixed
  /// ([MessagePattern.hasFixedWords]).
  noFixedWords,

  /// Kept to a line, but the line it came on is not known.
  lineNotKnown,

  /// Kept to a line, but messages from more than one sender or institution
  /// fit it, so it is not about one sender's notices.
  manySenders,
}

/// A rule "Ignore similar messages" refused to make, and why.
class RuleRefused extends StateError {
  RuleRefused(this.reason) : super('No rule is made: ${reason.name}');

  final RuleRefusal reason;
}

/// Whether [message] says money moved: one no reader read that does is
/// cleared on its own, never by a rule, so a payment is never set aside
/// with others like it.
bool movesMoney(String message) => RegExp(
  r'\b(received|sent|paid|credited|debited|deposited|withdrawn|withdrew|'
  r'transferred|purchased|bought|repaid|reversed|refunded)\b',
  caseSensitive: false,
).hasMatch(message);

/// A message rule as the screens see it (Phase 1, S5; screen 2).
class MessageRule {
  const MessageRule({
    required this.id,
    required this.institutionId,
    required this.kind,
    required this.pattern,
    required this.keepsBalance,
    required this.enabled,
    required this.matchCount,
    required this.createdAt,
    this.setAsideNow = 0,
    this.line,
  });

  final int id;
  final String institutionId;
  final RuleKind kind;

  /// Null for a format remembered before version 111, of which only a
  /// fingerprint is kept.
  final MessagePattern? pattern;

  /// Keeps a balance enquiry's balance as evidence.
  final bool keepsBalance;
  final bool enabled;

  /// How many messages it has set aside.
  final int matchCount;
  final DateTime createdAt;

  /// Of those, how many are still set aside: what undoing it brings back.
  final int setAsideNow;

  /// The name of the line it is kept to (L-8, D-17); null for a rule for
  /// the whole institution.
  final String? line;

  @override
  bool operator ==(Object other) =>
      other is MessageRule &&
      other.id == id &&
      other.institutionId == institutionId &&
      other.kind == kind &&
      other.pattern?.toJson() == pattern?.toJson() &&
      other.keepsBalance == keepsBalance &&
      other.enabled == enabled &&
      other.matchCount == matchCount &&
      other.createdAt == createdAt &&
      other.setAsideNow == setAsideNow &&
      other.line == line;

  @override
  int get hashCode =>
      Object.hash(id, enabled, matchCount, keepsBalance, setAsideNow);
}
