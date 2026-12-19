// The Plus menu's actions per space and tab (Ledger prototype, v12): each
// tab's first actions, every action reachable under More, and nothing one
// space cannot do shown in another.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/home/presentation/plus_menu.dart';

List<String> _ids(Iterable<PlusAction> actions) => [
  for (final a in actions) a.id,
];

void main() {
  final personal = plusMenuFor(SpaceKind.personal);
  final consulting = plusMenuFor(SpaceKind.business, services: true);
  final shop = plusMenuFor(SpaceKind.business);

  test('each tab starts with three or four actions of its own', () {
    expect(_ids(personal.primaryOn('home')), ['expense', 'income', 'budget']);
    expect(_ids(personal.primaryOn('plan')), ['budget', 'item', 'bill']);
    expect(_ids(personal.primaryOn('goals')), ['goal', 'addToGoal', 'debt']);
    expect(_ids(consulting.primaryOn('home')), ['log', 'pay', 'invoice']);
    expect(_ids(consulting.primaryOn('people')), [
      'client',
      'engagement',
      'pay',
    ]);
    expect(_ids(shop.primaryOn('home')), [
      'sell',
      'bought',
      'gotPaid',
      'close',
    ]);
    expect(_ids(shop.primaryOn('stock')), ['item', 'count', 'bought']);
    // A tab with no list of its own takes the space's first actions.
    expect(_ids(personal.primaryOn('money')), ['expense', 'income', 'budget']);
  });

  test('every action is under More exactly once', () {
    for (final spec in [personal, consulting, shop]) {
      final grouped = [
        for (final (_, actions) in spec.groups) ..._ids(actions),
      ];
      expect(grouped.toSet(), spec.actions.keys.toSet());
      expect(grouped, hasLength(grouped.toSet().length));
    }
  });

  test('a space never offers another kind of space\'s actions', () {
    expect(consulting.actions.keys, isNot(contains('sell')));
    expect(shop.actions.keys, isNot(contains('log')));
    expect(personal.actions.keys, isNot(contains('sell')));
    expect(personal.actions.keys, isNot(contains('payYourself')));
  });

  test('import only where statements can be read; paste only when asked', () {
    final noImport = plusMenuFor(SpaceKind.personal, canImport: false);
    expect(noImport.actions.keys, isNot(contains('import')));
    expect(_ids(noImport.primaryOn('activity')), ['expense', 'income']);
    expect([
      for (final (name, _) in noImport.groups) name,
    ], isNot(contains('Records')));
    expect(personal.actions.keys, isNot(contains('paste')));
    expect(
      plusMenuFor(SpaceKind.personal, paste: true).actions.keys,
      contains('paste'),
    );
  });
}
