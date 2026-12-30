import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/database/space_databases.dart';
import '../../../data/repositories/account_owners_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../domain/accounts/mpesa_lines.dart';
import '../../../domain/spaces/account_ownership.dart';
import '../../../domain/spaces/line_routing.dart';
import '../../../domain/spaces/space.dart';
import '../../accounts/application/mpesa_lines_providers.dart';
import 'routing_providers.dart';

/// Where Personal keeps which spaces' accounts were recorded as their own
/// (D-24): `{"spaces": [ids]}`.
const existingOwnersKey = 'ownership.existingRecorded';

/// Who owns each account (D-22), in Personal's database.
final accountOwnersRepositoryProvider = Provider<AccountOwnersRepository>(
  (ref) => AccountOwnersRepository(ref.watch(mainDatabaseProvider)),
);

/// Every account's owner, by identity.
final accountOwnersProvider =
    StreamProvider<Map<AccountIdentity, AccountOwner>>(
      (ref) => ref.watch(accountOwnersRepositoryProvider).watch(),
    );

/// Records once who owned each account before ownership was kept
/// ([existingOwners], D-24): every account of every space as its space's,
/// so nothing moves and nobody is asked. A space whose database cannot be
/// opened is tried again next time; one recorded is not read again, and
/// what was kept before is never overwritten. Returns how many owners it
/// kept.
Future<int> recordExistingOwners({
  required AccountOwnersRepository owners,
  required AppSettingsRepository settings,
  required List<Space> spaces,
  required Future<(AppDatabase, bool)> Function(String spaceId) open,
  required MpesaLines lines,
  required RoutingRules rules,
  required DateTime now,
}) async {
  final raw = (await settings.readJson(existingOwnersKey))?['spaces'];
  final done = <String>{
    if (raw is List)
      for (final id in raw)
        if (id is String) id,
  };
  final waiting = [
    for (final s in spaces)
      if (!done.contains(s.id)) s,
  ];
  if (waiting.isEmpty) return 0;
  final accountsBySpace = <String, List<AccountFacts>>{};
  for (final space in waiting) {
    try {
      final (db, close) = await open(space.id);
      try {
        accountsBySpace[space.id] = [
          for (final a in await db.select(db.accounts).get())
            (
              institutionId: a.institutionId,
              reference: a.reference,
              product: a.product,
              type: a.type,
            ),
        ];
      } finally {
        if (close) await db.close();
      }
    } on Object catch (error) {
      if (kDebugMode) debugPrint('Reading ${space.id} accounts failed: $error');
    }
  }
  var kept = 0;
  for (final owner in existingOwners(
    lines: [for (final l in lines.lines) (l.id, l.spaceId, l.sharedWith)],
    shared: rules.sharedLines,
    channels: {
      for (final MapEntry(:key, :value) in rules.channels.entries)
        key: (value.numbers, value.pochiSpaceId),
    },
    spaces: spaces,
    accountsBySpace: accountsBySpace,
  )) {
    if (await owners.keepIfNew(owner, at: now)) kept++;
  }
  await settings.writeJson(existingOwnersKey, {
    'spaces': [...done, ...accountsBySpace.keys]..sort(),
  });
  return kept;
}

/// Records an owner for each account in [spaceId]'s database [db] that has
/// none (D-24): in a business, the business's; in Personal, nobody's yet
/// unless a line, a shared institution, a till, a paybill or a Pochi names
/// it. Runs only once the first pass has recorded that space. Returns how
/// many it kept.
Future<int> recordFoundOwners({
  required AccountOwnersRepository owners,
  required AppSettingsRepository settings,
  required List<Space> spaces,
  required String spaceId,
  required AppDatabase db,
  required MpesaLines lines,
  required RoutingRules rules,
  required DateTime now,
}) async {
  final raw = (await settings.readJson(existingOwnersKey))?['spaces'];
  if (raw is! List || !raw.contains(spaceId)) return 0;
  final known = await owners.all();
  final found = <AccountFacts>[];
  for (final a in await db.select(db.accounts).get()) {
    final identity = identityOfAccount(
      institutionId: a.institutionId,
      reference: a.reference,
      product: a.product,
      type: a.type,
    );
    if (identity == null || known.containsKey(identity)) continue;
    found.add((
      institutionId: a.institutionId,
      reference: a.reference,
      product: a.product,
      type: a.type,
    ));
  }
  if (found.isEmpty) return 0;
  var kept = 0;
  for (final owner in existingOwners(
    lines: [for (final l in lines.lines) (l.id, l.spaceId, l.sharedWith)],
    shared: rules.sharedLines,
    channels: {
      for (final MapEntry(:key, :value) in rules.channels.entries)
        key: (value.numbers, value.pochiSpaceId),
    },
    spaces: spaces,
    accountsBySpace: {spaceId: found},
    found: true,
  )) {
    if (known.containsKey(owner.identity)) continue;
    if (await owners.keepIfNew(owner, at: now)) kept++;
  }
  return kept;
}

/// Runs [recordExistingOwners] for this phone's spaces.
final recordExistingOwnersProvider = Provider<Future<int> Function()>(
  (ref) => () async {
    final spaces = ref.read(spaceDatabasesProvider);
    return recordExistingOwners(
      owners: ref.read(accountOwnersRepositoryProvider),
      settings: ref.read(mainSettingsRepositoryProvider),
      spaces: await spaces.listed(),
      open: spaces.open,
      lines: await ref.read(mpesaLinesProvider.future),
      rules: await ref.read(routingRulesProvider.future),
      now: ref.read(clockProvider)(),
    );
  },
);

/// Runs [recordFoundOwners] for the open space.
final recordFoundOwnersProvider = Provider<Future<int> Function()>(
  (ref) =>
      () async => recordFoundOwners(
        owners: ref.read(accountOwnersRepositoryProvider),
        settings: ref.read(mainSettingsRepositoryProvider),
        spaces: await ref.read(spaceDatabasesProvider).listed(),
        spaceId: ref.read(activeSpaceIdProvider),
        db: ref.read(appDatabaseProvider),
        lines: await ref.read(mpesaLinesProvider.future),
        rules: await ref.read(routingRulesProvider.future),
        now: ref.read(clockProvider)(),
      ),
);
