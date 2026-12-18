import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/about_you/about_you.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../theme/brand_tokens.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/about_you_providers.dart';
import 'setup_parts.dart';

/// About you: three short questions, each skippable. Offered after the
/// first look at the money at setup, once more on Home, and in Profile.
/// Goals suggests one goal; Plan is never started from the answers (it
/// lists only what the person adds). The answers stay on this phone.
class AboutYouScreen extends ConsumerStatefulWidget {
  const AboutYouScreen({this.onboarding = false, super.key});

  /// At setup, finishing or skipping all ends setup and opens Home; from
  /// Profile or Home it goes back.
  final bool onboarding;

  @override
  ConsumerState<AboutYouScreen> createState() => _AboutYouScreenState();
}

class _AboutYouScreenState extends ConsumerState<AboutYouScreen> {
  var _step = 0;
  var _why = false;
  var _saving = false;
  var _failed = false;
  WhoYouAre? _who;
  var _whoTouched = false;
  Set<WhatMatters>? _matters;
  Set<RegularPayment>? _pays;

  static const _whys = [
    'It picks which goal we suggest. Nothing else changes.',
    'It picks your first goal. Nothing else changes.',
    'It helps us understand your money. Your plan stays empty until you '
        'add your own items.',
  ];

  AboutYou? get _saved => ref.read(aboutYouProvider).value;

  WhoYouAre? get _whoNow => _whoTouched ? _who : _saved?.who;
  Set<WhatMatters> get _mattersNow => _matters ?? _saved?.matters ?? const {};
  Set<RegularPayment> get _paysNow => _pays ?? _saved?.pays ?? const {};

  void _next() {
    if (_step < 2) {
      setState(() {
        _step++;
        _why = false;
      });
    } else {
      _finish();
    }
  }

  void _back() {
    if (_step > 0) {
      setState(() {
        _step--;
        _why = false;
      });
    } else {
      _leave();
    }
  }

  /// Saves the answers and leaves.
  Future<void> _finish() async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final AboutYou base = await ref.read(aboutYouProvider.future);
      final answers = base.copyWith(
        who: () => _whoNow,
        matters: _mattersNow,
        pays: _paysNow,
        answered: true,
      );
      await ref.read(aboutYouProvider.notifier).save(answers);
    } on Object catch (error) {
      debugPrint('About you could not be saved: $error');
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    await _leave();
  }

  Future<void> _leave() async {
    if (widget.onboarding) {
      await finishSetup(context, ref);
    } else if (mounted) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    // Answers saved earlier show once read.
    ref.watch(aboutYouProvider);
    final (title, intro) = switch (_step) {
      0 => ('Which best describes you now?', 'Choose one.'),
      1 => ('What matters most?', 'Pick one or more.'),
      _ => ('Which do you pay regularly?', 'Pick all that fit.'),
    };
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('About you'),
          actions: [
            TextButton(
              key: const Key('about-skip-all'),
              onPressed: _saving ? null : _leave,
              child: const Text('Skip all'),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(top: 8, bottom: Layout.listEnd(context)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ledgerGutter,
                    16,
                    ledgerGutter,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${_step + 1} of 3',
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: theme.textTheme.headlineSmall!.copyWith(
                            fontFamily: BrandTokens.displayFont,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        intro,
                        style: theme.textTheme.bodyLarge!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const Key('about-why'),
                          style: TextButton.styleFrom(
                            foregroundColor: theme.colorScheme.onSurface,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () => setState(() => _why = !_why),
                          icon: Icon(
                            _why ? Icons.expand_less : Icons.expand_more,
                          ),
                          label: const Text('Why we ask'),
                        ),
                      ),
                      if (_why)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 24,
                            bottom: 8,
                          ),
                          child: Text(
                            _whys[_step],
                            style: theme.textTheme.bodySmall!.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                switch (_step) {
                  0 => _Picks(
                    single: true,
                    items: [
                      for (final w in WhoYouAre.values)
                        _Item(
                          key: 'who-${w.name}',
                          label: w.label,
                          hint: w.hint,
                          on: _whoNow == w,
                          onTap: () => setState(() {
                            _who = _whoNow == w ? null : w;
                            _whoTouched = true;
                          }),
                        ),
                    ],
                  ),
                  1 => _Picks(
                    items: [
                      for (final m in WhatMatters.values)
                        _Item(
                          key: 'matters-${m.name}',
                          label: m.label,
                          hint: m.hint,
                          on: _mattersNow.contains(m),
                          onTap: () => setState(
                            () => _matters = _toggle(_mattersNow, m),
                          ),
                        ),
                    ],
                  ),
                  _ => _Chips(
                    items: [
                      for (final p in RegularPayment.values)
                        _Item(
                          key: 'pays-${p.name}',
                          label: p.label,
                          on: _paysNow.contains(p),
                          onTap: () =>
                              setState(() => _pays = _toggle(_paysNow, p)),
                        ),
                    ],
                  ),
                },
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ledgerGutter,
                    20,
                    ledgerGutter,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SetupAction(
                        key: const Key('about-continue'),
                        label: 'Continue',
                        busy: _saving,
                        problem: _failed
                            ? 'Your answers could not be saved.'
                            : null,
                        onPressed: _next,
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        key: const Key('about-skip'),
                        onPressed: _saving
                            ? null
                            : () {
                                // Skip leaves this question's answer as it was.
                                setState(() {
                                  switch (_step) {
                                    case 0:
                                      _whoTouched = false;
                                    case 1:
                                      _matters = null;
                                    default:
                                      _pays = null;
                                  }
                                });
                                _next();
                              },
                        child: const Text('Skip'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Set<T> _toggle<T>(Set<T> set, T item) =>
    set.contains(item) ? ({...set}..remove(item)) : {...set, item};

class _Item {
  const _Item({
    required this.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.hint,
  });

  final String key;
  final String label;
  final String? hint;
  final bool on;
  final VoidCallback onTap;
}

/// The answers as Ledger lines: each a row, with hairlines between and
/// picked ones in red with a check and no fill.
class _Picks extends StatelessWidget {
  const _Picks({required this.items, this.single = false});

  final List<_Item> items;
  final bool single;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, item) in items.indexed) ...[
        if (i > 0) const LedgerHair(),
        _PickRow(item, single: single),
      ],
    ],
  );
}

class _PickRow extends StatelessWidget {
  const _PickRow(this.item, {required this.single});

  final _Item item;
  final bool single;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final ink = item.on ? colors.link : theme.colorScheme.onSurface;
    return MergeSemantics(
      child: Semantics(
        checked: item.on,
        inMutuallyExclusiveGroup: single,
        child: InkWell(
          key: Key(item.key),
          onTap: item.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ledgerGutter,
                vertical: 10,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.label,
                          style: theme.textTheme.bodyLarge!.copyWith(
                            color: ink,
                            fontWeight: item.on ? FontWeight.w600 : null,
                          ),
                        ),
                        if (item.hint != null)
                          Text(
                            item.hint!,
                            style: theme.textTheme.bodySmall!.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Kept in place when not picked, so rows do not shift.
                  Icon(
                    Icons.check,
                    size: 20,
                    color: item.on ? colors.link : Colors.transparent,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Short answers as round chips, picked ones filled.
class _Chips extends StatelessWidget {
  const _Chips({required this.items});

  final List<_Item> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(ledgerGutter, 8, ledgerGutter, 0),
    child: Wrap(spacing: 8, children: [for (final item in items) _Chip(item)]),
  );
}

/// A chip drawn 38 high, with a 48 high target.
class _Chip extends StatelessWidget {
  const _Chip(this.item);

  final _Item item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final ink = theme.colorScheme.onSurface;
    return MergeSemantics(
      child: Semantics(
        checked: item.on,
        child: InkWell(
          key: Key(item.key),
          onTap: item.onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Container(
              constraints: const BoxConstraints(minHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: ShapeDecoration(
                color: item.on ? ink : null,
                shape: StadiumBorder(
                  side: BorderSide(color: item.on ? ink : colors.border),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      item.label,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: item.on ? theme.colorScheme.surface : ink,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
