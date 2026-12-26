import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/spaces/business_setup.dart';
import '../../../domain/spaces/space.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/accessibility.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/pressable.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/presentation/add_transaction_sheet.dart';
import '../../sales/presentation/records_sheets.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../statements/application/statement_import_available.dart';
import 'plus_menu.dart';

/// Add a transaction or import a statement; a business can also pay its
/// owner. Without a PDF engine (the F-Droid build) there is no import.
Future<void> showAddMenu(BuildContext context, {bool business = false}) async {
  final canImport = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(canImportStatementsProvider);
  final choice = await showAppSheet<_AddChoice>(
    context: context,
    builder: (context) => SheetBody(
      title: business ? 'More ways to record' : 'Add or import',
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.add_circle_outline),
          title: const Text('Add a transaction'),
          subtitle: const Text('Cash or anything a message missed'),
          onTap: () => Navigator.pop(context, _AddChoice.manual),
        ),
        if (business)
          ListTile(
            key: const Key('add-pay-yourself'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: const Text('Pay yourself'),
            subtitle: const Text('Move money to Personal as income'),
            onTap: () => Navigator.pop(context, _AddChoice.payYourself),
          ),
        if (business)
          ListTile(
            key: const Key('add-put-money-in'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.login),
            title: const Text('Put money in'),
            subtitle: const Text('Your own money into the business'),
            onTap: () => Navigator.pop(context, _AddChoice.putMoneyIn),
          ),
        if (canImport)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Import a statement'),
            subtitle: const Text('M-Pesa or bank PDF, for older history'),
            onTap: () => Navigator.pop(context, _AddChoice.import),
          ),
      ],
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case _AddChoice.manual:
      await showAddTransactionSheet(context);
    case _AddChoice.import:
      await context.push<void>(AppRoutes.importStatement);
    case _AddChoice.payYourself:
      await showPayYourselfSheet(context);
    case _AddChoice.putMoneyIn:
      await showPutMoneyInSheet(context);
    case null:
      break;
  }
}

enum _AddChoice { manual, import, payYourself, putMoneyIn }

/// The one round button, beside the tab bar on every tab. It opens the
/// Plus menu: the likely actions for [tab] (a branch's name, such as
/// `plan`) first, then everything the space can start, under More.
/// Solid red with a white +, so it reads as the main action.
class MainAddButton extends ConsumerWidget {
  const MainAddButton({
    this.compact = false,
    this.tab = 'home',
    this.tabName = 'Home',
    super.key,
  });

  static const size = 56.0;

  /// Its size beside the tab bar while that is small, as a list scrolls on.
  static const compactSize = 48.0;

  /// As small as the tab bar while that is small.
  final bool compact;

  /// The open tab's branch, and its name as the tab bar shows it.
  final String tab;
  final String tabName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final kind = ref.watch(activeSpaceProvider).kind;
    // Read exactly as the shell does, so the tabs and this menu agree.
    final services =
        kind == SpaceKind.business &&
        ref.watch(businessSetupProvider).value?.sells == BusinessSells.services;
    final canImport = ref.watch(canImportStatementsProvider);
    const tooltip = 'Add or record';
    void open() {
      final box = context.findRenderObject()! as RenderBox;
      showPlusMenu(
        context,
        spec: plusMenuFor(
          kind,
          services: services,
          canImport: canImport,
          paste: defaultTargetPlatform == TargetPlatform.iOS,
        ),
        tab: tab,
        title: tabName,
        from: box.localToGlobal(Offset.zero) & box.size,
      );
    }

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        // The InkWell's tap is hidden with its semantics; give it back so a
        // screen reader can open the menu.
        onTap: open,
        excludeSemantics: true,
        child: Pressable(
          haptic: true,
          child: Material(
            key: const Key('home-add'),
            color: scheme.primary,
            shape: const CircleBorder(),
            // A soft lift in light; flat in dark.
            elevation: PesaColors.of(context).floatingElevation,
            shadowColor: const Color(0x40000000),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: open,
              child: AnimatedContainer(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                width: compact ? compactSize : size,
                height: compact ? compactSize : size,
                child: Icon(
                  Icons.add,
                  size: compact ? 24 : 28,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
