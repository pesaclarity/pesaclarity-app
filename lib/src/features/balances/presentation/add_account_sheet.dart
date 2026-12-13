import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/rate_text.dart';
import '../../../core/time/clock.dart';
import '../../../domain/enums.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../accounts/presentation/account_page.dart' show accountTypeChoice;
import '../../currency/application/currency_controller.dart';
import '../../currency/presentation/currency_picker.dart';
import '../../savings/application/account_rates_providers.dart';
import '../../savings/presentation/rate_fields.dart';
import '../application/balance_actions.dart';
import 'balance_text.dart';

/// The kinds of account a person adds by hand, in menu order.
const addableAccountTypes = [
  AccountType.cash,
  AccountType.bank,
  AccountType.mpesa,
  AccountType.moneyMarket,
  AccountType.fixedDeposit,
  AccountType.other,
];

/// Adds cash, or any account whose messages the app does not read.
Future<void> showAddAccountSheet(BuildContext context) => showAppSheet<void>(
  context: context,
  builder: (context) => const AddAccountSheet(),
);

class AddAccountSheet extends ConsumerStatefulWidget {
  const AddAccountSheet({super.key});

  @override
  ConsumerState<AddAccountSheet> createState() => _AddAccountSheetState();
}

class _AddAccountSheetState extends ConsumerState<AddAccountSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(text: 'Cash');
  final _balance = TextEditingController();
  final _bank = TextEditingController();
  final _rate = TextEditingController();
  var _type = AccountType.cash;
  late var _start = CalendarDate.local(ref.read(clockProvider)());
  var _termMonths = 6;
  var _paidMonthly = false;
  String? _currency;
  var _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    _bank.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _pickCurrency(String current) async {
    final picked = await showAppSheet<String>(
      context: context,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: CurrencyPicker(
          selected: current,
          onSelected: (code) => Navigator.pop(context, code),
        ),
      ),
    );
    if (picked != null) setState(() => _currency = picked);
  }

  Future<void> _save(String currency) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final fixed = _fixed;
    final name = fixed
        ? RateText.fixedName(_bank.text.trim())
        : _name.text.trim();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final now = ref.read(clockProvider)();
    final id = await ref
        .read(balanceEditsProvider)
        .addAccount(
          name: name,
          type: _type,
          currency: currency,
          balanceMinor:
              AmountField.amountFrom(_balance.text, currency: currency) ?? 0,
          // A fixed deposit holds its amount from the day it started.
          at: fixed && _start.startInstant.isBefore(now)
              ? _start.startInstant
              : now,
        );
    if (fixed) {
      await ref
          .read(accountRateActionsProvider)
          .setFixedDeposit(
            id,
            basisPoints: rateFrom(_rate.text) ?? 0,
            start: _start,
            termMonths: _termMonths,
            paidMonthly: _paidMonthly,
            at: now,
          );
    }
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(BalanceText.accountAdded(name))));
  }

  bool get _fixed => _type == AccountType.fixedDeposit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    final String currency = _currency ?? ref.watch(baseCurrencyProvider);
    final fixed = _fixed;
    return Form(
      key: _form,
      child: SheetBody(
        title: fixed ? BalanceText.typeLabel(_type) : BalanceText.addAccount,
        subtitle: fixed ? null : BalanceText.addAccountIntro,
        children: [
          if (fixed)
            LabeledField(
              label: RateText.bank,
              child: TextFormField(
                key: const Key('add-account-bank'),
                controller: _bank,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: RateText.bankHint),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? RateText.needBank : null,
              ),
            )
          else
            LabeledField(
              label: BalanceText.accountName,
              child: TextFormField(
                key: const Key('add-account-name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                validator: (text) => (text ?? '').trim().isEmpty
                    ? 'Give it a name, such as Cash.'
                    : null,
              ),
            ),
          const SizedBox(height: Layout.cardGap),
          Text(BalanceText.accountType, style: muted),
          const SizedBox(height: 4),
          ChoiceMenu<AccountType>(
            key: const Key('add-account-type'),
            name: BalanceText.accountType,
            expand: true,
            options: [
              for (final t in addableAccountTypes) (t, accountTypeChoice(t)),
            ],
            value: _type,
            onChanged: (type) => setState(() {
              // Keep a typed name; swap the suggested one.
              final suggested = addableAccountTypes
                  .map(accountTypeChoice)
                  .contains(_name.text.trim());
              if (suggested || _name.text.trim().isEmpty) {
                _name.text = accountTypeChoice(type);
              }
              _type = type;
            }),
          ),
          if (!fixed) ...[
            const SizedBox(height: Layout.cardGap),
            ListTile(
              key: const Key('add-account-currency'),
              contentPadding: EdgeInsets.zero,
              title: const Text(BalanceText.currency),
              subtitle: Text(currency),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickCurrency(currency),
            ),
          ] else
            const SizedBox(height: Layout.cardGap),
          AmountField(
            key: const Key('add-account-balance'),
            controller: _balance,
            label: fixed ? RateText.amount : BalanceText.currentBalance,
            currency: currency,
            allowZero: !fixed,
            onChanged: fixed ? (_) => setState(() {}) : null,
          ),
          if (fixed) ...[
            const SizedBox(height: Layout.cardGap),
            FixedDepositFields(
              rate: _rate,
              amountMinor:
                  AmountField.amountFrom(_balance.text, currency: currency) ??
                  0,
              start: _start,
              termMonths: _termMonths,
              paidMonthly: _paidMonthly,
              today: CalendarDate.local(ref.watch(clockProvider)()),
              onChanged: () => setState(() {}),
              onStart: (d) => setState(() => _start = d),
              onTerm: (m) => setState(() => _termMonths = m),
              onPaidMonthly: (v) => setState(() => _paidMonthly = v),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('add-account-save'),
            onPressed: _saving ? null : () => _save(currency),
            child: Text(fixed ? RateText.add : BalanceText.addAccountSave),
          ),
        ],
      ),
    );
  }
}
