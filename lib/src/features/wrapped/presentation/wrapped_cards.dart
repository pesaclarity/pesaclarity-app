import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/wrapped/money_type.dart';
import '../../../domain/wrapped/year_figures.dart';
import '../../../domain/wrapped/year_ledger.dart';
import '../../../domain/wrapped/year_review.dart';
import '../../../theme/brand_tokens.dart';

/// What one card of the story shows: a summary a screen reader
/// reads in place of the picture, the picture and whether it waits for the
/// person (a quiz or a flip) before it moves on.
class WrapCardView {
  const WrapCardView({
    required this.summary,
    required this.body,
    this.waits = false,
  });

  final String summary;
  final Widget body;
  final bool waits;
}

/// The story's colours, the app's own: Pesa red, green, ink and amber,
/// each with a darker end for its gradient. White text reads on all.
const wrapPalette = [
  (BrandTokens.brand, Color(0xFF7A0A1C)),
  (Color(0xFF0A7A52), Color(0xFF054A31)),
  (Color(0xFF161616), Color(0xFF2E2E2E)),
  (BrandTokens.warning, Color(0xFF6E3205)),
];

/// The story's first colour, from the year's spending personality.
int wrapColourOf(MoneyType type) => switch (type) {
  MoneyType.provider || MoneyType.steadySaver => 1,
  MoneyType.billPayer || MoneyType.planner => 2,
  MoneyType.hustler || MoneyType.balancer => 3,
  MoneyType.weekendSpender || MoneyType.cashMover => 0,
};

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

const _weekdayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

String _plural(int n, String one, [String? many]) =>
    '${_count(n)} ${n == 1 ? one : many ?? '${one}s'}';

/// [n] with its thousands grouped: 1,204.
String _count(int n) => n.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

String _list(List<String> words) => switch (words.length) {
  0 => '',
  1 => words.single,
  _ => '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}',
};

/// The colour a story starts on: from the spending personality, and ink
/// for a business.
int wrapColourOfReview(YearReview r) =>
    r.isBusiness ? 2 : wrapColourOf(r.now.moneyType.type);

/// White text in the story's sizes. Big text keeps to one line, shrinking
/// to fit rather than breaking a word.
class WrapText extends StatelessWidget {
  const WrapText(
    this.text, {
    super.key,
    this.size = 16,
    this.weight = FontWeight.w600,
    this.big = false,
    this.color = Colors.white,
    this.align,
  });

  final String text;
  final double size;
  final FontWeight weight;
  final bool big;
  final Color color;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: color,
      fontSize: size,
      fontWeight: weight,
      height: big ? 1.0 : 1.25,
      letterSpacing: big ? -1 : 0,
    );
    final child = Text(text, style: style, textAlign: align);
    if (!big) return child;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: child,
    );
  }
}

/// A number that counts up to [value] as the card opens, unless motion is
/// reduced.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, required this.format, this.size = 52});

  final int value;
  final String Function(int) format;
  final double size;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: still ? value : 0, end: value),
      duration: still ? Duration.zero : const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) =>
          WrapText(format(v), size: size, weight: FontWeight.w900, big: true),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: WrapText(text, size: 13, weight: FontWeight.w700),
      ),
    ),
  );
}

/// Bars that grow from nothing, the [highlight] one in white.
class _Bars extends StatelessWidget {
  const _Bars(this.values, this.labels, {this.highlight, this.height = 120});

  final List<int> values;
  final List<String> labels;
  final int? highlight;
  final double height;

  @override
  Widget build(BuildContext context) {
    final top = values.fold(1, math.max);
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < values.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: still ? 1 : 0, end: 1),
                      duration: still
                          ? Duration.zero
                          : Duration(milliseconds: 700 + 60 * i),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) => Container(
                        height: math.max(3, height * values[i] / top * t),
                        decoration: BoxDecoration(
                          color: i == highlight
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.4),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(5),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final l in labels)
              Expanded(
                child: Text(
                  l,
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter(this.label, this.percent);

  final String label;
  final int percent;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WrapText(label, size: 14),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 16,
              color: Colors.white.withValues(alpha: 0.25),
              alignment: AlignmentDirectional.centerStart,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : 0, end: 1),
                duration: still ? Duration.zero : const Duration(seconds: 1),
                builder: (context, t, _) => FractionallySizedBox(
                  widthFactor: (percent.clamp(0, 100) / 100) * t,
                  child: Container(color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of a summary box: a label and its value.
class WrapRow extends StatelessWidget {
  const WrapRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    // Side by side when both fit; with large text the value moves under
    // its label rather than breaking a word.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      runSpacing: 2,
      children: [
        WrapText(label, size: 15, weight: FontWeight.w700),
        WrapText(
          value,
          size: 15,
          weight: FontWeight.w700,
          align: TextAlign.end,
        ),
      ],
    ),
  );
}

/// A dark box of rows.
class WrapBox extends StatelessWidget {
  const WrapBox({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

Widget _column(List<Widget> children) =>
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);

const _gap = SizedBox(height: 14);

/// The story's title: "Your 2026", "Your 2026 so far", or the business's
/// name before the year.
String yearTitle(YearReview r) {
  final year = r.soFar ? '${r.year} so far' : '${r.year}';
  return r.isBusiness ? '${r.space.name} · $year' : 'Your $year';
}

/// [r]'s money as text, in the currency its figures are in.
String Function(int) _moneyOf(YearReview r) =>
    (minor) => formatMoney(Money(minor, currency: r.now.currency));

String _signed(String Function(int) money, int minor) =>
    minor > 0 ? '+${money(minor)}' : money(minor);

String _date(CalendarDate d) => '${d.day} ${_monthNames[d.month - 1]}';

/// What the figures leave out, in plain words: days before the records
/// begin, months with no record, records in a currency with no rate, and a
/// year before that is not compared.
List<String> coverageNotes(YearReview r) {
  final c = r.now.coverage;
  final empty = [for (final m in c.emptyMonths) _monthNames[m.month - 1]];
  return [
    if (c.start case final s? when s.isAfter(c.from))
      'Your records start on ${_date(s)}.',
    if (empty.isNotEmpty)
      'No records for ${_list(empty)}: they may be missing, so those days '
          'are left out of day counts.',
    for (final MapEntry(key: code, value: n)
        in r.now.ledger.unconverted.entries)
      '${_plural(n, 'transaction')} in $code ${n == 1 ? 'is' : 'are'} in no '
          'total: there is no exchange rate.',
    if (r.beforeUncovered) notComparedNote(r),
  ];
}

/// Why the year before is not compared (HX-62), with the dates each
/// stretch's records cover: "Covers 1 Jan to 30 Dec. 2025 covers 3 Mar to
/// 30 Dec, so the two are not compared."
String notComparedNote(YearReview r) {
  String? covers(YearCoverage? c) {
    if (c == null) return null;
    CalendarDate? first, last;
    for (var d = c.from; d.isBefore(c.to); d = d.addDays(1)) {
      if (!c.covers(d)) continue;
      first ??= d;
      last = d;
    }
    if (first == null || last == null) return null;
    final gaps = [
      for (final m in c.emptyMonths)
        if (m.firstDay.isAfter(first) && m.lastDay.isBefore(last))
          _monthNames[m.month - 1],
    ];
    String day(CalendarDate d) =>
        '${d.day} ${_monthNames[d.month - 1].substring(0, 3)}';
    return '${day(first)} to ${day(last)}'
        '${gaps.isEmpty ? '' : ', with no records for ${_list(gaps)}'}';
  }

  final now = covers(r.now.coverage);
  final before = covers(r.beforeCoverage);
  return 'Covers ${now ?? 'no days'}. '
      '${r.year - 1} covers ${before ?? 'other days'}, '
      'so the two are not compared.';
}

WrapCardView introCard(YearReview r) {
  final hey = r.name == null ? 'Hey there' : 'Hey ${r.name}';
  // Plain: a year with ten transactions is not "a lot".
  final big = r.soFar ? '${r.year} so far.' : 'Your ${r.year}.';
  final last = r.now.to.addDays(-1);
  final line =
      '${r.isBusiness ? '${r.space.name}. ' : ''}'
      '${_plural(r.now.transactions, 'transaction')}, '
      '${_date(r.now.from)} to ${_date(last)}.';
  final notes = coverageNotes(r);
  return WrapCardView(
    summary: '$hey. $big $line ${notes.join(' ')}',
    body: _column([
      WrapText(hey, size: 16),
      _gap,
      WrapText(big, size: 56, weight: FontWeight.w900, big: true),
      _gap,
      WrapText(line, size: 22, weight: FontWeight.w800),
      if (notes.isNotEmpty)
        WrapBox(children: [for (final n in notes) WrapNote(n)]),
      const SizedBox(height: 28),
      const WrapText("Let's look back at your year →", size: 16),
    ]),
  );
}

/// A line of small print in a [WrapBox].
class WrapNote extends StatelessWidget {
  const WrapNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: WrapText(text, size: 14, weight: FontWeight.w500),
  );
}

/// The quiz: three months to choose from. [answer] is the month chosen,
/// null until then. Personal asks where most went out; a business, where
/// most came in.
WrapCardView quizCard(
  YearReview r, {
  required int? answer,
  required ValueChanged<int> onAnswer,
}) {
  final money = _moneyOf(r);
  final business = r.isBusiness;
  final months = business ? r.now.quizInMonths! : r.now.quizMonths!;
  final right = business ? r.now.topInMonth! : r.now.topMonth!;
  final bars = business ? r.now.monthlyInMinor : r.now.monthlyOutMinor;
  final rightName = _monthNames[right - 1];
  final amount = money(bars[right - 1]);
  final question = business
      ? 'Which month did the most money come in?'
      : 'Which month did you spend the most?';
  final what = business ? 'came in' : 'went out';
  final verdict = answer == null
      ? null
      : answer == right
      ? 'Yes! $rightName. $amount $what.'
      : 'Close, but it was $rightName: $amount $what.';
  return WrapCardView(
    waits: answer == null,
    summary: verdict == null
        ? 'Quick one. $question Choose one.'
        : '$question $verdict',
    body: _column([
      const WrapText('Quick one', size: 16),
      const SizedBox(height: 10),
      WrapText(question, size: 22, weight: FontWeight.w800),
      const SizedBox(height: 18),
      for (final m in months)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _Choice(
            label: _monthNames[m - 1],
            state: answer == null
                ? null
                : m == right
                ? true
                : false,
            onTap: answer == null ? () => onAnswer(m) : null,
          ),
        ),
      if (verdict != null) ...[
        WrapText(verdict, size: 20, weight: FontWeight.w800),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: _Bars(bars, [
            for (final n in _monthNames) n[0],
          ], highlight: right - 1),
        ),
      ],
    ]),
  );
}

/// Money received: Home's money in, with income and money not yet sorted
/// apart, and borrowing beside it, never in it.
WrapCardView moneyInCard(YearReview r) {
  final money = _moneyOf(r);
  final f = r.now;
  final change = r.inChangePercent;
  final rows = [
    if (f.incomeMinor != f.moneyInMinor) ('Income', f.incomeMinor),
    if (f.notSortedMinor > 0) ('Unclassified transactions', f.notSortedMinor),
    if (f.borrowedMinor > 0) ('Borrowed', f.borrowedMinor),
  ];
  final borrowed = f.borrowedMinor > 0
      ? "Borrowing is owed back, so it isn't money received."
      : null;
  final changeText = change == null
      ? ''
      : ', ${_changeWords(change)} on ${r.year - 1}';
  return WrapCardView(
    summary:
        'Money received. In ${r.year} you received '
        '${money(f.moneyInMinor)}$changeText. '
        '${[for (final (l, v) in rows) '$l ${money(v)}'].join('. ')}'
        '${rows.isEmpty ? '' : '. '}${borrowed ?? ''}',
    body: _column([
      const WrapText('Money received', size: 16),
      const SizedBox(height: 6),
      WrapText('In ${r.year} you received', size: 22, weight: FontWeight.w800),
      CountUp(f.moneyInMinor, format: money, size: 48),
      if (change != null) _Pill('${_arrow(change)} on ${r.year - 1}'),
      if (rows.isNotEmpty)
        WrapBox(children: [for (final (l, v) in rows) WrapRow(l, money(v))]),
      if (borrowed != null) ...[_gap, WrapText(borrowed, size: 15)],
    ]),
  );
}

String _arrow(int change) => change >= 0 ? '▲ $change%' : '▼ ${change.abs()}%';

String _changeWords(int change) =>
    change >= 0 ? 'up $change%' : 'down ${change.abs()}%';

/// Personal's income and spending balance (money received less money out,
/// as Home's difference) with the savings rate beside it, or a business's
/// operating cash flow (cash in less cash out: spending, fees, interest,
/// tax and supplier payments). Debt repaid and tax for Personal, and
/// borrowing, debt repaid and the owner's own money for a business, are
/// rows of their own, never netted in.
WrapCardView cashFlowCard(YearReview r) {
  final money = _moneyOf(r);
  final f = r.now;
  final b = r.business;
  final inMinor = b?.cashInMinor ?? f.moneyInMinor;
  final outMinor = b?.cashOutMinor ?? f.moneyOutMinor;
  final net = b?.operatingCashFlowMinor ?? f.netCashFlowMinor;
  final rate = b == null ? f.savingsRatePercent : null;
  final rateBefore = rate == null ? null : r.before?.savingsRatePercent;
  final rows = [
    (b == null ? 'Money received' : 'Cash in', inMinor),
    (b == null ? 'Money out' : 'Cash out', outMinor),
    if (b == null && f.debtRepaidMinor > 0) ('Debt repaid', f.debtRepaidMinor),
    if (b == null && f.taxMinor > 0) ('Tax paid', f.taxMinor),
  ];
  // A business's money that is not operating cash, shown beside it.
  final apart = [
    if (b != null && b.borrowedMinor != 0) ('Borrowed', b.borrowedMinor),
    if (b != null && b.debtRepaidMinor != 0) ('Debt repaid', b.debtRepaidMinor),
    if (b != null && b.ownerMoneyInMinor != 0)
      ('Owner money in', b.ownerMoneyInMinor),
    if (b != null && b.ownerMoneyOutMinor != 0)
      ('Owner money out', b.ownerMoneyOutMinor),
  ];
  final title = b == null
      ? 'Income and spending balance'
      : 'Operating cash flow';
  final how = b == null
      ? 'Money in less spending and fees. Savings, loan repayments and tax '
            'are not in it.'
      : 'Cash received less spending, fees, interest, tax and supplier '
            'payments. Borrowing, debt repaid and owner money are not in it.';
  final saving = switch (rate) {
    null => null,
    final s when s < 0 =>
      'More came out of savings than went in: '
          '${money(-f.savedMinor)}.',
    0 => 'Nothing went into savings in your records.',
    final s when s > 100 =>
      '${money(f.savedMinor)} went into savings, more than the '
          '${money(f.incomeMinor)} of income recorded. It may have come '
          'from earlier balances, borrowed money or income not yet sorted.',
    final s =>
      'Savings rate $s%: ${money(f.savedMinor)} into savings, of '
          '${money(f.incomeMinor)} income'
          '${rateBefore == null ? '' : '. In ${r.year - 1}: $rateBefore%'}.',
  };
  return WrapCardView(
    summary:
        '$title ${_signed(money, net)}. $how '
        '${[for (final (l, v) in rows + apart) '$l ${money(v)}'].join('. ')}. '
        '${saving ?? ''}',
    body: _column([
      WrapText(title, size: 16),
      CountUp(net, format: (v) => _signed(money, v), size: 48),
      const SizedBox(height: 4),
      WrapText(how, size: 16),
      WrapBox(children: [for (final (l, v) in rows) WrapRow(l, money(v))]),
      if (apart.isNotEmpty)
        WrapBox(children: [for (final (l, v) in apart) WrapRow(l, money(v))]),
      if (rate != null) ...[
        const SizedBox(height: 22),
        WrapText(
          rate < 0
              ? 'Savings went down'
              : rate > 100
              ? 'Savings rate over 100%'
              : 'Savings rate $rate%',
          size: 22,
          weight: FontWeight.w800,
        ),
        if (rate >= 0 && rate <= 100)
          ExcludeSemantics(
            child: _column([
              _Meter('${r.year}', rate),
              if (rateBefore != null)
                _Meter('${r.year - 1}', rateBefore.clamp(0, 100)),
            ]),
          ),
        const SizedBox(height: 10),
        WrapText(saving!, size: 15),
      ],
    ]),
  );
}

/// The spending personality, face down until [open]: just for fun, with
/// the figure that earned it.
WrapCardView moneyTypeCard(
  YearReview r, {
  required bool open,
  required VoidCallback onOpen,
}) {
  final pick = r.now.moneyType;
  final last = r.before?.hasPersonality ?? false
      ? r.before!.moneyType.type
      : null;
  final why = _typeWhy(pick.type, r.now);
  final extra = [
    if (last != null)
      last == pick.type
          ? 'Same as ${r.year - 1}.'
          : 'In ${r.year - 1}: ${last.label}.',
    if (pick.nearMiss case final near?) 'Near miss: ${near.label}.',
  ].join(' ');
  return WrapCardView(
    waits: !open,
    summary: open
        ? 'Just for fun. Your ${r.year} spending personality is '
              '${pick.type.label}. $why $extra'
        : 'Just for fun. Your ${r.year} spending personality is hidden. '
              'Use Reveal to see it.',
    body: _column([
      const WrapText('Spending personality', size: 16),
      const _Pill('Just for fun'),
      const SizedBox(height: 12),
      WrapText(
        'Your ${r.year} spending personality is…',
        size: 22,
        weight: FontWeight.w800,
      ),
      const SizedBox(height: 18),
      _Flip(
        open: open,
        onOpen: onOpen,
        back: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            WrapText(
              pick.type.label,
              size: 30,
              weight: FontWeight.w900,
              color: BrandTokens.text,
              align: TextAlign.center,
            ),
            const SizedBox(height: 8),
            WrapText(
              why,
              size: 15,
              color: BrandTokens.text,
              align: TextAlign.center,
            ),
          ],
        ),
      ),
      if (open && extra.isNotEmpty) ...[
        const SizedBox(height: 14),
        WrapText(extra, size: 15),
      ],
    ]),
  );
}

String _typeWhy(MoneyType type, YearFigures f) {
  String pc(double share) => '${(share * 100).round()}%';
  final p = f.pattern;
  return switch (type) {
    MoneyType.provider =>
      '${pc(p.familyShare)} of money out was sent to family.',
    MoneyType.billPayer => '${pc(p.billShare)} of money out went to paybills.',
    MoneyType.steadySaver =>
      '${pc(p.savedShare)} of your income went into savings.',
    MoneyType.weekendSpender =>
      '${pc(p.weekendShare)} of your spending was on weekends.',
    MoneyType.cashMover =>
      '${pc(p.cashShare)} of what left your accounts was cash taken out.',
    MoneyType.hustler =>
      '${pc(p.businessShare)} of your income was earned in business.',
    MoneyType.planner => 'Your months of spending looked a lot alike.',
    MoneyType.balancer => 'No one pattern stood out.',
  };
}

WrapCardView placesCard(YearReview r) {
  final money = _moneyOf(r);
  final places = r.now.places;
  final first = places.first;
  final head = first.count >= 50
      ? '${first.name} basically knows you by name.'
      : 'You kept going back to ${first.name}.';
  return WrapCardView(
    summary:
        'Your top ${places.length} spots. $head '
        '${[for (final (i, p) in places.indexed) '${i + 1}, ${p.name}: ${_plural(p.count, 'time')}, ${money(p.amountMinor)}'].join('. ')}.',
    body: _column([
      WrapText('Your top ${places.length} spots', size: 16),
      const SizedBox(height: 6),
      WrapText(head, size: 22, weight: FontWeight.w800),
      const SizedBox(height: 8),
      Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: BrandTokens.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            for (final (i, p) in places.indexed) _Ranked(i + 1, p, money),
          ],
        ),
      ),
    ]),
  );
}

WrapCardView personCard(YearReview r) {
  final money = _moneyOf(r);
  final p = r.now.people.first;
  final weeks = r.now.from.daysUntil(r.now.to) / 7;
  final line = p.count >= weeks * 0.8
      ? 'About once a week.'
      : p.count >= 12
      ? 'More than once a month.'
      : null;
  return WrapCardView(
    summary:
        'Your number one person is ${p.name}. '
        '${_plural(p.count, 'time')}, ${money(p.amountMinor)}. ${line ?? ''}',
    body: _column([
      const WrapText('Your number one person', size: 16),
      const SizedBox(height: 16),
      WrapText(p.name, size: 56, weight: FontWeight.w900, big: true),
      _gap,
      WrapText(
        '${_plural(p.count, 'time')}. ${money(p.amountMinor)}.',
        size: 22,
        weight: FontWeight.w800,
      ),
      if (line != null) ...[
        const SizedBox(height: 10),
        WrapText(line, size: 16),
      ],
    ]),
  );
}

WrapCardView rhythmCard(YearReview r) {
  final day = r.now.topWeekday!;
  final name = _weekdayNames[day - 1];
  final lastDay = r.before?.topWeekday;
  final lasted = r.now.daysLasted;
  final lastedBefore = r.before?.daysLasted;
  final pill = lastDay == null
      ? null
      : lastDay == day
      ? '${name}s had you in ${r.year - 1} too'
      : '${_weekdayNames[lastDay - 1]}s had you in ${r.year - 1}';
  final payday = switch ((lasted, r.now.payday)) {
    (final days?, final pay?) =>
      'Your pay came ${_plural(pay.count, 'time')}, about every '
          '${_plural(pay.gapDays, 'day')}. Spending passed each pay after '
          'about ${_plural(days, 'day')}.'
          '${lastedBefore == null ? '' : ' In ${r.year - 1}: $lastedBefore.'}',
    _ => null,
  };
  return WrapCardView(
    summary:
        'Your rhythm. You spent most on ${name}s. '
        '${pill == null ? '' : '$pill. '}${payday ?? ''}',
    body: _column([
      const WrapText('Your rhythm', size: 16),
      WrapText('$name person.', size: 52, weight: FontWeight.w900, big: true),
      if (pill != null) _Pill(pill),
      const SizedBox(height: 18),
      ExcludeSemantics(
        child: _Bars(
          r.now.weekdayOutMinor,
          const ['M', 'T', 'W', 'T', 'F', 'S', 'S'],
          highlight: day - 1,
          height: 130,
        ),
      ),
      if (payday != null) ...[
        const SizedBox(height: 16),
        WrapText(payday, size: 16),
      ],
    ]),
  );
}

/// Financial costs: fees, charges, Fuliza's charges, exchange costs and
/// loan interest. The price of moving and borrowing money, not spending
/// on things and not budget leaks.
WrapCardView costsCard(YearReview r) {
  final money = _moneyOf(r);
  final f = r.now;
  final l = f.ledger;
  final change = r.costsChangePercent;
  final compare = change == null
      ? ''
      : change <= 0
      ? ' Down ${change.abs()}% on ${r.year - 1}.'
      : ' Up $change% on ${r.year - 1}.';
  final everyday = r.now.currency == 'KES'
      ? everydayOf(f.financialCostsMinor)
      : null;
  final line = everyday == null || everyday.count == 0
      ? compare.trim()
      : "That's about ${everyday.count} ${everyday.what}.$compare";
  final rows = [
    if (l.chargesMinor > 0) ('Transaction charges', l.chargesMinor),
    if (l.exchangeMinor > 0) ('Exchange costs', l.exchangeMinor),
    if (l.fulizaChargesMinor > 0) ('Fuliza charges', l.fulizaChargesMinor),
    if (l.interestMinor > 0) ('Loan interest', l.interestMinor),
  ];
  return WrapCardView(
    summary:
        'Financial costs: ${money(f.financialCostsMinor)} went to fees, '
        'charges and interest. $line '
        '${[for (final (l, v) in rows) '$l ${money(v)}'].join(', ')}.',
    body: _column([
      const WrapText('Financial costs', size: 16),
      CountUp(f.financialCostsMinor, format: money, size: 48),
      const SizedBox(height: 8),
      const WrapText(
        'went to fees, charges and interest.',
        size: 22,
        weight: FontWeight.w800,
      ),
      if (line.isNotEmpty) ...[_gap, WrapText(line, size: 16)],
      WrapBox(children: [for (final (l, v) in rows) WrapRow(l, money(v))]),
    ]),
  );
}

/// Fuliza use and days with no recorded spending, against the year before
/// when it is compared. Never "no-spend days": a day whose records never
/// reached the app looks just the same.
WrapCardView habitsCard(YearReview r) {
  final f = r.now;
  final b = r.before;
  final run = f.longestRunStart == null
      ? null
      : 'Longest stretch with no recorded spending: '
            '${_plural(f.longestRun, 'day')}, from '
            '${_date(f.longestRunStart!)}.';
  return WrapCardView(
    summary:
        'Your habits. You used Fuliza ${_plural(f.fulizaDraws, 'time')}'
        '${b == null ? '' : ', against ${b.fulizaDraws} the year before'}. '
        '${_plural(f.noRecordedSpendDays, 'day')} with no recorded spending'
        '${b == null ? '' : ', against ${b.noRecordedSpendDays}'}. '
        '${run ?? ''}',
    body: _column([
      const WrapText('Your habits', size: 16),
      _Versus(b?.fulizaDraws, f.fulizaDraws, 'times you used Fuliza'),
      _Versus(
        b?.noRecordedSpendDays,
        f.noRecordedSpendDays,
        'days with no recorded spending',
      ),
      if (run != null) ...[
        const SizedBox(height: 18),
        WrapText(run, size: 20, weight: FontWeight.w800),
      ],
    ]),
  );
}

/// A business's profit, from its books' Profit and Loss: revenue less
/// costs, with what customers owed and stock at the end beside it.
WrapCardView profitCard(YearReview r) {
  final money = _moneyOf(r);
  final b = r.business!;
  final change = b.profitChangePercent;
  final rows = [
    ('Revenue', b.revenueMinor),
    ('Costs', b.costsMinor),
    ('Profit', b.profitMinor),
    if (b.receivablesMinor > 0) ('Owed by customers', b.receivablesMinor),
    if (b.stockMinor > 0) ('Stock', b.stockMinor),
  ];
  final end = _date(r.now.to.addDays(-1));
  return WrapCardView(
    summary:
        'Profit. ${b.name} made ${money(b.profitMinor)} in ${r.year}'
        '${change == null ? '' : ', ${_changeWords(change)} on ${r.year - 1}'}. '
        '${[for (final (l, v) in rows) '$l ${money(v)}'].join('. ')}. '
        'From your Profit and Loss; owed and stock as at $end.',
    body: _column([
      const WrapText('Profit', size: 16),
      CountUp(b.profitMinor, format: money, size: 48),
      if (change != null) _Pill('${_arrow(change)} on ${r.year - 1}'),
      WrapBox(children: [for (final (l, v) in rows) WrapRow(l, money(v))]),
      _gap,
      WrapText(
        'From your Profit and Loss. Owed and stock as at $end.',
        size: 15,
      ),
    ]),
  );
}

/// A business's customers, sales and work: what it keeps, nothing more.
WrapCardView workCard(YearReview r) {
  final b = r.business!;
  final hours = (b.minutes / 60).round();
  final rows = [
    if (b.sales > 0) ('Sales', _count(b.sales)),
    if (b.daysWorked > 0) ('Days worked', _count(b.daysWorked)),
    if (hours > 0) ('Hours', _count(hours)),
    if (b.busiestProject case final p?)
      ('Busiest project', '$p · ${(b.busiestMinutes / 60).round()} h'),
  ];
  final big = b.customers > 0
      ? _plural(b.customers, 'customer')
      : _plural(b.sales, 'sale');
  return WrapCardView(
    summary:
        'Customers and work. $big. '
        '${[for (final (l, v) in rows) '$l: $v'].join('. ')}',
    body: _column([
      const WrapText('Customers and work', size: 16),
      WrapText(big, size: 52, weight: FontWeight.w900, big: true),
      if (rows.isNotEmpty)
        WrapBox(children: [for (final (l, v) in rows) WrapRow(l, v)]),
    ]),
  );
}

/// The invoices issued in the year and when they were paid: due ones on
/// time or late, those overdue at the end, those not yet due and those
/// with no due date, which are never called on time.
WrapCardView invoicesCard(YearReview r) {
  final t = r.business!.timing;
  final invoiced = [
    for (final MapEntry(:key, :value) in t.invoiced.entries)
      formatMoney(Money(value, currency: key)),
  ].join(' · ');
  final rows = [
    ('Invoiced', invoiced),
    if (t.due > 0) ('Paid on time', '${t.paidOnTime} of ${t.due} due'),
    if (t.paidLate > 0) ('Paid late', _count(t.paidLate)),
    if (t.overdue > 0) ('Overdue, unpaid', _count(t.overdue)),
    if (t.notYetDue > 0) ('Not yet due', _count(t.notYetDue)),
    if (t.noDueDate > 0) ('No due date', _count(t.noDueDate)),
    if (t.averageDaysToPay case final d?) ('Days to get paid', 'About $d'),
  ];
  return WrapCardView(
    summary:
        'Invoices. ${_plural(t.issued, 'invoice')} issued. '
        '${[for (final (l, v) in rows) '$l: $v'].join('. ')}.',
    body: _column([
      const WrapText('Invoices', size: 16),
      CountUp(t.issued, format: (v) => _plural(v, 'invoice'), size: 52),
      const WrapText('issued.', size: 22, weight: FontWeight.w800),
      WrapBox(children: [for (final (l, v) in rows) WrapRow(l, v)]),
    ]),
  );
}

/// Personal's other spaces, each with its profit on its own books: never
/// added to Personal's figures or to each other.
WrapCardView businessesCard(YearReview r) {
  String profit(WrapBusinessLine b) => switch (b.profitMinor) {
    null => "Couldn't read",
    final p => 'Profit ${formatMoney(Money(p, currency: b.currency))}',
  };
  const note =
      'Each on its own books, not added to Personal. Each has its own '
      'story in Annual reviews.';
  return WrapCardView(
    summary:
        'Your businesses. '
        '${[for (final b in r.businesses) '${b.name}: ${profit(b)}'].join('. ')}. '
        '$note',
    body: _column([
      const WrapText('Your businesses', size: 16),
      WrapText(
        _plural(r.businesses.length, 'business', 'businesses'),
        size: 52,
        weight: FontWeight.w900,
        big: true,
      ),
      WrapBox(
        children: [for (final b in r.businesses) WrapRow(b.name, profit(b))],
      ),
      _gap,
      const WrapText(note, size: 15),
    ]),
  );
}

/// The lines of the share card. Hidden (the default) swaps names for plain
/// words and amounts and rates for dots.
List<(String, String)> shareRows(YearReview r, {required bool hidden}) {
  final money = _moneyOf(r);
  final f = r.now;
  String amount(int minor) => hidden ? '${f.currency} •••••' : money(minor);
  final b = r.business;
  if (b != null) {
    return [
      if (b.revenueMinor != 0) ('Revenue', amount(b.revenueMinor)),
      if (b.revenueMinor != 0 || b.costsMinor != 0)
        ('Profit', amount(b.profitMinor)),
      // Counts say how big a business is: hidden with the amounts.
      if (b.customers > 0) ('Customers', hidden ? '••' : _count(b.customers)),
      if (b.timing.issued > 0)
        ('Invoices', hidden ? '••' : _count(b.timing.issued)),
      if (f.topInMonth case final m?) ('Busiest month', _monthNames[m - 1]),
    ];
  }
  // A rate is shared only when it reads as one: 0 to 100.
  int? asRate(int? p) => p == null || p < 0 || p > 100 ? null : p;
  final rate = asRate(f.savingsRatePercent);
  final rateBefore = asRate(r.before?.savingsRatePercent);
  return [
    if (rate != null)
      (
        'Savings rate',
        hidden
            ? '••%'
            : rateBefore == null
            ? '$rate%'
            : '$rate% · was $rateBefore%',
      ),
    if (f.places.isNotEmpty)
      ('Top spot', hidden ? f.places.first.generic : f.places.first.name),
    if (f.people.isNotEmpty)
      ('Top person', hidden ? f.people.first.generic : f.people.first.name),
    if (f.topWeekday case final d?) ('Big day', '${_weekdayNames[d - 1]}s'),
    if (f.daysLasted case final days?) ('Pay lasted', _plural(days, 'day')),
    if (f.moneyInMinor > 0) ('Money received', amount(f.moneyInMinor)),
    if (f.financialCostsMinor > 0)
      ('Financial costs', amount(f.financialCostsMinor)),
  ];
}

/// The share card's picture.
class ShareCardBox extends StatelessWidget {
  const ShareCardBox({super.key, required this.review, required this.hidden});

  final YearReview review;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final r = review;
    final colours = wrapPalette[wrapColourOfReview(r)];
    final year = r.soFar ? '${r.year} so far' : '${r.year}';
    final String who;
    final String title;
    if (r.isBusiness) {
      who = hidden ? 'My business' : r.space.name;
      title = 'Year in business';
    } else {
      who = r.name == null || hidden ? 'My' : "${r.name}'s";
      title = r.now.hasPersonality
          ? r.now.moneyType.type.label
          : 'Year in money';
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colours.$1, colours.$2],
        ),
        borderRadius: const BorderRadius.all(Radius.circular(22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WrapText(r.isBusiness ? '$who · $year' : '$who $year', size: 15),
          WrapText(title, size: 26, weight: FontWeight.w900),
          if (!r.isBusiness && r.now.hasPersonality)
            const WrapText('Spending personality, just for fun', size: 13),
          for (final (l, v) in shareRows(r, hidden: hidden)) WrapRow(l, v),
          const SizedBox(height: 6),
          const WrapText('Pesa Clarity', size: 13),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.state, this.onTap});

  final String label;

  /// Null before answering; then whether this is the right month.
  final bool? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final right = state ?? false;
    // A wrong answer fades its frame, never its words: faded text on the
    // lighter story colours fell short of the contrast check.
    final wrong = state == false;
    return Material(
      color: right
          ? Colors.white
          : Colors.white.withValues(alpha: wrong ? 0.0 : 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: wrong ? Colors.white38 : Colors.white70,
          width: 2,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          alignment: AlignmentDirectional.centerStart,
          child: WrapText(
            label,
            size: 18,
            weight: wrong ? FontWeight.w500 : FontWeight.w700,
            color: right ? BrandTokens.text : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _Flip extends StatelessWidget {
  const _Flip({required this.open, required this.onOpen, required this.back});

  final bool open;
  final VoidCallback onOpen;
  final Widget back;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final front = Semantics(
      button: true,
      label: 'Reveal my spending personality',
      excludeSemantics: true,
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Colors.white70, width: 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onOpen,
          child: const SizedBox(
            width: double.infinity,
            height: 200,
            child: Center(
              child: WrapText(
                'Tap to reveal',
                size: 20,
                weight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
    final backCard = Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 200),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: back,
    );
    if (still) return open ? backCard : front;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: open ? 1 : 0),
      duration: const Duration(milliseconds: 700),
      builder: (context, t, _) {
        final showBack = t >= 0.5;
        final angle = showBack ? (1 - t) * math.pi : t * math.pi;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.001)
            ..rotateY(angle),
          child: showBack ? backCard : front,
        );
      },
    );
  }
}

class _Ranked extends StatelessWidget {
  const _Ranked(this.rank, this.payee, this.money);

  final int rank;
  final YearPayee payee;
  final String Function(int) money;

  @override
  Widget build(BuildContext context) {
    final initials = [
      for (final w in payee.name.split(' ').where((w) => w.isNotEmpty).take(2))
        w[0].toUpperCase(),
    ].join();
    const ink = BrandTokens.text;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: ink, shape: BoxShape.circle),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: WrapText('$rank', size: 14, weight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: BrandTokens.border,
              borderRadius: BorderRadius.circular(12),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: WrapText(
                initials,
                size: 15,
                weight: FontWeight.w700,
                color: ink,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WrapText(
                  payee.name,
                  size: 16,
                  weight: FontWeight.w700,
                  color: ink,
                ),
                WrapText(
                  '${_plural(payee.count, 'time')} · ${money(payee.amountMinor)}',
                  size: 13,
                  weight: FontWeight.w500,
                  color: BrandTokens.textMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Versus extends StatelessWidget {
  const _Versus(this.before, this.now, this.label);

  final int? before;
  final int now;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (before != null) ...[
                Text(
                  '$before',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: Colors.white70,
                  ),
                ),
                const Text(
                  '  →  ',
                  style: TextStyle(color: Colors.white, fontSize: 24),
                ),
              ],
              Text(
                '$now',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 46,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
        WrapText(label, size: 15, align: TextAlign.center),
      ],
    ),
  );
}
