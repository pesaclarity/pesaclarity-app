// D-5: one source of truth for withholding clients. Synthetic data.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/documents/invoice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        activeSpaceProvider.overrideWithValue(
          const Space(id: 'sample', name: 'Sample', kind: SpaceKind.business),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('the older list is folded in once, nothing lost', () async {
    final c = container();
    final repo = c.read(appSettingsRepositoryProvider);
    await repo.writeJson(WithholdingClientsController.settingsKey, {
      'names': ['juhudi sacco', 'acme ltd'],
    });
    await repo.writeJson(ClientWithholdingController.settingsKey, {
      'acme ltd': 'onTop',
      'zawadi': 'none',
    });

    final map = await c.read(clientWithholdingProvider.future);
    expect(map, {
      'juhudi sacco': Withholding.deducts,
      'acme ltd': Withholding.onTop,
      'zawadi': Withholding.none,
    });
    expect(await c.read(withholdingClientsProvider.future), {
      'juhudi sacco',
      'acme ltd',
    });
    // The older key is kept as it was.
    expect(
      (await repo.readJson(WithholdingClientsController.settingsKey))?['names'],
      ['juhudi sacco', 'acme ltd'],
    );
  });

  test('a change from Tax lands in the one map and is not undone', () async {
    final c = container();
    final repo = c.read(appSettingsRepositoryProvider);
    await repo.writeJson(WithholdingClientsController.settingsKey, {
      'names': ['juhudi sacco'],
    });
    await c.read(withholdingClientsProvider.future);
    await c
        .read(withholdingClientsProvider.notifier)
        .expect('Juhudi Sacco', withholds: false);

    final again = container();
    expect(await again.read(withholdingClientsProvider.future), isEmpty);
    expect(
      (await again.read(clientWithholdingProvider.future))['juhudi sacco'],
      Withholding.none,
    );
  });
}
