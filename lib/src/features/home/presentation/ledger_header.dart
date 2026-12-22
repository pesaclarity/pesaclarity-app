import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/accessibility.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../theme/brand_tokens.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../ask/presentation/ask_entry.dart';
import '../../auth/application/auth_controller.dart';
import '../../profile/presentation/profile_photo_widgets.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../spaces/presentation/spaces_sheet.dart';

/// The top of a Ledger tab: the Pesa Clarity logo and the space's name,
/// which switches space, then the eye that hides amounts, Ask and Settings.
///
/// Always [Layout.topBar] high (with 4 above it unless [inList]), so a list
/// can leave exactly its room when the shell keeps it over the list.
class LedgerTopBar extends ConsumerWidget {
  const LedgerTopBar({
    this.inList = false,
    this.ask = true,
    this.tab,
    this.showTab = false,
    super.key,
  });

  /// Inside a list that already has the screen's side margins.
  final bool inList;

  /// Shows Ask's button; Home's bar only (Ledger).
  final bool ask;

  /// The open tab's name, shown in place of the space's name while
  /// [showTab]: once the tab's own title has scrolled under the bar.
  final String? tab;
  final bool showTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final space = ref.watch(activeSpaceProvider);
    final personal = space.kind == SpaceKind.personal;
    final nameStyle = theme.textTheme.titleMedium!.copyWith(
      fontFamily: BrandTokens.displayFont,
      fontWeight: FontWeight.w600,
    );
    final tabShown = showTab && tab != null;
    final duration = reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    // The space's name and the tab's cross-fade in one place.
    Widget fade(bool shown, Widget child) => AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: duration,
      child: child,
    );
    return Padding(
      padding: inList
          ? const EdgeInsetsDirectional.only(end: 0)
          : const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 0),
      // One height at every text size, so a list can leave its room. Up
      // to twice the usual size, the name fits it.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 2,
        child: SizedBox(
          height: Layout.topBar,
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: InkWell(
                    key: const Key('home-space'),
                    borderRadius: BorderRadius.circular(BrandTokens.pillRadius),
                    onTap: () => showSpaces(context),
                    child: Semantics(
                      button: true,
                      label: 'Space: ${space.name}. Switch space',
                      excludeSemantics: true,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 4,
                            end: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.asset(
                                  'assets/icon/launcher.png',
                                  width: 30,
                                  height: 30,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Stack(
                                  alignment: AlignmentDirectional.centerStart,
                                  children: [
                                    fade(
                                      !tabShown,
                                      Text(
                                        space.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: nameStyle,
                                      ),
                                    ),
                                    if (tab case final tab?)
                                      fade(
                                        tabShown,
                                        KeyedSubtree(
                                          key: const Key('collapsed-tab-title'),
                                          child: Text(
                                            tab,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: nameStyle,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              fade(
                                !tabShown,
                                Icon(
                                  Icons.expand_more,
                                  size: 20,
                                  color: colors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const AmountsEye(),
              if (ask) const AskHomeButton(),
              Semantics(
                identifier: SemanticIds.homeProfile,
                child: IconButton(
                  tooltip: 'Settings',
                  onPressed: () => context.go(AppRoutes.profile),
                  icon: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.border),
                    ),
                    alignment: Alignment.center,
                    child: personal
                        ? ProfilePhotoAvatar(
                            radius: 18,
                            fallback: _Initials(ref.watch(displayNameProvider)),
                          )
                        : const Icon(Icons.person_outline, size: 19),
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

class _Initials extends StatelessWidget {
  const _Initials(this.name);

  final String? name;

  @override
  Widget build(BuildContext context) {
    final parts = (name ?? '').trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return const Icon(Icons.person_outline, size: 19);
    final initials = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return Text(
      initials,
      style: Theme.of(context).textTheme.labelMedium!
          .copyWith(fontWeight: FontWeight.w700),
    );
  }
}

/// Under the top bar on Home: good morning, afternoon or evening with the
/// person's name, and today's date.
class LedgerGreeting extends ConsumerWidget {
  const LedgerGreeting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final now = ref.watch(clockProvider)();
    final today = CalendarDate.local(now);
    final name = ref.watch(displayNameProvider)?.trim().split(' ').first;
    final part = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    return Padding(
      padding: const EdgeInsets.fromLTRB(ledgerGutter, 8, ledgerGutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            identifier: SemanticIds.titleHome,
            header: true,
            child: Text(
              name == null || name.isEmpty ? part : '$part, $name',
              style: theme.textTheme.bodyLarge!.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            longDate(today),
            style: theme.textTheme.bodySmall!.copyWith(
              color: PesaColors.of(context).textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
