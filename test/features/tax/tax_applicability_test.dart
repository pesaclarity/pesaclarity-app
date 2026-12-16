// Not everyone owes tax (owner decision 2026-12-15): a student or a
// Personal-only person sees no tax unless they turn it on; a consultant's
// or seller's business space shows it. Synthetic data.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/tax/tax_estimate.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_payments.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  ProviderContainer container(SpaceKind kind) {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        activeSpaceProvider.overrideWithValue(
          kind == SpaceKind.personal
              ? Space.personal
              : Space(id: 'sample', name: 'Sample space', kind: kind),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<bool> applies(ProviderContainer c) async {
    await c.read(taxSettingsProvider.future);
    return c.read(taxAppliesProvider);
  }

  test('the rule: business always, anything else only when turned on', () {
    for (final kind in SpaceKind.values) {
      expect(
        taxApplies(kind, const TaxSettings()),
        kind == SpaceKind.business,
        reason: kind.name,
      );
      expect(taxApplies(kind, const TaxSettings(optedIn: true)), isTrue);
    }
  });

  test('student or Personal-only: no tax anywhere', () async {
    final c = container(SpaceKind.personal);
    expect(c.read(taxAppliesProvider), isFalse, reason: 'while loading');
    expect(await applies(c), isFalse);
    expect(c.read(missingCertificatesProvider), 0);
  });

  test('a consultant (business space): tax shows', () async {
    expect(await applies(container(SpaceKind.business)), isTrue);
  });

  test('someone who turns it on: tax shows, and stays on', () async {
    final c = container(SpaceKind.personal);
    expect(await applies(c), isFalse);
    await c
        .read(taxSettingsProvider.notifier)
        .save(const TaxSettings().copyWith(optedIn: true));
    expect(c.read(taxAppliesProvider), isTrue);
    final again = container(SpaceKind.personal);
    expect(await applies(again), isTrue, reason: 'kept in the settings');
    expect(
      TaxSettings.fromJson(const TaxSettings(optedIn: true).toJson()).optedIn,
      isTrue,
    );
    expect(const TaxSettings().toJson().containsKey('optedIn'), isFalse);
  });

  group('D-1 tax computation default', () {
    test('a space with an explicit choice follows it, business too', () {
      for (final kind in SpaceKind.values) {
        expect(
          taxApplies(kind, const TaxSettings(decided: true)),
          isFalse,
          reason: kind.name,
        );
      }
    });

    test('an existing business space is written as on, once', () async {
      final c = container(SpaceKind.business);
      final s = await c.read(taxSettingsProvider.future);
      expect(s.optedIn, isTrue);
      expect(s.decided, isTrue);
      expect(s.optedInOn, isNotNull);
      // Read again: the stored choice is kept, not rewritten.
      final again = await container(SpaceKind.business)
          .read(taxSettingsProvider.future);
      expect(again.optedInOn, s.optedInOn);
    });

    test('a new space, business included, starts off', () async {
      final c = container(SpaceKind.business);
      await TaxSettingsController.startOff(
        c.read(appSettingsRepositoryProvider),
      );
      expect(await applies(c), isFalse);
    });

    test('turning it off keeps the choice and deletes nothing', () async {
      final c = container(SpaceKind.business);
      final s = await c.read(taxSettingsProvider.future);
      await c
          .read(taxSettingsProvider.notifier)
          .save(s.copyWith(optedIn: false));
      expect(await applies(container(SpaceKind.business)), isFalse);
      final rows = await db.customSelect('SELECT key FROM app_settings').get();
      expect(rows.map((r) => r.read<String>('key')), contains('tax.settings'));
    });
  });
}
