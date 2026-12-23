// A verified Fuliza price list for tests only. Synthetic: no provider
// document backs it. It carries version 1's figures (1% a day, at least
// 1.00 a day) marked verified, to show how daily charges read from
// M-Pesa's figures once a verified list is in force (audit D2, D6).
import 'package:pesaclarity/src/domain/ledger/fuliza_terms.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

final verifiedTestRules = FulizaRules([
  FulizaRuleVersion(
    version: 99,
    effectiveFrom: CalendarDate(1970, 1, 1),
    bands: fulizaRules.versions.first.bands,
    source: 'Test only: synthetic, no provider document.',
    verified: true,
  ),
]);
