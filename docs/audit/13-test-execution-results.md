# 13 — Test execution results (baseline)

## Environment

| Item | Value |
|---|---|
| Checkout | `/home/user/wt-audit`, branch `claude/financial-audit` (from `origin/dev`) |
| Flutter | 3.50.1 (`/home/user/sdk/flutter-3.50.1`), run as root (tool warning only) |
| Machine | Linux 6.18, 4 vCPU, 15 GB RAM, no swap; other audit agents ran builds/tests concurrently |
| Date | 2026-12-11 |
| Codegen | `dart run build_runner build --delete-conflicting-outputs` — OK, 131 s, 2854 outputs. Marker `.build_runner_done` created (untracked). |

## Commands and results

| Command | Result |
|---|---|
| `flutter analyze` | 29 issues (2 errors, 10 warnings, 17 infos), **all in `test/money_audit/golden_scenario_test.dart`**, which another agent was writing at the time (e.g. `inference_failure_on_function_invocation` at :344, `avoid_dynamic_calls` at :346). Zero issues in `lib/` and in every other test file. 124 s. |
| `flutter test test/money_audit/ --reporter expanded` | 24 passed, 8 skipped, 1 failed. Failure: `golden_scenario_test.dart` "golden month: flows ... Home: money in is the salary, never the loan" — `TimeoutException after 0:00:30` then `ProviderDisposedException: FutureProvider<HomePeriodView>(HomePeriod.thisMonth) was disposed during loading state` at `golden_scenario_test.dart:202` (container disposed while the provider was still loading; test-harness issue in the in-progress file, not a product assertion). Skips are tagged `PF-01` / `PF-02` (known defects documented by the money-correctness work). All pre-existing money_audit files (`agent_cash_repair`, `case_totals`, `month_totals`, `space_summary_totals`, `totals_refresh`) passed. |
| `flutter test -j 3` (first full run) | Aborted at ~02:04 with no summary (process terminated while other agents' builds competed for memory). Discarded. |
| `flutter test -j 2 --reporter json` (full suite, 548 test files) | **Exit 0. 4491 passed, 149 skipped, 0 failed.** Wall time 26.5 min. Includes the golden scenario file as it stood at run time (it passed then; it was being edited concurrently). |

## Baseline notes

- `dev` baseline is green: no failing tests and no analyzer findings outside the new audit test file.
- 149 skips include the deliberate `PF-xx` skips in `test/money_audit/golden_scenario_test.dart`; these mark known defects and should become passing tests as fixes land (some are being fixed on `claude/money-correctness`).
- No test calls `JournalRepository.unbalanced()` at runtime paths; it is asserted only in tests (`test/helpers/journal_history.dart:53`, `test/features/sms/wallet_notice_twins_test.dart:238`). See AR-04 in 01-current-architecture.md.
- Full suite needs `-j 2` or less on a 4-vCPU / 15 GB box when other heavy processes run.

## Golden scenario test

`test/money_audit/golden_scenario_test.dart` is added by another agent; its final results (and the fix for the timeout/`ProviderDisposedException` seen above) will be appended here by the lead.
