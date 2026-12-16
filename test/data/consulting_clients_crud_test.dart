// Clients without a sale or invoice (doc 08 §4 C1-C3): create, edit,
// archive and restore; a KRA PIN already on another client is refused.
// Synthetic names and PINs only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late ConsultingClientsRepository repo;
  final at = DateTime.utc(2026, 12, 1, 9);
  setUp(() {
    db = openTestDatabase();
    repo = ConsultingClientsRepository(db);
  });
  tearDown(() => db.close());

  test('C1: a client is created with no invoice and is listed', () async {
    final id = await repo.createClient(
      const ClientDetails(
        name: '  Kito Labs ',
        kraPin: 'p000000000x',
        email: 'billing@kito.example',
        currency: 'usd',
        dueDays: 30,
      ),
      at: at,
    );
    final [c] = await repo.allClients();
    expect(c.id, id);
    expect(c.name, 'Kito Labs');
    expect(c.kraPin, 'P000000000X');
    expect(c.defaultCurrency, 'USD');
    expect(c.defaultDueDays, 30);
    expect(await db.select(db.invoices).get(), isEmpty);
  });

  test('C2: edit, archive and restore; archived clients are hidden but '
      'kept', () async {
    final id = await repo.createClient(
      const ClientDetails(name: 'Bluebird NGO'),
      at: at,
    );
    await repo.updateClient(
      id,
      const ClientDetails(name: 'Bluebird Trust', phone: '0700000000'),
    );
    expect((await repo.allClients()).single.name, 'Bluebird Trust');
    await repo.archive(id, at: at);
    expect(await repo.allClients(), isEmpty);
    expect((await repo.allClients(archived: true)).single.id, id);
    await repo.restore(id);
    expect((await repo.allClients()).single.archivedAt, isNull);
  });

  test('C3: a KRA PIN already on another client is refused', () async {
    await repo.createClient(
      const ClientDetails(name: 'Acme Ltd', kraPin: 'P051234567Q'),
      at: at,
    );
    expect(
      () => repo.createClient(
        const ClientDetails(name: 'Acme Limited', kraPin: 'P051234567Q'),
        at: at,
      ),
      throwsStateError,
    );
    final other = await repo.createClient(
      const ClientDetails(name: 'Other'),
      at: at,
    );
    expect(
      () => repo.updateClient(
        other,
        const ClientDetails(name: 'Other', kraPin: 'P051234567Q'),
      ),
      throwsStateError,
    );
    expect(
      () => repo.createClient(const ClientDetails(name: ' '), at: at),
      throwsArgumentError,
    );
    expect(await repo.allClients(), hasLength(2));
  });
}
