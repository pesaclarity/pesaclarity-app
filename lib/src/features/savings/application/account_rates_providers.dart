import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/account_rates_repository.dart';
import '../../../domain/savings/account_rate.dart';

/// The rate each savings account earns, by account id, for estimates.
final accountRatesProvider = StreamProvider<Map<int, AccountRate>>(
  (ref) => ref.watch(accountRatesRepositoryProvider).watch(),
);

/// Where the screens set a savings rate (see [AccountRatesRepository]).
final accountRateActionsProvider = Provider<AccountRatesRepository>(
  (ref) => ref.watch(accountRatesRepositoryProvider),
);
