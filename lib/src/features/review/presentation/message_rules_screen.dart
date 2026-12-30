import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/reader/message_pattern.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../accounts/application/institution_catalogue.dart';
import '../application/review_providers.dart';

/// What the message rules screens say (Phase 1, screen 2; mockup approved
/// as D-14).
abstract final class RuleText {
  static const title = 'Message rules';
  static const tile = 'Message rules';
  static const tileNote = 'Messages set aside for you';
  static const none = 'No rules yet. "Ignore all like this" makes one.';
  static const onPhone = 'Rules stay on the phone.';
  static const appliesTo = 'Applies to';
  static const pattern = 'Pattern';
  static const remembered = 'A format remembered before. No text was kept.';
  static const turnOff = 'Turn off';
  static const turnOn = 'Turn on';
  static const undo = 'Undo this rule';

  static String messages(int n) => n == 1 ? '1 message' : '$n messages';

  /// "M-Pesa balance enquiry".
  static String name(String institution, RuleKind kind) =>
      '$institution ${kind.label}';

  /// "Keeps the balance · 53 messages".
  static String detail(MessageRule rule) => [
    if (!rule.enabled)
      'Off'
    else if (rule.keepsBalance)
      'Keeps the balance'
    else
      'Set aside',
    messages(rule.matchCount),
  ].join(' · ');

  static String allOf(String institution) => 'All $institution messages';

  /// A rule kept to one line (L-8): "M-Pesa messages on Line 0712".
  static String onLine(String institution, String line) =>
      '$institution messages on $line';

  static String offNote(int n) =>
      'Off: new messages like this go to Messages to check. '
      'The ${messages(n)} already set aside stay set aside.';

  static String undoNote(int n) =>
      'Undo puts its ${messages(n)} back in Messages to check.';

  static String undone(int n) =>
      'Undone. ${n == 1 ? '1 message is' : '$n messages are'} back in '
      'Messages to check.';
}

String _institutionName(WidgetRef ref, String id) {
  for (final i in ref.watch(institutionCatalogueProvider)) {
    if (i.id == id) return i.name;
  }
  return id;
}

/// Profile › Sorting › Message rules: each rule, what it does and how many
/// messages it matched.
class MessageRulesScreen extends ConsumerWidget {
  const MessageRulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(messageRulesProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text(RuleText.title)),
      body: LedgerPageList(
        children: [
          if (rules.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
              child: EmptyNote(RuleText.none),
            ),
          ...ledgerGroup([
            for (final rule in rules)
              LedgerRow(
                key: Key('rule-${rule.id}'),
                title: RuleText.name(
                  _institutionName(ref, rule.institutionId),
                  rule.kind,
                ),
                subtitle: RuleText.detail(rule),
                onTap: () => context.push(AppRoutes.messageRule(rule.id)),
              ),
          ]),
          const LedgerNote(RuleText.onPhone),
        ],
      ),
    );
  }
}

/// One message rule: what it applies to, its pattern, and turning it off
/// or undoing it.
class MessageRuleScreen extends ConsumerStatefulWidget {
  const MessageRuleScreen({required this.id, super.key});

  final int id;

  @override
  ConsumerState<MessageRuleScreen> createState() => _MessageRuleScreenState();
}

class _MessageRuleScreenState extends ConsumerState<MessageRuleScreen> {
  var _busy = false;

  Future<void> _undo() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final back = await ref.read(reviewControllerProvider).undoRule(widget.id);
    messenger.showSnackBar(SnackBar(content: Text(RuleText.undone(back))));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(messageRulesProvider).value;
    final rule = rules?.where((r) => r.id == widget.id).firstOrNull;
    if (rule == null) return Scaffold(appBar: AppBar());
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final institution = _institutionName(ref, rule.institutionId);
    final pattern = rule.pattern;
    return Scaffold(
      appBar: AppBar(title: Text(RuleText.name(institution, rule.kind))),
      body: LedgerPageList(
        children: [
          ...ledgerGroup(title: RuleText.appliesTo, [
            LedgerRow(
              key: const Key('rule-applies'),
              title: rule.line == null
                  ? RuleText.allOf(institution)
                  : RuleText.onLine(institution, rule.line!),
            ),
          ]),
          ...ledgerGroup(title: RuleText.pattern, [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ledgerGutter,
                vertical: 12,
              ),
              child: pattern == null
                  ? const Text(RuleText.remembered)
                  : Text.rich(
                      TextSpan(
                        style: theme.textTheme.bodyMedium,
                        children: [
                          for (final (text, field) in pattern.shown)
                            TextSpan(
                              text: text,
                              style: field == null
                                  ? null
                                  : TextStyle(
                                      color: colors.markBlue,
                                      backgroundColor: colors.markBlue
                                          .withValues(alpha: 0.12),
                                      fontWeight: FontWeight.w600,
                                    ),
                            ),
                        ],
                      ),
                      key: const Key('rule-pattern'),
                    ),
            ),
          ]),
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
                OutlinedButton(
                  key: const Key('rule-turn-off'),
                  onPressed: _busy
                      ? null
                      : () => ref
                            .read(reviewControllerProvider)
                            .turnOff(rule.id, on: !rule.enabled),
                  child: Text(
                    rule.enabled ? RuleText.turnOff : RuleText.turnOn,
                  ),
                ),
                if (!rule.enabled) ...[
                  const SizedBox(height: 8),
                  Text(
                    RuleText.offNote(rule.setAsideNow),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('rule-undo'),
                  onPressed: _busy ? null : _undo,
                  child: const Text(RuleText.undo),
                ),
                const SizedBox(height: 8),
                Text(
                  RuleText.undoNote(rule.setAsideNow),
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
