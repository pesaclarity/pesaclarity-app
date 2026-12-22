import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/people/people.dart';
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../currency/application/currency_controller.dart';
import '../../sales/presentation/pay_sheet.dart' show methodName;
import '../../sales/presentation/records_sheets.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../application/people_providers.dart';
import 'remind_sheet.dart';

/// People tab (Ledger): what customers owe, the one big figure, then
/// each customer on a line; what the business owes suppliers under it.
/// A services business calls its customers clients.
class PeopleScreen extends ConsumerWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services =
        ref.watch(businessSetupProvider).value?.sells == BusinessSells.services;

    return Scaffold(
      body: TabBody(
        // Lines run to the screen's edges; each keeps the gutter itself.
        child: ListView(
          padding: EdgeInsets.only(
            top: Layout.tabTop,
            bottom: Layout.tabEnd(context),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
              child: TabHeader(
                services ? 'Clients' : 'People',
                semanticsId: SemanticIds.titlePeople,
                actions: [
                  PillButton(
                    key: const Key('reminder-messages'),
                    label: 'Messages',
                    onPressed: () => context.push(AppRoutes.reminderMessages),
                  ),
                  const AmountsEye(),
                ],
              ),
            ),
            _Customers(services: services),
            const _Suppliers(),
            const SizedBox(height: 12),
            LedgerRow(
              key: const Key('people-invoices'),
              icon: Icons.receipt_long_outlined,
              title: 'Invoices',
              subtitle: services
                  ? 'For clients who pay later'
                  : 'For customers who pay later',
              onTap: () => context.push(AppRoutes.invoices),
            ),
          ],
        ),
      ),
    );
  }
}

String _plain(bool hidden, int minor) =>
    moneyOrHidden(minor, hidden: hidden, withCurrency: false);

/// Where a customer stands, in a few words: `Due today · since 29 Oct`.
String customerStanding(CustomerAccount c, {required CalendarDate today}) {
  final since = c.since;
  final due = c.nextDue;
  final first = c.overTwoWeeksMinor > 0
      ? 'Over 2 weeks'
      : due == null
      ? null
      : due == today
      ? 'Due today'
      : 'Due ${dayLabel(due, thisYear: today.year)}';
  return [?first, if (since != null) 'since ${shortDate(since)}'].join(' · ');
}

/// Opens the Remind sheet for [c].
Future<void> remindCustomer(
  BuildContext context,
  WidgetRef ref,
  CustomerAccount c,
) => showRemindSheet(context, c);

/// Steps through everyone due today or late, or owing over two weeks, one
/// Remind sheet at a time; stops when one is closed.
Future<void> remindAllDue(
  BuildContext context,
  List<CustomerAccount> customers, {
  required CalendarDate today,
}) async {
  for (final c in dueCustomers(customers, today: today)) {
    if (!context.mounted) return;
    final sent = await showRemindSheet(context, c);
    if (sent != true) return;
  }
}

/// A gutter on each side, for a part that is not a line.
class _Gutter extends StatelessWidget {
  const _Gutter(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
    child: child,
  );
}

/// What customers owe as the screen's one figure, then each customer.
class _Customers extends ConsumerWidget {
  const _Customers({required this.services});

  final bool services;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = AmountsHidden.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final customers = ref.watch(customersProvider);
    final all = customers.value;
    final word = services ? 'Clients' : 'Customers';
    if (customers.hasError && !customers.hasValue) {
      return _Gutter(
        ErrorView(
          'Your ${word.toLowerCase()} could not load.',
          onRetry: () => ref.invalidate(customersProvider),
        ),
      );
    }
    if (all == null) return const LoadingView(inList: true);
    final owing = [
      for (final c in all)
        if (c.owedMinor > 0) c,
    ];
    final total = owing.fold(0, (sum, c) => sum + c.owedMinor);
    final over = owing.fold(0, (sum, c) => sum + c.overTwoWeeksMinor);
    final due = dueCustomers(owing, today: today);
    final count = owing.length == 1
        ? '1 ${services ? 'client' : 'customer'}'
        : '${owing.length} ${word.toLowerCase()}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerHero(
          key: const Key('people-owed'),
          label: '$word owe you',
          minor: total,
          currency: ref.watch(baseCurrencyProvider),
          caption: owing.isEmpty
              ? null
              : [
                  count,
                  if (over > 0) '${_plain(hidden, over)} over 2 weeks',
                ].join(' · '),
        ),
        LedgerSection(
          'Owe you',
          action: due.isEmpty ? null : 'Remind',
          actionKey: const Key('remind-all'),
          onAction: () => remindAllDue(context, owing, today: today),
        ),
        if (owing.isEmpty)
          _Gutter(
            EmptyNote(
              '$word who pay later show here, with what they owe. Sell on '
              'credit to add one.',
            ),
          )
        else
          for (final (i, c) in owing.indexed) ...[
            if (i > 0) const LedgerHair(indent: true),
            _CustomerRow(
              c,
              standing: customerStanding(c, today: today),
              amount: _plain(hidden, c.owedMinor),
            ),
          ],
      ],
    );
  }
}

/// The first letters of [name]'s first two words, such as `PK`.
String _initials(String name) => name
    .split(RegExp(r'[\s,]+'))
    .where((w) => w.isNotEmpty)
    .take(2)
    .map((w) => w.characters.first.toUpperCase())
    .join();

/// A customer: their initials, name and standing, what they owe and
/// Remind, opening their statement. The amount and Remind go under the
/// name at large text, so no word in it breaks. Remind takes the
/// chevron's place.
class _CustomerRow extends ConsumerWidget {
  const _CustomerRow(this.c, {required this.standing, required this.amount});

  final CustomerAccount c;
  final String standing;
  final String amount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return InkWell(
      key: Key('customer-${c.name}'),
      onTap: () => context.push(AppRoutes.customerStatement(c.name)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ledgerGutter,
            vertical: 10,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.selected,
                  ),
                  padding: const EdgeInsets.all(4),
                  // Shrinks to the circle at large text rather than break.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _initials(c.name),
                      style: theme.textTheme.labelSmall!.copyWith(
                        color: colors.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: BesideOrUnder(
                  gap: 12,
                  lead: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        c.name,
                        style: theme.textTheme.bodyLarge!.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        standing,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  end: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FigureText(
                        amount,
                        style: AppTypography.rowAmount(
                          theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: Key('remind-${c.name}'),
                        tooltip: 'Remind ${c.name}',
                        icon: const Icon(Icons.send_outlined, size: 20),
                        color: colors.link,
                        onPressed: () => remindCustomer(context, ref, c),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the business owes suppliers, each supplier on a line, then what
/// it paid them this month.
class _Suppliers extends ConsumerWidget {
  const _Suppliers();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = AmountsHidden.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final suppliers = ref.watch(suppliersProvider);
    final owed = suppliers.value;
    final paid = ref.watch(suppliersPaidThisMonthProvider).value ?? const [];
    if (suppliers.hasError && !suppliers.hasValue) {
      return _Gutter(
        ErrorView(
          'Your suppliers could not load.',
          onRetry: () => ref.invalidate(suppliersProvider),
        ),
      );
    }
    if (owed == null) return const LoadingView(inList: true);
    final total = owed.fold(0, (sum, s) => sum + s.owedMinor);
    final week = dueWithin(owed, today: today);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerSection(
          'You owe',
          note: owed.isEmpty
              ? null
              : [
                  _plain(hidden, total),
                  if (week == total)
                    'all due this week'
                  else if (week > 0)
                    '${_plain(hidden, week)} due this week',
                ].join(' · '),
        ),
        if (owed.isEmpty)
          const _Gutter(
            EmptyNote(
              'Suppliers you pay later show here. Use Bought on credit to '
              'add one.',
            ),
          )
        else
          for (final s in owed) ...[
            LedgerRow(
              key: Key('supplier-${s.debt.id}'),
              icon: Icons.inventory_2_outlined,
              title: s.name,
              subtitle: s.nextDue == null
                  ? null
                  : s.nextDue == today
                  ? 'Due today'
                  : 'Due ${dayLabel(s.nextDue!, thisYear: today.year)}',
              value: _plain(hidden, s.owedMinor),
              onTap: () => context.push(AppRoutes.supplierStatement(s.debt.id)),
            ),
            const LedgerHair(indent: true),
          ],
        LedgerRow(
          key: const Key('bought-on-credit'),
          icon: Icons.add,
          title: 'Bought on credit',
          subtitle: 'What you will pay a supplier later',
          onTap: () => showBoughtSheet(context, payLater: true),
        ),
        if (paid.isNotEmpty) ...[
          const LedgerSection('Paid this month'),
          for (final (i, p) in paid.indexed) ...[
            if (i > 0) const LedgerHair(indent: true),
            LedgerRow(
              icon: Icons.north_east,
              title: p.supplier,
              subtitle:
                  'Paid by ${methodName(p.method)} on '
                  '${shortDate(CalendarDate.local(p.at))}',
              value: _plain(hidden, p.amountMinor),
            ),
          ],
        ],
      ],
    );
  }
}
