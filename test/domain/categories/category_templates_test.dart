// D-T: the template keeps every categoriser key and stays two levels.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/categories/category_templates.dart';
import 'package:pesaclarity/src/domain/categories/default_categories.dart';

void main() {
  test('every v3 key but Friends and social has a place', () {
    final keys = {for (final t in personalTemplate) t.key};
    for (final seed in defaultCategories) {
      if (seed.key == friendsSocialKey) continue;
      expect(keys, contains(seed.key), reason: seed.key);
    }
    expect(keys, contains(categoryLabelAliases[friendsSocialKey]));
  });

  test('two levels at most, parents first, names unique', () {
    final seen = <String>{};
    final parents = {
      for (final t in personalTemplate)
        if (t.parent == null) t.key,
    };
    for (final t in personalTemplate) {
      if (t.parent != null) {
        expect(seen, contains(t.parent), reason: t.key);
        expect(parents, contains(t.parent), reason: t.key);
      }
      seen.add(t.key);
    }
    final names = personalTemplate.map((t) => t.name.toLowerCase()).toList();
    expect(names.toSet().length, names.length);
  });

  test('Begging is its own top-level Personal category', () {
    final begging = personalTemplate.singleWhere((t) => t.key == 'begging');
    expect(begging.parent, isNull);
    expect(begging.name, 'Begging');
  });
}
