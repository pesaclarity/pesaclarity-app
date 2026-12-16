import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../data/repositories/vendors_repository.dart';
import '../../../domain/consulting/vendor_details.dart';

export '../../../domain/consulting/vendor_details.dart';

/// A vendor as stored.
typedef VendorRow = VendorRecord;

/// A vendor with what the space spent with it, per currency.
class VendorListItem {
  const VendorListItem(this.vendor, this.spent);

  final VendorRecord vendor;
  final Map<String, int> spent;
}

/// Vendors in use, or the archived ones when the argument is true.
final vendorListProvider = FutureProvider.family<List<VendorListItem>, bool>((
  ref,
  archived,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(vendorsRepositoryProvider);
  final spent = await repo.spentByVendor();
  return [
    for (final v in await repo.all(archived: archived))
      VendorListItem(v, spent[v.id] ?? const {}),
  ];
});

/// Saves [details] as a new vendor, or over [id]. Returns the id.
Future<int> saveVendor(WidgetRef ref, VendorDetails details, {int? id}) async {
  final repo = ref.read(vendorsRepositoryProvider);
  final int saved;
  if (id == null) {
    saved = await repo.create(details, at: ref.read(clockProvider)());
  } else {
    await repo.update(id, details);
    saved = id;
  }
  ref.invalidate(vendorListProvider);
  return saved;
}

/// Archives [id], or brings it back when [restore].
Future<void> archiveVendor(
  WidgetRef ref,
  int id, {
  bool restore = false,
}) async {
  final repo = ref.read(vendorsRepositoryProvider);
  if (restore) {
    await repo.restore(id);
  } else {
    await repo.archive(id, at: ref.read(clockProvider)());
  }
  ref.invalidate(vendorListProvider);
}
