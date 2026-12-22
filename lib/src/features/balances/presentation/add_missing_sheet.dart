import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/enums.dart';
import '../../../domain/ledger/balance_check.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/pesa_colors.dart';
import '../application/balance_actions.dart';
import '../application/balances_providers.dart';
import 'balance_text.dart';

/// What a payment missing from a gap was, and how it goes in the ledger.
enum MissingKind {
  sentToSomeone(TransactionKind.sent, null, out: true),

  /// Cash taken out: a move into the Cash account, never spending.
  cashWithdrawal(TransactionKind.withdrawal, null, out: true),
  airtime(TransactionKind.airtime, 'airtime_data', out: true),
  fulizaRepayment(
    TransactionKind.fulizaRepayment,
    'fuliza_repayment',
    out: true,
  ),
  fees(TransactionKind.charge, 'fees_charges', out: true),
  loanRepayment(TransactionKind.sent, 'loan_repayment', out: true),
  otherOut(TransactionKind.sent, null, out: true),
  receivedFromSomeone(TransactionKind.received, 'money_received', out: false),
  refund(TransactionKind.reversal, null, out: false),
  otherIn(TransactionKind.received, null, out: false);

  const MissingKind(this.kind, this.categoryKey, {required this.out});

  final TransactionKind kind;

  /// The seeded category it is filed under; null leaves it to the payee.
  final String? categoryKey;

  /// Whether it is money out.
  final bool out;

  /// The kinds for money [out] or in; a Fuliza repayment only while the
  /// space shows [fuliza], a cash withdrawal only with a [cash] account.
  static List<MissingKind> forDirection({
    required bool out,
    bool fuliza = true,
    bool cash = false,
  }) => [
    for (final k in values)
      if (k.out == out &&
          (fuliza || k != fulizaRepayment) &&
          (cash || k != cashWithdrawal))
        k,
  ];
}

/// The space's Cash account in [currency] other than [not], for money
/// taken out in cash; null when it has none.
int? cashAccountIn(BalancesOverview? overview, String currency, {int? not}) =>
    overview?.accounts
        .where(
          (a) =>
              a.account.type == AccountType.cash &&
              !a.account.hidden &&
              a.account.id != not &&
              a.opening.currency == currency,
        )
        .firstOrNull
        ?.account
        .id;

/// When a missing payment between [gap]'s two balances is placed: half way
/// between them.
DateTime missingAt(BalanceGap gap) {
  final from = gap.from.occurredAt;
  final to = gap.to.occurredAt;
  return from.add(
    Duration(microseconds: to.difference(from).inMicroseconds ~/ 2),
  );
}

/// "Add what's missing": the gap as a real transaction, with what it was.
Future<void> showAddMissingSheet(
  BuildContext context,
  BalanceGap gap,
  AccountBalance balance,
) => showAppSheet<void>(
  context: context,
  builder: (context) => AddMissingSheet(gap: gap, balance: balance),
);

class AddMissingSheet extends ConsumerStatefulWidget {
  const AddMissingSheet({required this.gap, required this.balance, super.key});

  final BalanceGap gap;
  final AccountBalance balance;

  @override
  ConsumerState<AddMissingSheet> createState() => _AddMissingSheetState();
}

class _AddMissingSheetState extends ConsumerState<AddMissingSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  final _who = TextEditingController();
  late bool _out = widget.gap.gapMinor < 0;
  late MissingKind _kind = MissingKind.forDirection(out: _out).first;
  var _saving = false;

  String get _currency => widget.balance.opening.currency;

  bool get _fuliza => ref.read(fulizaShownProvider);

  int? get _cash => cashAccountIn(
    ref.read(balancesOverviewProvider).value,
    _currency,
    not: widget.gap.accountId,
  );

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: formatMoney(
        Money(widget.gap.gapMinor.abs(), currency: _currency),
        withCurrency: false,
      ),
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _who.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final amount = parseMoneyMinor(_amount.text, currency: _currency)!;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    final who = _who.text.trim();
    final fee = _kind == MissingKind.fees;
    if (_kind == MissingKind.cashWithdrawal && _cash != null) {
      final undo = undoAdding(ref);
      final ids = await addCashWithdrawal(
        ref,
        gap: widget.gap,
        accountId: widget.gap.accountId,
        cashAccountId: _cash!,
        at: missingAt(widget.gap),
        amountMinor: amount,
        currency: _currency,
        accountName: widget.balance.account.name,
      );
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: const Text(BalanceText.missingAdded),
          action: SnackBarAction(
            label: BalanceText.undo,
            onPressed: () => undo(ids),
          ),
        ),
      );
      return;
    }
    await addMissingEntry(
      ref,
      gap: widget.gap,
      accountId: widget.gap.accountId,
      at: missingAt(widget.gap),
      amountMinor: amount,
      out: _out,
      kind: _kind.kind,
      currency: _currency,
      counterpartyName: who.isEmpty
          ? (fee ? BalanceText.missingFees : null)
          : who,
      categoryKey: _kind.categoryKey,
    );
    navigator.pop();
    messenger.showSnackBar(
      const SnackBar(content: Text(BalanceText.missingAdded)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilt when the space starts or stops showing Fuliza.
    ref.watch(fulizaShownProvider);
    final theme = Theme.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final gap = widget.gap;
    String when(DateTime t) =>
        '${dayHeading(CalendarDate.local(t), today: today)} ${formatTime(t)}';
    ref.watch(balancesOverviewProvider);
    final kinds = MissingKind.forDirection(
      out: _out,
      fuliza: _fuliza,
      cash: _cash != null,
    );
    return Form(
      key: _form,
      child: SheetBody(
        title: BalanceText.addWhatsMissing,
        subtitle: BalanceText.addMissingIntro(widget.balance.account.name),
        children: [
          AdaptiveSegmented<bool>(
            segments: const [
              (true, BalanceText.moneyOut),
              (false, BalanceText.moneyIn),
            ],
            selected: _out,
            onChanged: (value) => setState(() {
              _out = value;
              _kind = MissingKind.forDirection(
                out: value,
                fuliza: _fuliza,
              ).first;
            }),
          ),
          const SizedBox(height: 16),
          AmountField(
            key: const Key('add-missing-amount'),
            controller: _amount,
            label: BalanceText.amount,
            currency: _currency,
          ),
          const SizedBox(height: 12),
          Text(
            BalanceText.whatWasIt,
            style: theme.textTheme.bodyMedium!.copyWith(
              color: PesaColors.of(context).textMuted,
            ),
          ),
          const SizedBox(height: 4),
          ChoiceMenu<MissingKind>(
            key: const Key('add-missing-kind'),
            name: BalanceText.whatWasIt,
            expand: true,
            options: [for (final k in kinds) (k, BalanceText.missingKind(k))],
            value: _kind,
            itemKey: (k) => Key('add-missing-kind-${k.name}'),
            onChanged: (k) => setState(() => _kind = k),
          ),
          if (_kind != MissingKind.cashWithdrawal) ...[
            const SizedBox(height: 12),
            LabeledField(
              label: _out ? BalanceText.paidTo : BalanceText.receivedFrom,
              child: TextField(
                key: const Key('add-missing-who'),
                controller: _who,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: BalanceText.optional,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            BalanceText.placedBetween(
              when(gap.from.occurredAt),
              when(gap.to.occurredAt),
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('add-missing-save'),
            onPressed: _saving ? null : _save,
            child: const Text(BalanceText.addIt),
          ),
        ],
      ),
    );
  }
}
