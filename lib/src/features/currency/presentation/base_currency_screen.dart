import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/currency_data.dart';
import '../../../core/money/exchange_rates.dart';
import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/currency_controller.dart';
import '../application/rates_settings.dart';
import 'currency_picker.dart';

/// `129.2`, `0.00774`: enough digits to read a rate either way round.
String formatRate(double rate) {
  final digits = rate >= 100
      ? 2
      : rate >= 1
      ? 3
      : 5;
  final text = rate.toStringAsFixed(digits);
  return text.contains('.')
      ? text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : text;
}

/// Profile › Base currency: the currency totals are counted in, today's
/// rates, and rates the person sets.
class BaseCurrencyScreen extends ConsumerWidget {
  const BaseCurrencyScreen({super.key});

  Future<void> _switch(
    BuildContext context,
    WidgetRef ref,
    CurrencySettings settings,
    String code,
  ) async {
    final rate = settings.converter.rateFor(code);
    if (rate == null) {
      showNote(
        context,
        'Add a rate for $code first: refresh the rates, or set your own.',
      );
      return;
    }
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        scrollable: true,
        title: Text('Count in $code?'),
        content: Text(
          'Your plan, goals, debts, loans and subscriptions move to $code at '
          '1 ${settings.base} = ${formatRate(rate)} $code. Each transaction '
          'keeps the currency it was paid in.',
        ),
        actions: [
          DialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          DialogAction(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Switch to $code'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(currencyControllerProvider.notifier).switchTo(code);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(currencyControllerProvider);
    final settings = loaded.value;
    final region = ref.watch(deviceRegionProvider);
    final configured = ref.watch(ratesConfiguredProvider);
    final today = CalendarDate.local(ref.watch(clockProvider)());

    return Scaffold(
      appBar: AppBar(title: const Text('Currency')),
      body: settings == null
          ? loaded.hasError
                ? ErrorView(
                    'Your currencies could not load.',
                    onRetry: () => ref.invalidate(currencyControllerProvider),
                  )
                : const LoadingView()
          // Ledger: the currencies as lines, then the rates and the
          // converter, then every currency to count in.
          : CurrencyPicker(
              ledger: true,
              selected: settings.base,
              suggested: currencyOfRegion(region),
              onSelected: (code) => _switch(context, ref, settings, code),
              subtitleOf: (code) {
                if (code == settings.base) return null;
                final rate = settings.converter.rateFor(code);
                if (rate == null) return null;
                final own = settings.ownRates.containsKey(code);
                return '1 ${settings.base} = ${formatRate(rate)} $code'
                    '${own ? ' · your rate' : ''}';
              },
              header: [
                _RatesCard(
                  settings: settings,
                  configured: configured,
                  today: today,
                ),
                const SizedBox(height: 8),
              ],
            ),
    );
  }
}

class _RatesCard extends ConsumerStatefulWidget {
  const _RatesCard({
    required this.settings,
    required this.configured,
    required this.today,
  });

  final CurrencySettings settings;
  final bool configured;
  final CalendarDate today;

  @override
  ConsumerState<_RatesCard> createState() => _RatesCardState();
}

class _RatesCardState extends ConsumerState<_RatesCard> {
  var _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final fresh = await ref
        .read(currencyControllerProvider.notifier)
        .refreshRates(force: true);
    if (!mounted) return;
    setState(() => _refreshing = false);
    if (!fresh) {
      showNote(context, 'Rates update once you are online. Try again soon.');
    }
  }

  Future<void> _pickSecond() async {
    final settings = widget.settings;
    final picked = await pickSecondCurrency(
      context,
      selected: settings.secondary,
      main: settings.base,
    );
    if (picked == null) return;
    try {
      await ref
          .read(currencyControllerProvider.notifier)
          .setSecondary(picked.code);
    } on Object {
      if (mounted) {
        showNote(
          context,
          'Your second currency could not be saved. Try again.',
          problem: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final settings = widget.settings;
    final source = ref.watch(ratesSourceProvider);
    final rates = settings.rates;
    final fetched = rates == null ? null : CalendarDate.local(rates.fetchedAt);
    final status = !widget.configured
        ? 'Only the rates you set'
        : fetched == null
        ? 'Rates load once you are online'
        : fetched == widget.today
        ? 'Rates updated today'
        : 'Rates from ${shortDate(fetched)}';

    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerRow(
          icon: Icons.public,
          title: 'Base currency',
          subtitle:
              'Totals show in ${settings.base}. Each transaction keeps the '
              'currency it was paid in.',
          value: settings.base,
        ),
        const LedgerHair(indent: true),
        LedgerRow(
          key: const Key('second-currency'),
          icon: Icons.looks_two_outlined,
          title: 'Second currency',
          subtitle: 'Shown beside it on Home',
          value: settings.secondary ?? 'None',
          valueColor: colors.textMuted,
          onTap: _pickSecond,
        ),
        const LedgerHair(indent: true),
        if (widget.configured) ...[
          LedgerRow(
            key: const Key('rates-status'),
            icon: Icons.refresh,
            title: 'Refresh rates',
            subtitle: status,
            chevron: false,
            trailing: _refreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : null,
            onTap: _refreshing ? null : _refresh,
          ),
          const LedgerHair(indent: true),
        ],
        // Without fetched rates, the status goes with the own rate.
        KeyedSubtree(
          key: widget.configured ? null : const Key('rates-status'),
          child: LedgerRow(
            key: const Key('own-rate'),
            icon: Icons.edit_outlined,
            title: 'Set my own rate',
            subtitle: widget.configured ? null : status,
            chevron: false,
            onTap: () => showOwnRateDialog(context, settings),
          ),
        ),
        const LedgerHair(indent: true),
        LedgerRow(
          key: const Key('open-converter'),
          icon: Icons.calculate_outlined,
          title: 'Currency converter',
          onTap: () => context.push(AppRoutes.converter),
        ),
        if (widget.configured && source != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 70,
              end: ledgerGutter,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: source.link == null
                  ? Text(
                      'Rates by ${source.name}',
                      key: const Key('rates-credit'),
                      style: muted,
                    )
                  : Semantics(
                      link: true,
                      child: InkWell(
                        key: const Key('rates-credit'),
                        onTap: () => ref.read(linkOpenerProvider)(source.link!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Rates by ${source.name}',
                            style: muted.copyWith(
                              color: theme.colorScheme.onSurface,
                              decoration: TextDecoration.underline,
                              decorationColor: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}

/// Asks for a currency and how much of it one base unit buys; with
/// [currency], that currency is filled in.
Future<void> showOwnRateDialog(
  BuildContext context,
  CurrencySettings settings, {
  String? currency,
}) => showAdaptiveDialog<void>(
  context: context,
  builder: (context) => _OwnRateDialog(settings, currency: currency),
);

class _OwnRateDialog extends ConsumerStatefulWidget {
  const _OwnRateDialog(this.settings, {this.currency});

  final CurrencySettings settings;
  final String? currency;

  @override
  ConsumerState<_OwnRateDialog> createState() => _OwnRateDialogState();
}

class _OwnRateDialogState extends ConsumerState<_OwnRateDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.currency ?? '');
  final _rate = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    _rate.dispose();
    super.dispose();
  }

  String get _cleanCode => _code.text.trim().toUpperCase();

  Future<void> _save({bool clear = false}) async {
    if (!_formKey.currentState!.validate() && !clear) return;
    final controller = ref.read(currencyControllerProvider.notifier);
    await controller.setOwnRate(
      _cleanCode,
      clear ? null : double.parse(_rate.text.trim().replaceAll(',', '')),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.settings.base;
    final code = _cleanCode;
    final hasOwn = widget.settings.ownRates.containsKey(code);
    return AlertDialog(
      scrollable: true,
      title: const Text('Set my own rate'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LabeledField(
              label: 'Currency code',
              child: TextFormField(
                key: const Key('own-rate-code'),
                controller: _code,
                decoration: const InputDecoration(hintText: 'USD'),
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  final c = (v ?? '').trim().toUpperCase();
                  if (!currencyCatalogue.containsKey(c)) {
                    return 'Enter a code, such as USD.';
                  }
                  return c == base
                      ? 'Choose a currency other than $base.'
                      : null;
                },
              ),
            ),
            const SizedBox(height: 8),
            LabeledField(
              label: '1 $base buys how much ${code.isEmpty ? 'of it' : code}?',
              child: TextFormField(
                key: const Key('own-rate-value'),
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (v) {
                  final rate = double.tryParse(
                    (v ?? '').trim().replaceAll(',', ''),
                  );
                  return rate == null || rate <= 0
                      ? 'Enter a rate, such as 0.0077.'
                      : null;
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        DialogAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (hasOwn)
          DialogAction(
            onPressed: () => _save(clear: true),
            child: const Text('Use the fetched rate'),
          ),
        DialogAction(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
