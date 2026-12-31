import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/account_rates_repository.dart';
import '../../../domain/savings/account_rate.dart';
import '../../../domain/savings/rate_history.dart';

/// The rate each savings account earns, by account id, for estimates.
final accountRatesProvider = StreamProvider<Map<int, AccountRate>>(
  (ref) => ref.watch(accountRatesRepositoryProvider).watch(),
);

/// Each savings account's rates by the day they applied from, by account
/// id, for estimates at each day's rate (R-10, D-25).
final accountRateHistoryProvider = StreamProvider<Map<int, RateSchedule>>(
  (ref) => ref.watch(accountRatesRepositoryProvider).watchHistory(),
);

/// Where the screens set a savings rate (see [AccountRatesRepository]).
final accountRateActionsProvider = Provider<AccountRatesRepository>(
  (ref) => ref.watch(accountRatesRepositoryProvider),
);
