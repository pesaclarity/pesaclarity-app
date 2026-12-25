// Audit I4: a shared account's opening carries where it came from, so a
// statement's or the person's opening stays known on every phone. An
// older version never sends it: an opening it changed arrives as not
// known. Synthetic members and records.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/sharing/hlc.dart';
import 'package:pesaclarity/src/domain/sharing/share_merge.dart';
import 'package:pesaclarity/src/domain/sharing/share_model.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';

ShareChange _c(int millis, String field, Object? value) => ShareChange(
  hlc: Hlc(millis, 0, 'phone'),
  entity: ShareEntity.account,
  record: 'acc-1',
  field: field,
  value: value,
  author: 'phone',
);

void main() {
  final insert = _c(1, insertField, {
    'name': 'Cash box',
    'opening': 500000,
    'since': 1767225600,
    openingSourceField: 'statementImported',
  });

  String? sourceOf(List<ShareChange> changes) {
    final log = ShareLog('owner', SpaceKind.household, [insert, ...changes]);
    return accountOpeningSource(
      log,
      'acc-1',
      log.fields(ShareEntity.account, 'acc-1')!,
    );
  }

  test('an insert carries its source', () {
    expect(sourceOf([]), 'statementImported');
  });

  test('an opening changed with its source keeps the source', () {
    expect(
      sourceOf([
        _c(2, 'opening', 600000),
        _c(3, openingSourceField, 'userSet'),
      ]),
      'userSet',
    );
  });

  test('an opening an older version changed after it is not known', () {
    expect(sourceOf([_c(2, 'opening', 600000)]), isNull);
    expect(sourceOf([_c(2, 'since', 1769904000)]), isNull);
  });

  test('a record from an older version has none', () {
    final old = _c(1, insertField, {'name': 'Cash box', 'opening': 500000});
    final log = ShareLog('owner', SpaceKind.household, [old]);
    expect(
      accountOpeningSource(
        log,
        'acc-1',
        log.fields(ShareEntity.account, 'acc-1')!,
      ),
      isNull,
    );
  });

  test('a name it does not know is not a source', () {
    expect(sourceOf([_c(2, openingSourceField, 'fromTheFuture')]), isNull);
  });
}
