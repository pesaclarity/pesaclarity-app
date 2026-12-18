import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/features/storage/application/storage_providers.dart';
import 'package:pesaclarity/src/features/storage/presentation/storage_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

final now = DateTime(2026, 12, 14, 9);

StorageView sampleView({bool flagged = false, int free = 1400000000}) =>
    StorageView(
      items: [
        const StorageItem(
          kind: StorageKind.moneyData,
          name: 'pesaclarity.sqlite',
          bytes: 420000000,
          space: 'personal',
        ),
        const StorageItem(
          kind: StorageKind.preUpdateCopy,
          name: 'pesaclarity.sqlite.pre-update',
          bytes: 140000000,
          path: '/s/p',
        ),
        StorageItem(
          kind: StorageKind.exports,
          name: 'old.pdf',
          bytes: 17000000,
          path: '/t/old.pdf',
          modified: now.subtract(const Duration(days: 40)),
        ),
        const StorageItem(
          kind: StorageKind.cache,
          name: 'previews',
          bytes: 84000000,
          path: '/t/previews',
        ),
        const StorageItem(
          kind: StorageKind.askModel,
          name: 'Ask small',
          bytes: 610000000,
          path: '/s/m',
        ),
      ],
      documentsBytes: 520000000,
      documentsCount: 1284,
      freeBytes: free,
      copyFlagged: flagged,
      copyStarts: 2,
    );

class FakeActions implements StorageActions {
  final calls = <String>[];

  @override
  Future<int> clearCache({bool oldExports = false}) async {
    calls.add('clear:$oldExports');
    return 84000000;
  }

  @override
  Future<int> autoClearIfDue() async => 0;

  @override
  Future<void> setAutoClear(bool on) async => calls.add('auto:$on');

  @override
  Future<void> removePreUpdateCopy() async => calls.add('copy');

  @override
  Future<void> removeModel(StorageItem item) async => calls.add('model');
}

List<Override> overrides(StorageView view, FakeActions actions) => [
  storageProvider.overrideWith((ref) async => view),
  storageActionsProvider.overrideWithValue(actions),
  autoClearCacheProvider.overrideWith((ref) async => true),
  clockProvider.overrideWithValue(() => now),
];

Widget app(StorageView view, FakeActions actions) => ProviderScope(
  overrides: overrides(view, actions),
  child: MaterialApp(theme: AppTheme.light, home: const StorageScreen()),
);

void main() {
  testWidgets('shows each part, low space and the clear sheet', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final actions = FakeActions();
    await tester.pumpWidget(app(sampleView(free: 900000000), actions));
    await tester.pumpAndSettle();
    expect(find.text('1.79 GB'), findsOneWidget);
    expect(find.byKey(const Key('storage-low')), findsOneWidget);
    expect(find.text('Your money data'), findsOneWidget);
    expect(find.textContaining("can't be cleared here"), findsOneWidget);
    expect(find.textContaining('1284 files'), findsOneWidget);
    expect(find.textContaining('2 of 3 so far'), findsOneWidget);
    expect(find.text('Ask small'), findsOneWidget);
    // No "Keep only in backup": a backup restores whole, not one file.
    expect(find.textContaining('only in backup'), findsNothing);

    await tester.ensureVisible(find.text('Clear'));
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Clear 84 MB'), findsOneWidget);
    await tester.tap(find.byKey(const Key('storage-old-exports')));
    await tester.pumpAndSettle();
    expect(find.text('Clear 101 MB'), findsOneWidget);
    await tester.tap(find.byKey(const Key('storage-clear')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['clear:true']);
  });

  testWidgets('removing a flagged pre-update copy warns first', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final actions = FakeActions();
    await tester.pumpWidget(app(sampleView(flagged: true), actions));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-low')), findsNothing);
    await tester.ensureVisible(find.text('Remove now'));
    await tester.tap(find.text('Remove now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('found something to look at'), findsWidgets);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(actions.calls, isEmpty);
    await tester.ensureVisible(find.text('Remove now'));
    await tester.tap(find.text('Remove now'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove').last);
    await tester.pumpAndSettle();
    expect(actions.calls, ['copy']);
  });

  testWidgets('the automatic clear can be turned off', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final actions = FakeActions();
    await tester.pumpWidget(app(sampleView(), actions));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('storage-auto-clear')));
    await tester.tap(find.byKey(const Key('storage-auto-clear')));
    expect(actions.calls, ['auto:false']);
  });
}
