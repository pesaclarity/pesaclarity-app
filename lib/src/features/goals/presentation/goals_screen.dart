import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/goals/net_worth.dart';
import '../../../domain/goals/savings_goal.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/brand_tokens.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/presentation/due_line.dart' show IconLine;
import '../../lending/application/lending_providers.dart';
import '../../onboarding/presentation/about_you_cards.dart';
import '../../savings/presentation/savings_text.dart';
import '../application/goals_aside_providers.dart';
import '../application/goals_overview_provider.dart';
import 'goal_mini_bar.dart';
import 'goal_sheet.dart';
import 'goals_aside_text.dart';

/// Goals tab: am I getting there?
class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(goalsOverviewProvider);
    void retry() =>
        refreshGoals(ProviderScope.containerOf(context, listen: false));

    return Scaffold(
      body: TabBody(
        child: RefreshIndicator(
          onRefresh: () async {
            retry();
            try {
              await ref.read(goalsOverviewProvider.future);
            } on Object {
              // The list then says it could not load.
            }
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              Layout.gutter,
              Layout.tabTop,
              Layout.gutter,
              Layout.tabEnd(context),
            ),
            children: [
              TabHeader(
                'Goals',
                semanticsId: SemanticIds.titleGoals,
                actions: [
                  Tooltip(
                    message: 'Add a goal',
                    child: TextButton.icon(
                      key: const Key('goals-new'),
                      style: TextButton.styleFrom(
                        foregroundColor: PesaColors.of(context).link,
                      ),
                      onPressed: () => showGoalSheet(
                        context,
                        today: overview.value?.today ?? CalendarDate.today(),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Create goal'),
                    ),
                  ),
                ],
              ),
              ...switch (overview) {
                AsyncData(:final value) => _goals(context, value),
                AsyncError() => [
                  ErrorView('Your goals could not load.', onRetry: retry),
                ],
                _ => [const LoadingView(inList: true)],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _goals(BuildContext context, GoalsOverview overview) {
    final debts = overview.debts;
    final month = overview.plan?.plan.debtFreeMonth;
    // Ledger: the goals first, each a line with its share and bar, then
    // borrowing and lending as lines.
    return [
      // One goal suggested from About you, until added or put off.
      const AboutYouGoalOffer(),
      if (overview.goals.isEmpty)
        EmptyAction(
          icon: Icons.flag_outlined,
          title: 'No goals yet',
          line: 'Keep money aside for one thing.',
          action: 'Create goal',
          actionKey: const Key('goals-empty-new'),
          onAction: () => showGoalSheet(context, today: overview.today),
        )
      else ...[
        _GoalGrid(goals: overview.goals, today: overview.today),
        const SizedBox(height: Layout.cardGap),
        const GoalMiniBarShowAgain(),
      ],
      const SectionTitle('Borrowing and lending'),
      Semantics(
        identifier: SemanticIds.goalsSeeDebts,
        child: LedgerRow(
          key: const Key('goals-debts'),
          icon: Icons.account_balance_outlined,
          title: 'Debts',
          subtitle: debts.count == 0
              ? (overview.fulizaShown
                    ? 'Loans, cards, Fuliza and family loans'
                    : 'Loans, cards and family loans')
              : debts.allCleared
              ? 'Debt-free · all ${debts.count} cleared'
              : [
                  '${debts.count - debts.clearedCount}',
                  if (month != null) 'clear by ${monthLabel(month)}',
                  // Debts in another currency count at today's rate; with
                  // no rate they are left out, and named (E12, NW-4).
                  if (overview.owed.leftOutCurrencies.isNotEmpty)
                    'without ${overview.owed.leftOutCurrencies.join(', ')} debts',
                ].join(' · '),
          // What you owe, as Debts and Ask show it (NW-4).
          value: overview.owed.totalMinor == 0
              ? null
              : shownMoney(
                  context,
                  overview.owed.totalMinor,
                  withCurrency: false,
                ),
          gutter: 0,
          onTap: () => context.go(AppRoutes.debts),
        ),
      ),
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 50),
        child: Divider(height: 1),
      ),
      _LendingCard(overview.lending),
      const Padding(
        padding: EdgeInsetsDirectional.only(start: 50),
        child: Divider(height: 1),
      ),
      _NetWorthCard(overview.netWorth, leftOut: overview.netWorthLeftOut),
    ];
  }
}

class _GoalGrid extends StatelessWidget {
  const _GoalGrid({required this.goals, required this.today});

  final List<SavingsGoal> goals;
  final CalendarDate today;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, goal) in goals.indexed) ...[
          if (i > 0) const Divider(height: 1),
          _GoalCard(goal: goal, today: today),
        ],
      ],
    );
  }
}

class _GoalCard extends ConsumerWidget {
  const _GoalCard({required this.goal, required this.today});

  final SavingsGoal goal;
  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    String amount(int minor) => shownMoney(
      context,
      minor,
      currency: goal.currency,
      withCurrency: false,
    );
    final percent = (goal.progress * 100).floor();
    final keptAside =
        ref
            .watch(goalsAsideProvider)
            .value
            ?.goals
            .any((g) => g.goal.id == goal.id) ??
        false;

    final barColour = goal.isReached ? colors.successText : colors.link;
    final pace = goalPace(goal, today, hidden: AmountsHidden.of(context));
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => showGoalSheet(context, today: today, goal: goal),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      goal.name,
                      style: theme.textTheme.titleMedium!.copyWith(
                        fontFamily: BrandTokens.displayFont,
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '$percent%',
                    style: AppTypography.amount(
                      size: 28,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: goal.progress.clamp(0.0, 1.0),
                  minHeight: 8,
                  color: barColour,
                  backgroundColor: colors.border,
                  borderRadius: BorderRadius.circular(4),
                  semanticsLabel: '${goal.name} $percent%',
                ),
              ),
              const SizedBox(height: 8),
              BesideOrUnder(
                lead: Text(
                  '${amount(goal.savedMinor)} of ${amount(goal.targetMinor)}',
                  style: theme.textTheme.bodySmall,
                ),
                end: pace == null
                    ? const SizedBox.shrink()
                    : Text(
                        pace,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
              ),
              // A note in the app, not a lock: the padlock stays for
              // savings an app really locks.
              if (keptAside) ...[
                const SizedBox(height: 10),
                IconLine(
                  key: Key('goal-kept-aside-${goal.id}'),
                  icon: Icons.savings_outlined,
                  text: const TextSpan(text: GoalsAsideText.keptAside),
                  style: theme.textTheme.bodySmall!.copyWith(fontSize: 12),
                ),
              ],
              if (goal.backing case final backing?) ...[
                const SizedBox(height: 10),
                SavedInChip(backing.accountName),
                if (backing.lockedUntil case final until?
                    when backing.isLockedOn(today)) ...[
                  const SizedBox(height: 8),
                  IconLine(
                    icon: Icons.lock_outline,
                    text: TextSpan(
                      text: SavingsText.lockedUntilDay(until, today.year),
                    ),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: colors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// What a goal needs, such as `8,000 a month to Dec 2027`. Null for a goal
/// with no date that is still going.
String? goalPace(SavingsGoal goal, CalendarDate today, {bool hidden = false}) {
  if (goal.isReached) return 'Reached';
  final needed = goal.monthlyNeededMinor(today);
  final date = goal.targetDate;
  if (needed == null || date == null) return null;
  final amount = moneyOrHidden(
    hidden: hidden,
    needed,
    currency: goal.currency,
    withCurrency: false,
  );
  if (goal.monthsLeft(today) == 0) return '$amount to go, date passed';
  return '$amount a month to ${monthLabel(date.yearMonth)}';
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard(this.netWorth, {this.leftOut = const []});

  final NetWorth netWorth;

  /// What the figure leaves out, by name (audit E4, E12).
  final List<String> leftOut;

  @override
  Widget build(BuildContext context) {
    final change = netWorth.changeThisMonthMinor;
    return LedgerRow(
      key: const Key('goals-net-worth'),
      icon: Icons.show_chart,
      title: 'Net worth',
      subtitle: [
        '${change > 0 ? '+' : ''}'
            '${shownMoney(context, change, withCurrency: false)} this month',
        // Borrowed money no debt in Debts holds, taken off all the same
        // (audit PF-04).
        if (netWorth.outsideDebtsMinor > 0)
          '${shownMoney(context, netWorth.outsideDebtsMinor, withCurrency: false)} '
              'borrowed, not in Debts',
        if (leftOut.length == 1)
          'without ${leftOut.single}'
        else if (leftOut.length > 1)
          'without ${leftOut.length} items',
      ].join(' · '),
      value: shownMoney(context, netWorth.valueMinor, withCurrency: false),
      gutter: 0,
    );
  }
}

class _LendingCard extends StatelessWidget {
  const _LendingCard(this.lending);

  final LendingOverview lending;

  @override
  Widget build(BuildContext context) {
    String kes(int minor) => shownMoney(context, minor, withCurrency: false);
    return LedgerRow(
      key: const Key('goals-lending'),
      icon: Icons.people_outline,
      title: 'Lending',
      subtitle: lending.youOweMinor > 0
          ? 'You owe ${kes(lending.youOweMinor)}'
          : 'Money others owe you',
      value: kes(lending.owedToYouMinor),
      gutter: 0,
      onTap: () => context.go(AppRoutes.lending),
    );
  }
}

/// "Saved in Chumz", on a goal whose money a savings app keeps: plain
/// muted text after the savings icon, as the lock line under it is.
class SavedInChip extends StatelessWidget {
  const SavedInChip(this.accountName, {super.key});

  final String accountName;

  @override
  Widget build(BuildContext context) => IconLine(
    icon: Icons.account_balance_outlined,
    text: TextSpan(text: SavingsText.savedIn(accountName)),
    style: Theme.of(context).textTheme.bodySmall!
        .copyWith(color: PesaColors.of(context).textMuted, fontSize: 12),
  );
}
