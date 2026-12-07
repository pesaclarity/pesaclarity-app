import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/form_fields.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/balances_providers.dart';
import '../application/bank_balance_actions.dart';
import 'balance_text.dart';
import 'balances_screen.dart' show AccountLetter;

/// "What's in these today?": a balance-today field for each bank in
/// [banks], whose messages never carried one, with Save and Skip for now.
/// Banks left empty stay unknown. Either button marks every bank shown as
/// asked, then calls [onDone].
class BanksToday extends ConsumerStatefulWidget {
  const BanksToday(this.banks, {required this.onDone, super.key});

  final List<AccountBalance> banks;
  final VoidCallback onDone;

  @override
  ConsumerState<BanksToday> createState() => _BanksTodayState();
}

class _BanksTodayState extends ConsumerState<BanksToday> {
  late final _fields = {
    for (final b in widget.banks) b.account.id: TextEditingController(),
  };
  var _saving = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _finish({required bool save}) async {
    setState(() => _saving = true);
    if (save) {
      for (final b in widget.banks) {
        final text = _fields[b.account.id]!.text;
        if (text.trim().isEmpty) continue;
        final stated = AmountField.amountFrom(
          text,
          currency: b.opening.currency,
        );
        if (stated != null) await setBalanceToday(ref, b, stated);
      }
    }
    await markBanksAsked(ref, widget.banks);
    if (mounted) setState(() => _saving = false);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Column(
            children: [
              for (final (i, b) in widget.banks.indexed) ...[
                if (i > 0) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(Layout.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          AccountLetter(b.account.name),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.account.name,
                                  style: theme.textTheme.titleMedium,
                                ),
                                Text(
                                  BalanceText.found(b.entryCount),
                                  style: theme.textTheme.bodySmall!.copyWith(
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      AmountField(
                        key: Key('bank-today-${b.account.id}'),
                        controller: _fields[b.account.id]!,
                        label: BalanceText.balanceToday,
                        currency: b.opening.currency,
                        allowZero: true,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('banks-today-save'),
          onPressed: _saving ? null : () => _finish(save: true),
          child: const Text(BalanceText.save),
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('banks-today-skip'),
          onPressed: _saving ? null : () => _finish(save: false),
          child: const Text(BalanceText.skipForNow),
        ),
      ],
    );
  }
}
