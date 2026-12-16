import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/category_template_repository.dart';
import '../../../domain/categories/category_templates.dart';
import 'payee_providers.dart';

/// Whether Settings › Categories offers the new structure (07): a
/// Personal-style space not on it yet. Re-read when categories change.
final restructureOfferedProvider = FutureProvider<bool>((ref) {
  ref.watch(categoriesProvider);
  return ref.watch(categoryTemplateRepositoryProvider).offered();
});

/// The preview: each change and what it touches.
final restructurePreviewProvider =
    FutureProvider.autoDispose<List<RestructureLine>>((ref) {
      ref.watch(categoriesProvider);
      return ref.watch(categoryTemplateRepositoryProvider).preview();
    });

/// Moves the space to the new structure. Friends and social joins
/// Entertainment only with [mergeFriends].
Future<void> applyRestructure(WidgetRef ref, {required bool mergeFriends}) =>
    ref
        .read(categoryTemplateRepositoryProvider)
        .apply(mergeFriends: mergeFriends);
