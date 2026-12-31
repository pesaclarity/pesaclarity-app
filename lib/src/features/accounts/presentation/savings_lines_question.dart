import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/accounts/mpesa_lines.dart';
import '../../../domain/savings/savings_lines.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../savings/application/savings_providers.dart';
import '../../savings/presentation/savings_prompt_card.dart';
import '../../savings/presentation/savings_text.dart';
import '../application/mpesa_lines_providers.dart';

/// "Ziidi messages came from Line 1 and Line 2. Are they two accounts?"
/// (D-31), on My accounts: one savings account already holds two M-Pesa
/// lines' moves. "Keep two" gives each line its own account from now on;
/// "Same account" keeps them together and is remembered. Under it, what
/// each line's messages reported. Nothing is merged or split until then.
/// Nothing when there is no question.
class SavingsLinesQuestions extends ConsumerWidget {
  const SavingsLinesQuestions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final questions =
        ref.watch(savingsLineQuestionsProvider).value ??
        const <SavingsLineQuestion>[];
    if (questions.isEmpty) return const SizedBox.shrink();
    final lines = ref.watch(mpesaLinesProvider).value ?? MpesaLines.empty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final q in questions) _Question(question: q, lines: lines),
      ],
    );
  }
}

class _Question extends ConsumerStatefulWidget {
  const _Question({required this.question, required this.lines});

  final SavingsLineQuestion question;
  final MpesaLines lines;

  @override
  ConsumerState<_Question> createState() => _QuestionState();
}

class _QuestionState extends ConsumerState<_Question> {
  var _busy = false;

  String _label(String lineId) =>
      widget.lines.line(lineId)?.label ?? 'Line $lineId';

  Future<void> _answer({required bool together}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final product = widget.question.product;
    try {
      await ref
          .read(savingsActionsProvider)
          .answerLines(
            product.id,
            together: together,
            at: ref.read(clockProvider)(),
          );
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              together
                  ? SavingsText.linesTogether(product.name)
                  : SavingsText.linesApart(product.name),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final id = q.product.id;
    return Column(
      key: Key('savings-lines-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerPadded.tiles(
          AskCard(
            attached: false,
            icon: Icons.info_outline,
            title: SavingsText.linesTitle(q.product.name, [
              for (final l in q.lines) _label(l.lineId),
            ]),
            body: SavingsText.linesBody,
            primary: FilledButton(
              key: Key('savings-lines-$id-apart'),
              onPressed: _busy ? null : () => _answer(together: false),
              child: const Text(SavingsText.keepTwo),
            ),
            secondary: OutlinedButton(
              key: Key('savings-lines-$id-together'),
              onPressed: _busy ? null : () => _answer(together: true),
              child: const Text(SavingsText.sameAccount),
            ),
          ),
          top: 12,
        ),
        const LedgerSection(SavingsText.linesSection),
        ...ledgerLines([
          for (final l in q.lines)
            ListTile(
              key: Key('savings-lines-$id-${l.lineId}'),
              minTileHeight: 48,
              title: Text(SavingsText.onLine(q.product.name, _label(l.lineId))),
              subtitle: Text(switch (l.reportedMinor) {
                final minor? => SavingsText.reportedBalance(
                  shownMoney(
                    context,
                    minor,
                    currency: q.currency,
                    withCurrency: true,
                  ),
                ),
                null => SavingsText.noReportedBalance,
              }),
            ),
        ]),
        const LedgerNote(SavingsText.linesNote, top: 8),
      ],
    );
  }
}
