import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money_format.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/presentation/debts_screen.dart' show monthLabel;
import '../application/fuliza_still_owed.dart';

/// What the "Still owed?" question says (audit FZ-1).
abstract final class StillOwedText {
  static const row = 'Fuliza: still owed?';
  static String rowOn(String? line) =>
      line == null ? row : 'Fuliza on $line: still owed?';
  static String rowDetail(String amount, String? since) => since == null
      ? '$amount · no Fuliza message in 3 months'
      : '$amount · no Fuliza message since $since';
  static String rowDetailTyped(String amount) =>
      '$amount · a balance you set doesn’t show it paid';
  static String rowDetailUnread(String amount) =>
      '$amount · a Fuliza message wasn’t read';
  static const whyUnread =
      'A Fuliza message came that couldn’t be read. It may show this paid: '
      'see Messages to check.';
  static const whyTyped =
      'You set the M-Pesa balance above zero. Money in the wallet doesn’t '
      'show Fuliza paid.';
  static String title(String amount) => 'Do you still owe Fuliza $amount?';
  static String why(String? since) => since == null
      ? 'No Fuliza message in 3 months, and nothing shows it paid.'
      : 'No Fuliza message since $since, and nothing shows it paid.';
  static String owedAsOf(String? since) =>
      since == null ? 'Owed' : 'Owed, as of $since';
  static const repaidSince = 'Repayments seen since';
  static const stillCounted = 'Still counted';
  static const yes = 'Yes, still owed';
  static const findPayment = 'I paid it: find the payment';
  static const different = 'I owe a different amount';
  static const owedNow = 'Outstanding debt now';
  static const save = 'Save';
  static const differentEffect =
      'Kept as an item to explain. Owed counts the records until a message '
      'shows otherwise.';
  static const notNow = 'Not now';
  static const effect =
      'It counts until a repayment shows. Find the payment opens Activity '
      'from the last message: file it as a Fuliza repayment and this goes.';
}

String? _day(CalendarDate? d) =>
    d == null ? null : '${d.day} ${monthLabel(d.yearMonth).split(' ').first}';

/// "Fuliza: still owed?" in Things to sort, while the question is open.
class FulizaStillOwedCard extends ConsumerWidget {
  const FulizaStillOwedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // One question per M-Pesa line (FZ-1).
    final questions =
        ref.watch(fulizaStillOwedAllProvider).value ??
        const <FulizaStillOwed>[];
    if (questions.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final (i, q) in questions.indexed)
          Card(
            child: ListTile(
              key: i == 0
                  ? const Key('sort-fuliza-still-owed')
                  : Key('sort-fuliza-still-owed-${q.accountId}'),
              title: Text(StillOwedText.rowOn(q.accountName)),
              subtitle: Text(
                q.afterUnread
                    ? StillOwedText.rowDetailUnread(
                        shownMoney(context, q.owedMinor),
                      )
                    : q.afterTypedBalance
                    ? StillOwedText.rowDetailTyped(
                        shownMoney(context, q.owedMinor),
                      )
                    : StillOwedText.rowDetail(
                        shownMoney(context, q.owedMinor),
                        _day(q.lastSeen),
                      ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showAppSheet<void>(
                context: context,
                builder: (_) => FulizaStillOwedSheet(question: q),
              ),
            ),
          ),
      ],
    );
  }
}

class FulizaStillOwedSheet extends ConsumerStatefulWidget {
  const FulizaStillOwedSheet({required this.question, super.key});

  final FulizaStillOwed question;

  @override
  ConsumerState<FulizaStillOwedSheet> createState() =>
      _FulizaStillOwedSheetState();
}

class _FulizaStillOwedSheetState extends ConsumerState<FulizaStillOwedSheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  var _different = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final said = parseMoneyMinor(_amount.text) ?? 0;
    final navigator = Navigator.of(context);
    await reportFulizaOwed(
      ProviderScope.containerOf(context, listen: false),
      widget.question,
      said,
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final since = _day(q.lastSeen);
    final owed = shownMoney(context, q.owedMinor);
    final theme = Theme.of(context);
    final figure = AppTypography.rowAmount(theme.colorScheme.onSurface);
    Widget row(String label, String amount, {bool bold = false}) => ListTile(
      title: Text(
        label,
        style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
      trailing: Text(amount, style: figure),
    );
    return SheetBody(
      title: StillOwedText.title(owed),
      subtitle: q.afterUnread
          ? StillOwedText.whyUnread
          : q.afterTypedBalance
          ? StillOwedText.whyTyped
          : StillOwedText.why(since),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              row(StillOwedText.owedAsOf(since), owed),
              const Divider(height: 1),
              row(StillOwedText.repaidSince, shownMoney(context, 0)),
              const Divider(height: 1),
              row(StillOwedText.stillCounted, owed, bold: true),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('still-owed-yes'),
          onPressed: () async {
            final navigator = Navigator.of(context);
            await confirmFulizaStillOwed(
              ProviderScope.containerOf(context, listen: false),
              q,
            );
            navigator.pop();
          },
          child: const Text(StillOwedText.yes),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('still-owed-find'),
          onPressed: () {
            final router = GoRouter.of(context);
            Navigator.of(context).pop();
            router.go(AppRoutes.activityWith(ActivityFilter(from: q.lastSeen)));
          },
          child: const Text(StillOwedText.findPayment),
        ),
        if (_different)
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                AmountField(
                  key: const Key('still-owed-amount'),
                  controller: _amount,
                  label: StillOwedText.owedNow,
                  allowZero: true,
                  requireAmount: true,
                  autofocus: true,
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('still-owed-save'),
                  onPressed: _save,
                  child: const Text(StillOwedText.save),
                ),
                const SizedBox(height: 4),
                Text(
                  StillOwedText.differentEffect,
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: PesaColors.of(context).textMuted,
                  ),
                ),
              ],
            ),
          )
        else
          TextButton(
            key: const Key('still-owed-different'),
            onPressed: () => setState(() => _different = true),
            child: const Text(StillOwedText.different),
          ),
        TextButton(
          key: const Key('still-owed-not-now'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(StillOwedText.notNow),
        ),
        Text(
          StillOwedText.effect,
          style: theme.textTheme.bodySmall!.copyWith(
            color: PesaColors.of(context).textMuted,
          ),
        ),
      ],
    );
  }
}
