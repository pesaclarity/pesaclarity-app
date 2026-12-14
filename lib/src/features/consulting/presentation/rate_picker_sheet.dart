import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/consulting/billing/fx_choice.dart';
import '../../../domain/money/amount_checks.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/rate_providers.dart';

/// What the person picked in [RatePickerSheet].
typedef PickedRate = ({RateChoice rate, bool saveForClient});

/// The part of an invoice a rate is for.
enum RatePart {
  fees('professional fees', 'fees'),
  expenses('expense reimbursements', 'expenses');

  const RatePart(this.title, this.short);
  final String title;
  final String short;
}

/// Opens the rate picker for [invoice]'s [part] (mockup 18 B).
Future<PickedRate?> showRatePicker(
  BuildContext context, {
  required InvoiceRatesView invoice,
  required RatePart part,
  RateChoice? current,
}) => showAppSheet<PickedRate>(
  context: context,
  builder: (_) =>
      RatePickerSheet(invoice: invoice, part: part, current: current),
);

enum _Pick { client, engagement, lastUsed, online, manual }

/// Choose a rate: the client's agreed rate, the engagement's, the last
/// used, or one typed in either direction. All of these work offline; an
/// online rate is fetched only on "Check an online rate" and applied only
/// on "Use".
class RatePickerSheet extends ConsumerStatefulWidget {
  const RatePickerSheet({
    required this.invoice,
    required this.part,
    this.current,
    super.key,
  });

  final InvoiceRatesView invoice;
  final RatePart part;
  final RateChoice? current;

  @override
  ConsumerState<RatePickerSheet> createState() => _RatePickerSheetState();
}

class _RatePickerSheetState extends ConsumerState<RatePickerSheet> {
  _Pick? _pick;
  bool _inverse = false;
  bool _save = false;
  final _text = TextEditingController();
  String? _error;

  /// Null until asked; then the fetched rate, or offline.
  RateChoice? _online;
  bool _asked = false;
  bool _checking = false;

  String get _from => widget.invoice.currency;
  String get _to => widget.invoice.reference!;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  RateChoice? _typed(CalendarDate today) {
    if (_text.text.trim().isEmpty) return null;
    try {
      return RateChoice.entered(
        from: _from,
        to: _to,
        text: _text.text,
        inverse: _inverse,
        effectiveFrom: today,
      );
    } on InvalidAmountError {
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  String? _check(String text) {
    if (text.trim().isEmpty) return null;
    try {
      parseRateMicros(text);
      return null;
    } on InvalidAmountError {
      return 'Rate must be more than 0';
    } on FormatException {
      return 'Enter a number, like 147.34';
    } on ArgumentError {
      return 'Rate must be more than 0';
    }
  }

  Future<void> _checkOnline() async {
    setState(() => _checking = true);
    RateChoice? rate;
    try {
      rate = await ref
          .read(invoiceRatesActionsProvider)
          .checkOnline(_from, _to);
    } on Object {
      // Offline or the service failed: same as no rate; enter one instead.
      rate = null;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _asked = true;
      _online = rate;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final options = ref.watch(rateOptionsProvider(widget.invoice.id)).value;
    final pick =
        _pick ??
        switch (options?.suggested?.source) {
          RateSource.engagement => _Pick.engagement,
          RateSource.client => _Pick.client,
          RateSource.previous => _Pick.lastUsed,
          _ => _Pick.manual,
        };
    final chosen = switch (pick) {
      _Pick.client => options?.client,
      _Pick.engagement => options?.engagement,
      _Pick.lastUsed => options?.lastUsed,
      _Pick.online => _online,
      _Pick.manual => _typed(today),
    };
    final amount = widget.part == RatePart.fees
        ? widget.invoice.feesMinor
        : widget.invoice.costsMinor;
    String money(int minor, String code) =>
        formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);
    String preview(RateChoice r) =>
        '${money(amount, _from)} = '
        '${money(convertMinor(amount, _from, _to, r.rateMicros), _to)}';
    final canSave =
        widget.invoice.clientId != null &&
        (pick == _Pick.manual || pick == _Pick.online);

    Widget option(
      _Pick value,
      String title,
      RateChoice? rate, {
      required String none,
      String? detail,
    }) => RadioListTile<_Pick>(
      key: Key('rate-option-${value.name}'),
      value: value,
      enabled: rate != null,
      contentPadding: EdgeInsets.zero,
      title: Row(
        children: [
          Expanded(child: Text(title)),
          Text(
            rate == null ? '—' : formatRateMicros(rate.rateMicros),
            style: theme.textTheme.titleMedium,
          ),
        ],
      ),
      subtitle: Text(rate == null ? none : detail ?? ''),
    );

    return SheetBody(
      title: 'Rate for ${widget.part.title}',
      subtitle:
          '${widget.invoice.isDraft ? 'Draft' : widget.invoice.number} · '
          '$_from → $_to',
      children: [
        Text('Choose a rate', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        RadioGroup<_Pick>(
          groupValue: pick,
          onChanged: (v) => setState(() => _pick = v),
          child: Column(
            children: [
              option(
                _Pick.client,
                'Client agreed rate',
                options?.client,
                none: 'None set',
                detail: options?.client == null
                    ? null
                    : '${widget.invoice.clientName} · from '
                          '${shortDate(options!.client!.effectiveFrom)}',
              ),
              option(
                _Pick.engagement,
                'Engagement rate',
                options?.engagement,
                none: 'None set',
                detail: options?.engagement == null
                    ? null
                    : 'from ${shortDate(options!.engagement!.effectiveFrom)}',
              ),
              option(
                _Pick.lastUsed,
                'Last used',
                options?.lastUsed,
                none: 'None yet',
                detail: options?.lastUsed == null
                    ? null
                    : shortDate(options!.lastUsed!.effectiveFrom),
              ),
              if (_online != null)
                option(
                  _Pick.online,
                  'Online rate',
                  _online,
                  none: '',
                  detail: 'A suggestion, fetched just now',
                ),
              const RadioListTile<_Pick>(
                key: Key('rate-option-manual'),
                value: _Pick.manual,
                contentPadding: EdgeInsets.zero,
                title: Text('Enter a rate'),
                subtitle: Text('Your own rate'),
              ),
            ],
          ),
        ),
        if (pick == _Pick.manual) ...[
          const SizedBox(height: 8),
          Text('Direction', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final inverse in [false, true])
                ChoiceChip(
                  key: Key('rate-direction-${inverse ? 'in' : 'out'}'),
                  label: Text(inverse ? '$_to → $_from' : '$_from → $_to'),
                  selected: _inverse == inverse,
                  onSelected: (_) => setState(() => _inverse = inverse),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('rate-field'),
            controller: _text,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _inverse ? '1 $_to =' : '1 $_from =',
              suffixText: _inverse ? _from : _to,
              errorText: _error,
            ),
            onChanged: (t) => setState(() => _error = _check(t)),
          ),
        ],
        if (chosen != null) ...[
          const SizedBox(height: 12),
          Text(
            'Preview: ${preview(chosen)}',
            key: const Key('rate-preview'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 16),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(Layout.panelRadius),
          ),
          child: ListTile(
            key: const Key('rate-online'),
            title: const Text('Check an online rate'),
            subtitle: Text(
              _checking
                  ? 'Checking…'
                  : !_asked
                  ? 'Optional. Only fetched when you tap.'
                  : _online == null
                  ? 'Offline — enter a rate'
                  : '${formatRateMicros(_online!.rateMicros)} · suggestion',
            ),
            trailing: _online != null && pick != _Pick.online
                ? TextButton(
                    key: const Key('rate-online-use'),
                    onPressed: () => setState(() => _pick = _Pick.online),
                    child: const Text('Use'),
                  )
                : null,
            onTap: _checking ? null : _checkOnline,
          ),
        ),
        if (canSave) ...[
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('rate-save-client'),
            contentPadding: EdgeInsets.zero,
            value: _save,
            onChanged: (v) => setState(() => _save = v),
            title: Text(
              "Save as ${widget.invoice.clientName}'s agreed rate from "
              'today',
            ),
            subtitle: Text(
              "From ${shortDate(today)}. Issued invoices don't change.",
            ),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('rate-use'),
            onPressed: chosen == null
                ? null
                : () => Navigator.of(context).pop<PickedRate>((
                    rate: chosen,
                    saveForClient: canSave && _save,
                  )),
            child: Text(
              chosen == null
                  ? 'Choose a rate'
                  : 'Use ${formatRateMicros(chosen.rateMicros)} for '
                        '${widget.part.short}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}
