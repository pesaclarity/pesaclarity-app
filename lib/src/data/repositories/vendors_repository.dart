import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/consulting/contact_fields.dart';
import '../../domain/consulting/vendor_details.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Vendors (version 88, doc 07 V1): the suppliers a business pays. A
/// reimbursable expense keeps the supplier name it was written with;
/// linking it to a vendor only sets `vendor_id`.
class VendorsRepository {
  VendorsRepository(this._db);

  final AppDatabase _db;

  /// Vendors by name; archived ones only when [archived].
  Future<List<VendorRecord>> all({bool archived = false}) =>
      (_db.select(_db.vendors)
            ..where(
              (v) =>
                  archived ? v.archivedAt.isNotNull() : v.archivedAt.isNull(),
            )
            ..orderBy([(v) => OrderingTerm.asc(v.name)]))
          .get();

  Future<VendorRecord?> byId(int id) => (_db.select(
    _db.vendors,
  )..where((v) => v.id.equals(id))).getSingleOrNull();

  /// Adds a vendor. A KRA PIN already on another vendor is refused.
  Future<int> create(VendorDetails details, {required DateTime at}) =>
      _db.transaction(() async {
        final fields = await _fields(details, null);
        return _db
            .into(_db.vendors)
            .insert(fields.copyWith(createdAt: Value(at)));
      });

  /// Edits [id]'s details. Expenses keep the supplier name written on them.
  Future<void> update(int id, VendorDetails details) =>
      _db.transaction(() async {
        final fields = await _fields(details, id);
        await (_db.update(
          _db.vendors,
        )..where((v) => v.id.equals(id))).write(fields);
      });

  /// Hides [id] from lists; linked expenses keep the link.
  Future<void> archive(int id, {required DateTime at}) =>
      (_db.update(_db.vendors)..where((v) => v.id.equals(id))).write(
        VendorsCompanion(archivedAt: Value(at)),
      );

  /// Brings an archived vendor back.
  Future<void> restore(int id) =>
      (_db.update(_db.vendors)..where((v) => v.id.equals(id))).write(
        const VendorsCompanion(archivedAt: Value(null)),
      );

  /// Links reimbursable expense [expenseId] to [vendorId], or unlinks it
  /// when null. Nothing else on the expense changes.
  Future<void> linkExpense(int expenseId, int? vendorId) =>
      (_db.update(_db.reimbursableExpenses)
            ..where((e) => e.id.equals(expenseId)))
          .write(ReimbursableExpensesCompanion(vendorId: Value(vendorId)));

  /// Spending linked to each vendor, per currency, in minor units.
  Future<Map<int, Map<String, int>>> spentByVendor() async {
    final rows = await _db
        .customSelect(
          'SELECT vendor_id, currency, SUM(amount_minor) AS total '
          'FROM reimbursable_expenses WHERE vendor_id IS NOT NULL '
          'GROUP BY vendor_id, currency',
          readsFrom: {_db.reimbursableExpenses},
        )
        .get();
    final out = <int, Map<String, int>>{};
    for (final r in rows) {
      (out[r.read<int>('vendor_id')] ??= {})[r.read<String>('currency')] = r
          .read<int>('total');
    }
    return out;
  }

  Future<VendorsCompanion> _fields(VendorDetails d, int? self) async {
    final pin = ContactFields.kraPin(d.kraPin);
    if (pin != null) {
      final query = _db.select(_db.vendors)..where((v) => v.kraPin.equals(pin));
      if (self != null) query.where((v) => v.id.equals(self).not());
      final other = await query.getSingleOrNull();
      if (other != null) throw StateError('PIN already on ${other.name}');
    }
    return VendorsCompanion(
      name: Value(ContactFields.name(d.name)),
      kind: Value(d.kind?.name),
      kraPin: Value(pin),
      email: Value(ContactFields.blank(d.email)),
      phone: Value(ContactFields.blank(d.phone)),
      website: Value(ContactFields.blank(d.website)),
      defaultCurrency: Value(ContactFields.currency(d.currency)),
      notes: Value(ContactFields.blank(d.notes)),
    );
  }
}

final vendorsRepositoryProvider = Provider<VendorsRepository>(
  (ref) => VendorsRepository(ref.watch(appDatabaseProvider)),
);
