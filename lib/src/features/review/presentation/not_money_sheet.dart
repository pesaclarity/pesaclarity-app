import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/reader/message_pattern.dart';
import '../../../domain/review/review_item_info.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../theme/pesa_colors.dart';
import '../application/review_providers.dart';

/// What the "Not a transaction" sheet says (Phase 1, screen 1; mockup approved as
/// D-14).
abstract final class NotMoneyText {
  static const open = 'Not a transaction';
  static const title = 'Not a transaction';
  static const one = 'Ignore this message';
  static const all = 'Ignore similar messages';
  static const notOffered = 'Not offered: this message moves money.';

  /// HX-55: a rule from this message would fit nearly any message.
  static const noFixedWords =
      'Not offered: no words stay the same, so it would catch other '
      'messages.';

  /// HX-55: kept to a line, other senders' messages would fit it too.
  static const manySenders =
      'Not offered for this line: messages from other senders fit it too.';

  /// Why no rule is made, as the sheet says it.
  static String refused(RuleRefusal reason) => switch (reason) {
    RuleRefusal.noFixedWords => noFixedWords,
    RuleRefusal.manySenders => manySenders,
    RuleRefusal.movesMoney || RuleRefusal.lineNotKnown => notOffered,
  };
  // D-14, L-4: a kept balance is checked against the records.
  static const keep = 'Keep the balance as a check';
  static const keepNote =
      'A difference shows on the balance check. Changes '
      'no money.';
  static const setAside = 'Set aside';

  /// Under "Ignore similar messages": how many waiting it sets aside, this
  /// one among them.
  static String like(int n) => '$n waiting and later ones, any amount or date';

  static String setAsideN(int n) => 'Set aside $n';

  /// Under "Ignore similar messages", when the message's line is known (L-8).
  static String onlyOn(String line) => 'Only on $line';
}

/// What the person chose on the "Not a transaction" sheet.
/// [onLine]: "Ignore similar messages" kept to the message's line (L-8).
typedef NotMoneyChoice = ({bool all, bool keepBalance, bool onLine});

/// Opens the "Not a transaction" sheet for [item]; null when it is closed without
/// a choice.
Future<NotMoneyChoice?> showNotMoneySheet(
  BuildContext context,
  ReviewItemInfo item,
) => showAppSheet<NotMoneyChoice>(
  context: context,
  builder: (_) => NotMoneySheet(item: item),
);

class NotMoneySheet extends ConsumerStatefulWidget {
  const NotMoneySheet({required this.item, super.key});

  final ReviewItemInfo item;

  @override
  ConsumerState<NotMoneySheet> createState() => _NotMoneySheetState();
}

class _NotMoneySheetState extends ConsumerState<NotMoneySheet> {
  var _all = false;
  var _keep = false;
  var _onLine = false;

  @override
  Widget build(BuildContext context) {
    final offer = ref.watch(notMoneyOfferProvider(widget.item)).value;
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final line = offer?.line;
    final onLine = _onLine && line != null && (offer?.likeOnLine ?? 0) > 0;
    final like = onLine ? offer!.likeOnLine : offer?.like ?? 0;
    final all = _all && like > 0;
    final keep = _keep && (offer?.keepBalance ?? false);
    return SheetBody(
      title: NotMoneyText.title,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text.rich(
              TextSpan(
                style: theme.textTheme.bodyMedium,
                children: [
                  for (final (text, field) in MessagePattern.marked(
                    widget.item.body ?? '',
                  ))
                    TextSpan(
                      text: text,
                      style: field == null
                          ? null
                          : TextStyle(
                              color: colors.markBlue,
                              backgroundColor: colors.markBlue.withValues(
                                alpha: 0.12,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                    ),
                ],
              ),
              key: const Key('not-money-message'),
            ),
          ),
        ),
        const SizedBox(height: 12),
        RadioGroup<bool>(
          groupValue: all,
          onChanged: (value) => setState(() => _all = value ?? false),
          child: Column(
            children: [
              const RadioListTile<bool>(
                key: Key('not-money-one'),
                value: false,
                contentPadding: EdgeInsets.zero,
                title: Text(NotMoneyText.one),
              ),
              RadioListTile<bool>(
                key: const Key('not-money-all'),
                value: true,
                enabled: like > 0,
                contentPadding: EdgeInsets.zero,
                title: const Text(NotMoneyText.all),
                subtitle: offer == null
                    ? null
                    : Text(
                        like > 0
                            ? NotMoneyText.like(like)
                            : NotMoneyText.refused(
                                offer.refusal ?? RuleRefusal.movesMoney,
                              ),
                      ),
              ),
            ],
          ),
        ),
        if (line != null && all)
          CheckboxListTile(
            key: const Key('not-money-line'),
            value: onLine,
            contentPadding: const EdgeInsets.only(left: 32),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(NotMoneyText.onlyOn(line)),
            subtitle: switch (offer?.refusalOnLine) {
              final reason? => Text(NotMoneyText.refused(reason)),
              null => null,
            },
            enabled: offer?.refusalOnLine == null,
            onChanged: (on) => setState(() => _onLine = on ?? false),
          ),
        if (offer?.keepBalance ?? false)
          CheckboxListTile(
            key: const Key('not-money-keep'),
            value: keep,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(NotMoneyText.keep),
            subtitle: const Text(NotMoneyText.keepNote),
            onChanged: (on) => setState(() => _keep = on ?? false),
          ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('not-money-set-aside'),
          onPressed: offer == null
              ? null
              : () => Navigator.of(context).pop<NotMoneyChoice>((
                  all: all,
                  keepBalance: keep,
                  onLine: all && onLine,
                )),
          child: Text(
            all ? NotMoneyText.setAsideN(like) : NotMoneyText.setAside,
          ),
        ),
      ],
    );
  }
}
