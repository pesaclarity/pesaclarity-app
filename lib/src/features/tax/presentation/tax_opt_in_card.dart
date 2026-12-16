import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/pesa_colors.dart';
import '../application/tax_providers.dart';

/// What mockup 24 says.
abstract final class TaxOptInText {
  static const tax = 'Tax';
  static const track = 'Tax computation';
  static const offDetail =
      'Tax computation is off. Existing records stay. This does not mean no '
      'tax is owed.';
  static String onSince(String day) => 'On since $day';
  static const on = 'On';
  static const off = 'Off';
  static const confirmTitle = 'Turn on tax computation?';
  static const who =
      'Turn this on if you earn outside a payslip: consulting, freelance '
      'work, rent or a side business. The Tax centre then shows estimates, '
      'due dates and returns.';
  static const notNeededLead = "You probably don't need it if";
  static const notNeeded =
      "you're a student, or your only income is a salary with PAYE "
      'already taken off. Your employer files that tax for you.';
  static const anyTime =
      "You can turn it off again at any time. Nothing you've recorded is "
      'deleted.';
  static const turnOn = 'Turn on';
  static const notNow = 'Not now';
  static const open = 'Open Tax';
  static const records = 'Tax records';
  static const consulting =
      'Applies to this space only. Turning it off stops estimates, prompts '
      'and new obligations; nothing recorded is deleted or reversed.';
}

/// Settings › Space settings › Tax › Tax computation, in every space
/// (mockup 24, D-1): turns on tax computation
/// ([TaxSettings.optedIn], read by [taxAppliesProvider]) after a confirm
/// that says who needs it, then links to the Tax centre. Turning it off
/// only hides tax; no record is deleted.
class TaxOptInCard extends ConsumerWidget {
  const TaxOptInCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(taxSettingsProvider).value;
    final colors = PesaColors.of(context);
    final on = settings?.optedIn ?? false;
    final since = _day(settings?.optedInOn);
    Future<void> set(bool value) async {
      final s = ref.read(taxSettingsProvider).value;
      if (s == null) return;
      if (value) {
        final yes = await showAppSheet<bool>(
          context: context,
          builder: (context) => const _ConfirmSheet(),
        );
        if (yes != true) return;
      }
      final today = CalendarDate.local(ref.read(clockProvider)());
      await ref
          .read(taxSettingsProvider.notifier)
          .save(
            s.copyWith(
              optedIn: value,
              optedInOn: () => value ? today.toString() : null,
            ),
          );
    }

    return Column(
      key: const Key('tax-opt-in'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel(TaxOptInText.tax),
        Card(
          child: Column(
            children: [
              MergeSemantics(
                child: ListTile(
                  key: const Key('tax-opt-in-tile'),
                  title: const Text(TaxOptInText.track),
                  subtitle: Text(
                    on
                        ? since == null
                              ? TaxOptInText.on
                              : TaxOptInText.onSince(
                                  '${shortDate(since)} ${since.year}',
                                )
                        : TaxOptInText.offDetail,
                  ),
                  trailing: Switch.adaptive(
                    key: const Key('tax-opt-in-switch'),
                    value: on,
                    onChanged: settings == null ? null : set,
                  ),
                  onTap: settings == null ? null : () => set(!on),
                ),
              ),
              if (on || settings != null) ...[
                const Divider(height: 1),
                ListTile(
                  key: const Key('tax-opt-in-open'),
                  title: Text(on ? TaxOptInText.open : TaxOptInText.records),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.tax),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text(
            TaxOptInText.consulting,
            style: TextStyle(color: colors.textMuted),
          ),
        ),
      ],
    );
  }
}

/// `2026-12-15` as a day; null when missing or unreadable.
CalendarDate? _day(String? s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s ?? '');
  if (m == null) return null;
  try {
    return CalendarDate(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  } on ArgumentError {
    return null;
  }
}

class _ConfirmSheet extends StatelessWidget {
  const _ConfirmSheet();

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    return SheetBody(
      title: TaxOptInText.confirmTitle,
      children: [
        const Text(TaxOptInText.who),
        const SizedBox(height: 16),
        const Notice(
          TaxOptInText.notNeeded,
          lead: TaxOptInText.notNeededLead,
          tone: Tone.success,
        ),
        const SizedBox(height: 16),
        Text(TaxOptInText.anyTime, style: TextStyle(color: colors.textMuted)),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('tax-opt-in-confirm'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text(TaxOptInText.turnOn),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('tax-opt-in-not-now'),
          onPressed: () => Navigator.pop(context, false),
          child: const Text(TaxOptInText.notNow),
        ),
      ],
    );
  }
}
