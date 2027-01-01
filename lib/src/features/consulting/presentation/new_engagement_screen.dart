import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../tax/application/tax_providers.dart';
import '../application/client_providers.dart';
import '../application/timesheet_providers.dart' show consultingClientsProvider;

/// What mockup 20 says.
abstract final class NewEngagementText {
  static const title = 'Create engagement';
  static const step1 = 'Step 1 of 2 · Client and terms';
  static const step2 = 'Step 2 of 2 · Rate and retainer';
  static const client = 'Client';
  static const name = 'Engagement name';
  static const currency = 'Currency';
  static const quote = 'Quote or budget';
  static const due = 'Payment due (days)';
  static const dueHint = 'Days after the invoice is issued';
  static const withholds = 'Client withholds tax';
  static const no = 'No';
  static String yes(String rate) => 'Yes, $rate% (verify with KRA)';
  static const retention = 'Retention %';
  static const retentionHint = 'Held back from each invoice; empty for none';
  static const shared =
      'The client record is shared: this engagement is added to it, '
      'nothing is copied.';
  static const next = 'Next: rate and retainer';
  static const basis = 'Billing basis';
  static String rate(BillingBasis b) => switch (b) {
    BillingBasis.day => 'Day rate',
    BillingBasis.hour => 'Hourly rate',
    BillingBasis.retainer => 'Retainer a month',
    BillingBasis.fixed => 'Fixed fee',
  };
  static const hours = 'Hours in a day';
  static String halfDay(int h) =>
      '${h.isEven ? '${h ~/ 2}' : '${h / 2}'} h = 0.5 day';
  static const rateFrom = 'Rate from';
  static const projects = 'Projects';
  static const projectName = 'Project name';
  static const projectRate = 'Own rate (optional)';
  static const engagementRate = 'Empty: the engagement rate';
  static const addProject = 'Add project';
  static String removeProject(int n) => 'Remove project $n';
  static const retainer = 'Monthly retainer';
  static const retainerHint =
      'Drafts 3 days before each month; you press Issue';
  static const amount = 'Amount a month';
  static const firstMonth = 'First month';
  static const months = 'Months (1 to 36)';
  static const preview = 'Schedule preview';
  static const yours =
      'Rates are yours to set. Changing a rate later starts a new rate from '
      'its date; issued invoices keep theirs.';
  static const create = 'Create engagement';
  static const back = 'Back';
  static const needName = 'Enter a name';
  static const needAmount = 'Enter an amount more than 0';
  static const needClient = 'Choose a client';
  static const needMonths = 'Enter 1 to 36';
  static const needDays = 'Enter days, 0 or more';
}

const _currencies = ['KES', 'EUR', 'USD', 'GBP'];

/// "Create engagement" (mockup 20): client and terms, then the billing basis,
/// rate and an optional monthly retainer. Uses the engagement, billing
/// rate and retainer schedule the app already keeps.
class NewEngagementScreen extends ConsumerStatefulWidget {
  const NewEngagementScreen({this.clientId, super.key});

  final int? clientId;

  @override
  ConsumerState<NewEngagementScreen> createState() =>
      _NewEngagementScreenState();
}

class _NewEngagementScreenState extends ConsumerState<NewEngagementScreen> {
  final _form1 = GlobalKey<FormState>();
  final _form2 = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _quote = TextEditingController();
  final _due = TextEditingController(text: '15');
  final _retention = TextEditingController();
  final _rate = TextEditingController();
  final _hours = TextEditingController(text: '8');
  final _retainerAmount = TextEditingController();
  final _months = TextEditingController(text: '6');
  late int? _clientId = widget.clientId;
  String _currency = 'KES';

  /// Taken from the client once, until the person picks one.
  bool _currencySet = false;
  bool _withholds = false;
  int _step = 1;
  BillingBasis _basis = BillingBasis.day;
  bool _retainerOn = false;
  CalendarDate? _rateFrom;
  YearMonth? _first;
  bool _saving = false;

  /// Projects (schema 87): a name and an optional own rate each.
  final _projects = <(TextEditingController, TextEditingController)>[];

  @override
  void dispose() {
    for (final (n, r) in _projects) {
      n.dispose();
      r.dispose();
    }
    for (final c in [
      _name,
      _quote,
      _due,
      _retention,
      _rate,
      _hours,
      _retainerAmount,
      _months,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _hasRetainer => _retainerOn || _basis == BillingBasis.retainer;

  int? _amount(TextEditingController c) =>
      AmountField.amountFrom(c.text, currency: _currency);

  Future<void> _create(CalendarDate today, int whtRate) async {
    if (!_form2.currentState!.validate()) return;
    setState(() => _saving = true);
    final retainerMinor = _basis == BillingBasis.retainer
        ? _amount(_rate)!
        : _amount(_retainerAmount);
    final hours = int.tryParse(_hours.text.trim()) ?? 8;
    final retentionPct = double.tryParse(_retention.text.trim());
    final id = await createEngagement(
      ref,
      clientId: _clientId!,
      name: _name.text,
      currency: _currency,
      quoteMinor: _amount(_quote) ?? 0,
      dueDays: int.parse(_due.text.trim()),
      basis: _basis,
      rateMinor: _amount(_rate)!,
      rateFrom: _rateFrom ?? today,
      withholdingRate: _withholds ? whtRate : null,
      retention: retentionPct == null || retentionPct <= 0
          ? null
          : (retentionPct * 100).round(),
      minutesPerDay: hours * 60,
      retainer: _hasRetainer && retainerMinor != null
          ? (
              from: _first ?? today.yearMonth.next,
              months: int.parse(_months.text.trim()),
              amountMinor: retainerMinor,
            )
          : null,
      projects: _basis == BillingBasis.day || _basis == BillingBasis.hour
          ? [
              for (final (n, r) in _projects)
                if (n.text.trim().isNotEmpty)
                  (name: n.text.trim(), rateMinor: _projectRate(r)),
            ]
          : const [],
    );
    if (!mounted) return;
    context.pushReplacement(AppRoutes.consultingEngagement(id));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final clients = ref.watch(consultingClientsProvider).value ?? const [];
    if (!_currencySet) {
      final cur = clients.where((c) => c.id == _clientId).firstOrNull?.currency;
      if (cur != null && _currencies.contains(cur)) {
        _currency = cur;
        _currencySet = true;
      }
    }
    final whtRate = ref.watch(taxPackProvider).value?.withholdingRate ?? 500;
    final muted = TextStyle(color: colors.textMuted);
    final note = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: colors.textMuted);
    return Scaffold(
      appBar: AppBar(title: const Text(NewEngagementText.title)),
      // Ledger lines run to the screen's edges, so the list has no side
      // padding; fields and lines keep the gutter themselves.
      body: ListView(
        key: const Key('new-engagement-list'),
        padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
        children: [
          LedgerPadded(
            top: 8,
            bottom: 16,
            Text(
              _step == 1 ? NewEngagementText.step1 : NewEngagementText.step2,
              style: muted,
            ),
          ),
          if (_step == 1)
            Form(
              key: _form1,
              child: LedgerPadded(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      key: const Key('engagement-client'),
                      initialValue: _clientId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: NewEngagementText.client,
                      ),
                      items: [
                        for (final c in clients)
                          DropdownMenuItem(value: c.id, child: Text(c.name)),
                      ],
                      validator: (v) =>
                          v == null ? NewEngagementText.needClient : null,
                      onChanged: (v) => setState(() {
                        _clientId = v;
                        final c = clients.where((c) => c.id == v).firstOrNull;
                        if (c?.currency case final cur?
                            when _currencies.contains(cur)) {
                          _currency = cur;
                          _currencySet = true;
                        }
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('engagement-name'),
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: NewEngagementText.name,
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? NewEngagementText.needName
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: Key('engagement-currency-$_currency'),
                      initialValue: _currency,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: NewEngagementText.currency,
                      ),
                      items: [
                        for (final c in _currencies)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) => setState(() {
                        _currency = v!;
                        _currencySet = true;
                      }),
                    ),
                    const SizedBox(height: 12),
                    AmountField(
                      key: const Key('engagement-quote'),
                      controller: _quote,
                      label: NewEngagementText.quote,
                      currency: _currency,
                      allowZero: true,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('engagement-due'),
                      controller: _due,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: NewEngagementText.due,
                        helperText: NewEngagementText.dueHint,
                      ),
                      validator: (v) => int.tryParse((v ?? '').trim()) == null
                          ? NewEngagementText.needDays
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<bool>(
                      key: const Key('engagement-withholds'),
                      initialValue: _withholds,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: NewEngagementText.withholds,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: false,
                          child: Text(NewEngagementText.no),
                        ),
                        DropdownMenuItem(
                          value: true,
                          child: Text(
                            NewEngagementText.yes(
                              (whtRate / 100).toStringAsFixed(0),
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _withholds = v!),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('engagement-retention'),
                      controller: _retention,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: NewEngagementText.retention,
                        helperText: NewEngagementText.retentionHint,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(NewEngagementText.shared, style: note),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('engagement-next'),
                      onPressed: () {
                        if (_form1.currentState!.validate()) {
                          setState(() => _step = 2);
                        }
                      },
                      child: const Text(NewEngagementText.next),
                    ),
                  ],
                ),
              ),
            )
          else
            Form(
              key: _form2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LedgerSection(NewEngagementText.basis),
                  LedgerPadded(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final b in BillingBasis.values)
                              ChoiceChip(
                                key: Key('engagement-basis-${b.name}'),
                                label: Text(b.label),
                                selected: _basis == b,
                                onSelected: (_) => setState(() => _basis = b),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AmountField(
                          key: const Key('engagement-rate'),
                          controller: _rate,
                          label: NewEngagementText.rate(_basis),
                          currency: _currency,
                          requireAmount: true,
                          onChanged: (_) => setState(() {}),
                        ),
                        if (_basis == BillingBasis.day ||
                            _basis == BillingBasis.hour) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('engagement-hours'),
                            controller: _hours,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              labelText: NewEngagementText.hours,
                              helperText: NewEngagementText.halfDay(
                                int.tryParse(_hours.text) ?? 8,
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                            validator: (v) {
                              final h = int.tryParse((v ?? '').trim());
                              return h == null || h < 1 || h > 24
                                  ? NewEngagementText.needAmount
                                  : null;
                            },
                          ),
                        ],
                        const SizedBox(height: 12),
                        DateField(
                          key: const Key('engagement-rate-from'),
                          label: NewEngagementText.rateFrom,
                          value: _rateFrom ?? today,
                          firstDate: CalendarDate(2000, 1, 1),
                          lastDate: today.addDays(366),
                          onChanged: (d) => setState(() => _rateFrom = d),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  if (_basis == BillingBasis.day || _basis == BillingBasis.hour)
                    ..._projectFields(),
                  const SizedBox(height: 8),
                  const LedgerHair(),
                  if (_basis != BillingBasis.retainer)
                    SwitchListTile(
                      key: const Key('engagement-retainer-on'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: ledgerGutter,
                      ),
                      title: const Text(NewEngagementText.retainer),
                      subtitle: const Text(NewEngagementText.retainerHint),
                      value: _retainerOn,
                      onChanged: (v) => setState(() => _retainerOn = v),
                    )
                  else
                    const LedgerRow(
                      title: NewEngagementText.retainer,
                      subtitle: NewEngagementText.retainerHint,
                    ),
                  if (_hasRetainer) ..._retainerFields(today),
                  const LedgerNote(NewEngagementText.yours, top: 20),
                  LedgerPadded(
                    top: 8,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                          key: const Key('engagement-create'),
                          onPressed: _saving
                              ? null
                              : () => _create(today, whtRate),
                          child: const Text(NewEngagementText.create),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          key: const Key('engagement-back'),
                          onPressed: () => setState(() => _step = 1),
                          child: const Text(NewEngagementText.back),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// A project's own rate, or null for the engagement's (empty or 0).
  int? _projectRate(TextEditingController c) {
    final v = _amount(c);
    return v == null || v <= 0 ? null : v;
  }

  List<Widget> _projectFields() => [
    const LedgerSection(NewEngagementText.projects),
    LedgerPadded(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (n, r)) in _projects.indexed) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        key: Key('engagement-project-name-$i'),
                        controller: n,
                        decoration: const InputDecoration(
                          labelText: NewEngagementText.projectName,
                        ),
                      ),
                      const SizedBox(height: 8),
                      AmountField(
                        key: Key('engagement-project-rate-$i'),
                        controller: r,
                        label: NewEngagementText.projectRate,
                        hint: NewEngagementText.engagementRate,
                        currency: _currency,
                        allowZero: true,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('engagement-project-remove-$i'),
                  tooltip: NewEngagementText.removeProject(i + 1),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    final (a, b) = _projects.removeAt(i);
                    a.dispose();
                    b.dispose();
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('engagement-project-add'),
              onPressed: () => setState(
                () => _projects.add((
                  TextEditingController(),
                  TextEditingController(),
                )),
              ),
              icon: const Icon(Icons.add),
              label: const Text(NewEngagementText.addProject),
            ),
          ),
        ],
      ),
    ),
  ];

  List<Widget> _retainerFields(CalendarDate today) {
    final first = _first ?? today.yearMonth.next;
    final months = int.tryParse(_months.text.trim()) ?? 0;
    final amount = _basis == BillingBasis.retainer
        ? _amount(_rate)
        : _amount(_retainerAmount);
    final shown = months.clamp(0, 36);
    return [
      LedgerPadded(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_basis != BillingBasis.retainer) ...[
              const SizedBox(height: 8),
              AmountField(
                key: const Key('engagement-retainer-amount'),
                controller: _retainerAmount,
                label: NewEngagementText.amount,
                currency: _currency,
                requireAmount: true,
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<YearMonth>(
              key: const Key('engagement-first-month'),
              initialValue: first,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: NewEngagementText.firstMonth,
              ),
              items: [
                for (var i = 0; i < 13; i++)
                  DropdownMenuItem(
                    value: today.yearMonth.addMonths(i),
                    child: Text(monthLabel(today.yearMonth.addMonths(i))),
                  ),
              ],
              onChanged: (v) => setState(() => _first = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('engagement-months'),
              controller: _months,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: NewEngagementText.months,
                helperText: shown < 1
                    ? null
                    : 'to ${monthLabel(first.addMonths(shown - 1))}',
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n < 1 || n > 36
                    ? NewEngagementText.needMonths
                    : null;
              },
            ),
          ],
        ),
      ),
      if (amount != null && amount > 0 && shown > 0) ...[
        const LedgerSection(NewEngagementText.preview),
        Column(
          key: const Key('engagement-preview'),
          children: ledgerLines([
            for (final i in [0, 1, if (shown > 2) shown - 1])
              if (i < shown)
                LedgerRow(
                  title:
                      '${i == shown - 1 && shown > 2 ? '… ' : ''}'
                      '${monthLabel(first.addMonths(i))}',
                  value: moneyText(amount, _currency),
                ),
          ]),
        ),
      ],
    ];
  }
}
