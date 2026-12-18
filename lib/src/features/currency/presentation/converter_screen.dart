import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/currency_data.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/ledger_page_kit.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/application/activity_providers.dart';
import '../application/currency_controller.dart';
import '../application/rates_settings.dart';
import 'base_currency_screen.dart';
import 'currency_picker.dart';

/// How much of [to] one [from] buys with [settings]' rates, own rates
/// first. Null when either has no rate.
double? crossRate(CurrencySettings settings, String from, String to) {
  final converter = settings.converter;
  final a = converter.rateFor(from);
  final b = converter.rateFor(to);
  return a == null || b == null ? null : b / a;
}

/// Profile › Base currency › Currency converter: any amount between any two
/// currencies, at the latest rates or the person's own.
class ConverterScreen extends ConsumerStatefulWidget {
  const ConverterScreen({super.key});

  @override
  ConsumerState<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends ConsumerState<ConverterScreen> {
  final _amount = TextEditingController(text: '100');
  String? _from;
  String? _to;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<String?> _pick(String selected) => Navigator.of(context).push(
    MaterialPageRoute<String>(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Choose a currency')),
        body: CurrencyPicker(
          selected: selected,
          onSelected: (code) => Navigator.of(context).pop(code),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final loaded = ref.watch(currencyControllerProvider);
    final settings = loaded.value;
    final accounts = ref.watch(activityAccountsProvider).value ?? const {};
    if (settings == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Currency converter')),
        body: loaded.hasError
            ? ErrorView(
                'Your currencies could not load.',
                onRetry: () => ref.invalidate(currencyControllerProvider),
              )
            : const LoadingView(),
      );
    }
    final base = settings.base;
    // The person's other currencies: their second currency, their
    // accounts', then their own rates'.
    final theirs = <String>{
      ?settings.secondary,
      for (final a in accounts.values) a.currency,
      ...settings.ownRates.keys,
    }..remove(base);
    final from = _from ?? base;
    final to = _to ?? (theirs.isNotEmpty ? theirs.first : _fallback(base));
    final amount = parseMoneyMinor(_amount.text, currency: from);
    final rate = crossRate(settings, from, to);
    String inCurrency(String code) {
      final r = crossRate(settings, from, code);
      if (amount == null || r == null) return '–';
      final minor =
          amount *
          r *
          _pow10(minorUnitDigits(code)) /
          _pow10(minorUnitDigits(from));
      return formatMoney(
        Money(minor.round(), currency: code),
        withCurrency: false,
        alwaysShowMinorUnits: true,
      );
    }

    final others = [
      for (final code in {base, ...theirs})
        if (code != from && code != to) code,
    ];
    final source = ref.watch(ratesSourceProvider);
    final configured = ref.watch(ratesConfiguredProvider);
    final fetched = settings.rates?.fetchedAt;
    final today = CalendarDate.local(ref.watch(clockProvider)());

    return Scaffold(
      appBar: AppBar(title: const Text('Currency converter')),
      // Ledger: the amount typed in, then the answer as the screen's one
      // big figure, then the other currencies as lines.
      body: LedgerListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ledgerGutter,
              12,
              ledgerGutter,
              0,
            ),
            child: Semantics(
              label: 'Amount in $from',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(child: LedgerCaps('Amount in $from')),
                  Row(
                    children: [
                      _CodeButton(
                        key: const Key('converter-from'),
                        code: from,
                        onPressed: () async {
                          final code = await _pick(from);
                          if (code != null) setState(() => _from = code);
                        },
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          key: const Key('converter-amount'),
                          controller: _amount,
                          textAlign: TextAlign.end,
                          style: AppTypography.amount(
                            size: _figureSize,
                            color: theme.colorScheme.onSurface,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[\d.,]'),
                            ),
                          ],
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              const Expanded(child: LedgerHair()),
              IconButton(
                key: const Key('converter-swap'),
                tooltip: 'Swap currencies',
                icon: const Icon(Icons.swap_vert),
                onPressed: () => setState(() {
                  _from = to;
                  _to = from;
                }),
              ),
              const SizedBox(width: ledgerGutter - 8),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ledgerGutter,
              4,
              ledgerGutter,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LedgerCaps('In $to'),
                Row(
                  children: [
                    _CodeButton(
                      key: const Key('converter-to'),
                      code: to,
                      onPressed: () async {
                        final code = await _pick(to);
                        if (code != null) setState(() => _to = code);
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          inCurrency(to),
                          key: const Key('converter-result'),
                          style: AppTypography.amount(
                            size: _figureSize,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          LedgerNote(
            rate == null
                ? 'No rate between $from and $to yet. Set your own '
                      'rate, or refresh once you are online.'
                : '1 $from = ${formatRate(rate)} $to · '
                      '1 $to = ${formatRate(1 / rate)} $from',
          ),
          if (others.isNotEmpty && amount != null) ...[
            LedgerSection(
              '${formatMoney(Money(amount, currency: from))} in your other '
              'currencies',
            ),
            ...ledgerLines([
              for (final code in others)
                ListTile(
                  leading: Text(
                    code,
                    style: theme.textTheme.labelLarge!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  title: Text(currencyCatalogue[code]?.name ?? code),
                  subtitle: Text(
                    crossRate(settings, from, code) == null
                        ? 'No rate yet'
                        : '1 $from = '
                              '${formatRate(crossRate(settings, from, code)!)} $code'
                              '${settings.ownRates.containsKey(code) ? ' · your rate' : ''}',
                  ),
                  trailing: Text(
                    inCurrency(code),
                    style: AppTypography.rowAmount(theme.colorScheme.onSurface),
                  ),
                ),
            ]),
          ],
          LedgerChips(
            children: [
              LedgerChip(
                icon: Icons.edit_outlined,
                label: 'Set my own rate',
                onPressed: () => showOwnRateDialog(context, settings),
              ),
              if (configured)
                LedgerChip(
                  icon: Icons.refresh,
                  label: 'Refresh rates',
                  onPressed: () => ref
                      .read(currencyControllerProvider.notifier)
                      .refreshRates(force: true),
                ),
            ],
          ),
          LedgerNote(
            !configured
                ? 'Only the rates you set.'
                : fetched == null
                ? 'Rates load once you are online.'
                : '${source == null ? 'Rates' : 'Rates by ${source.name}'}, '
                      'updated ${_when(CalendarDate.local(fetched), fetched, today)}. '
                      'With no connection, the converter uses the last rates.',
            key: const Key('converter-credit'),
            top: 12,
          ),
        ],
      ),
    );
  }

  static String _fallback(String base) => base == 'USD' ? 'EUR' : 'USD';

  static String _when(CalendarDate day, DateTime at, CalendarDate today) =>
      day == today ? 'today at ${formatTime(at)}' : shortDate(day);

  static double _pow10(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }
}

/// The size of the amount typed in and of the answer.
const _figureSize = 34.0;

class _CodeButton extends StatelessWidget {
  const _CodeButton({required this.code, required this.onPressed, super.key});

  final String code;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: currencyCatalogue[code]?.name ?? code,
          excludeSemantics: true,
          child: Text(code),
        ),
        const Icon(Icons.arrow_drop_down),
      ],
    ),
  );
}
