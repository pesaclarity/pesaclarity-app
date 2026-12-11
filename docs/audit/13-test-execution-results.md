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

## Golden scenario and money_audit results

Re-run on the final `test/money_audit/golden_scenario_test.dart` (commit `2acbd102`), 2026-12-11. No harness change was needed.

| Command | Result |
|---|---|
| `flutter analyze test/money_audit/` | **No issues found** (the 29 issues above were from the in-progress draft). |
| `flutter test test/money_audit/ --reporter expanded` | **25 passed, 8 skipped, 0 failed.** The earlier `TimeoutException` / `ProviderDisposedException` in "Home: money in is the salary, never the loan" no longer happens; it passes. |
| `flutter test test/money_audit/golden_scenario_test.dart --run-skipped` | **7 passed, 8 failed** (15 tests). Every failure is a skipped assertion tagged with its finding; no unskipped test fails. |

Expected vs actual for the skipped assertions (amounts in KES; the test compares minor units, e.g. `2550000` = 25,500.00):

| Test | Skip tag | Expected | Actual | Diff |
|---|---|---|---|---|
| expenses include the loan interest | PF-02 | 25,500 | 25,000 | interest 500 missing |
| net income | PF-02 | 74,500 | 75,000 | +500 |
| Home: money out matches expenses | PF-02 | 25,500 | 25,000 | −500 |
| Plan: spent across categories matches expenses | PF-02 | 25,500 | 25,000 | −500 |
| debt left is the principal only | PF-02 | 10,000 | 9,500 | interest taken off principal |
| net worth | PF-02 | 84,500 | 85,000 | +500 |
| net worth change this month is net income | PF-02, PF-14 | 74,500 | 85,000 | +10,500 (opening 10,000 + interest 500) |
| a loan credited by the bank is not income | PF-01 | 100,000 | 115,000 | loan 15,000 counted as income |

Passing golden assertions: transfer pairing / loan as borrowing, M-Pesa 64,500, bank 30,000, cash 94,500, income 100,000, Home money in 100,000, Insights month agrees with totals.
