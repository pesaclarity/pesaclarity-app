import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_providers.dart';

/// Whether the space holds any loan or debt record, which shows the loan
/// categories (`systemCategoryHidden`).
final hasLoansProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .customSelect(
        'SELECT EXISTS (SELECT 1 FROM debts) AS v',
        readsFrom: {db.debts},
      )
      .watch()
      .map((rows) => rows.single.read<bool>('v'));
});
