import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/spaces/space.dart';
import '../../../routing/app_routes.dart';
import '../../../theme/pesa_colors.dart';
import '../application/wrapped_providers.dart';

/// Every year with transactions, newest first, each opening its story:
/// one row for each space whose records reach the year (Personal, and each
/// business on its own), so a business-only person and a person with
/// several businesses each choose which year to review. A space that could
/// not be read is named, never left out without a word.
class YourYearsScreen extends ConsumerWidget {
  const YourYearsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final years = ref.watch(yearsWithDataProvider);
    final today = ref.watch(wrapTodayProvider);
    final muted = PesaColors.of(context).textMuted;
    return Scaffold(
      appBar: AppBar(title: const Text('Annual reviews')),
      body: switch (years) {
        AsyncData(:final value)
            when value.years.isEmpty && value.unread.isEmpty =>
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Annual reviews show here once you have transactions.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final unread in value.unread)
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text("Couldn't read $unread"),
                subtitle: Text(
                  'Its years are not listed. Nothing was changed.',
                  style: TextStyle(color: muted),
                ),
              ),
            for (final (:year, :spaces) in value.years)
              for (final space in spaces)
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: Text(
                    year == today.year ? 'Your $year so far' : 'Your $year',
                  ),
                  subtitle: Text(
                    [
                      if (_named(value)) space.name,
                      year == today.year
                          ? 'Play your story'
                          : 'Replay your story',
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      context.push(AppRoutes.yourYear(year, spaceId: space.id)),
                ),
          ],
        ),
        AsyncError() => const Center(
          child: Text("Couldn't read your annual reviews."),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  /// Whether rows name their space: when any space other than Personal
  /// has a story.
  static bool _named(WrapYears value) =>
      value.years.any((y) => y.spaces.any((s) => s.id != personalSpaceId));
}

/// The Home card for "Your year", from December 1 to January 31.
class YourYearHomeCard extends ConsumerWidget {
  const YourYearHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = ref.watch(wrapYearProvider);
    if (year == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: ListTile(
        leading: Icon(Icons.auto_awesome, color: scheme.onPrimaryContainer),
        title: Text(
          'Your $year',
          style: TextStyle(
            color: scheme.onPrimaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          'Your year in money, as a story',
          style: TextStyle(color: scheme.onPrimaryContainer),
        ),
        trailing: Icon(Icons.play_arrow, color: scheme.onPrimaryContainer),
        onTap: () => context.push(AppRoutes.yourYear(year)),
      ),
    );
  }
}

/// The Insights row that opens "Annual reviews", all year round.
class YourYearsTile extends StatelessWidget {
  const YourYearsTile({super.key});

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.auto_awesome_outlined),
      title: const Text('Annual reviews'),
      subtitle: const Text('Look back on any year as a story'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.yourYears),
    ),
  );
}

/// Opens this year's story by itself, once, on the first open in
/// December. Called from the app's shell, so never over the lock screen or
/// setup.
void openYourYearOnce(BuildContext context, WidgetRef ref) {
  ref.listen(wrapOpensItselfProvider, (_, next) {
    if (next case AsyncData(value: final key?)) {
      ref.read(wrapSeenProvider.notifier).markSeen(key.year);
      context.push(AppRoutes.yourYear(key.year, spaceId: key.spaceId));
    }
  });
}
