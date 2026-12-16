import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/category_template_repository.dart';
import '../../../data/repositories/onboarding_repository.dart';

/// Whether the person has finished onboarding, loaded from the database.
class OnboardingController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref.watch(onboardingRepositoryProvider).isComplete();

  /// Finishes onboarding, after the first scan or once the person chooses
  /// to go on without one.
  Future<void> complete() async {
    await ref.read(onboardingRepositoryProvider).markComplete();
    // A new person starts on the default template (06; approved
    // 2026-12-16): ids and records stay, so it is safe after the first
    // scan. Setup never waits on it failing.
    try {
      await ref.read(categoryTemplateRepositoryProvider).applyToNewSpace();
    } on Object catch (error) {
      debugPrint('The category template could not be applied: $error');
    }
    state = const AsyncData(true);
  }
}

final onboardingControllerProvider =
    AsyncNotifierProvider<OnboardingController, bool>(OnboardingController.new);
