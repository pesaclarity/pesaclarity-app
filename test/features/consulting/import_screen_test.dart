// Import screen (doc 07 V2): pick a CSV, see the mapping and preview,
// skip a duplicate, commit, then undo. Synthetic data.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/features/consulting/data/import_file_picker.dart';
import 'package:pesaclarity/src/features/consulting/presentation/import_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

class _Picker implements ImportFilePicker {
  _Picker(this.text);

  final String text;

  @override
  Future<PickedTable?> pick() async => PickedTable(
    name: 'clients.csv',
    bytes: Uint8List.fromList(utf8.encode(text)),
  );
}

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 1, 9);
  setUp(() => db = openTestDatabase());

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settleFrames(tester);
  }

  testAppWidgets('V2: pick, preview, skip a duplicate, commit and undo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () =>
          ConsultingClientsRepository(db)
              .createClient(const ClientDetails(name: 'Kito Labs'), at: now),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          importFilePickerProvider.overrideWithValue(
            _Picker('Name,Email\nKito Labs,k@kito.example\nNyota Ltd,\n,x'),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const ImportScreen()),
      ),
    );
    await wait(tester);
    expect(find.text('No imports yet.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-pick')));
    await wait(tester);
    expect(find.byKey(const Key('import-mapping')), findsOneWidget);
    expect(
      find.text('1 new · 1 to merge · 0 skipped · 1 with errors'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('import-toggle-2')));
    await settleFrames(tester);
    expect(
      find.text('1 new · 0 to merge · 1 skipped · 1 with errors'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('import-commit')));
    await wait(tester);
    await wait(tester);
    expect(find.byKey(const Key('import-done')), findsOneWidget);
    final names = await tester.runAsync(
      () async => [for (final c in await db.select(db.clients).get()) c.name],
    );
    expect(names, ['Kito Labs', 'Nyota Ltd']);
    final kito = await tester.runAsync(
      () => (db.select(db.clients)..limit(1)).getSingle(),
    );
    expect(kito!.email, isNull, reason: 'the duplicate was skipped');

    await tester.tap(find.textContaining('Undo').last);
    await wait(tester);
    await wait(tester);
    final left = await tester.runAsync(() => db.select(db.clients).get());
    expect(left!.map((c) => c.name), ['Kito Labs']);
    expect(find.textContaining('undone'), findsOneWidget);
  });
}
