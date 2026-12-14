# 13 — Test execution results

Evidence in this file comes only from the runs recorded here, on branch
`feat/financial-and-consulting-rehabilitation`. The earlier baseline
(`claude/financial-audit`, 2026-12-11: 4491 passed, 149 skipped) is
superseded and no longer quoted as evidence.

## Run 1 — branch start (before any code change)

| Item | Value |
|---|---|
| Commit | `c794535420c4d270d4fe3b6d05ec5e06aa158711` (origin/dev `51d09ec` + AGENTS.md + mockups; no code change) |
| Date | 2026-12-14 |
| OS | Linux 6.18.44 (x86_64), run as root (Flutter prints a warning only) |
| Flutter / Dart | Flutter 3.50.1 stable (framework `ae9b586f34`, engine `51379e6df4`), Dart 3.14.0, DevTools 2.61.0 |
| Codegen | `dart run build_runner build --delete-conflicting-outputs`: OK, 155 s, 2903 outputs (generated files are git-ignored) |

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** (exit 0) |
| `flutter test --reporter json` (whole suite) | Exit 0. **4559 passed, 0 failed, 141 skipped** (counted from the JSON `testDone` events, hidden setup/teardown events excluded) |
| `flutter test test/money_audit/` | **37 passed, 0 failed, 0 skipped** ("All tests passed!"). No finding-tagged skips remain in `test/money_audit/`. |
| `tool/check --fast` | **All checks passed** (72 s): format, analyse, layers ("No new breaks of the dependency rule; 13 old ones left"), duplication ("1105 duplicated lines of 153560 (0.7%), in 40 repeated blocks. That is the budget."), Shorebird guard, quick tests 156 passed |
| `tool/accessibility.sh` | **2041 passed, 0 failed** (920 s); "Text contrast: 880 of 880 screens pass" |

### Skipped tests (141)

| Count | File | Reason |
|---|---|---|
| 140 | `test/screenshots/*_screens_test.dart` (14 files: your_year 32, business 18, personal 16, ask 14, profile_photo 12, engagement 10, split 8, subcategories 6, currency 6, contract 6, invoice_payment 4, my_plan 4, support 2, spaces 2) | Marketing screenshot goldens; skipped in the plain suite and run by `tool/accessibility.sh` (see its row) |
| 1 | `test/features/firefly/firefly_integration_test.dart` "a month arrives, adds up, and sending again changes nothing" | "Set FIREFLY_URL and FIREFLY_TOKEN to run against a real Firefly III" (external service) |

No failures.

## Run 2 — end of Phase 1 work and the October fixture

Commit `53311b25d9e31517ba2dcf6e866b0841fdd85537` (all Phase 1 code and
docs 14–16), 2026-12-14, same environment as run 1.

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** (exit 0) |
| `flutter test --reporter json` | Exit 0. **4599 passed, 0 failed, 141 skipped** (+40 new tests; same 141 skips as run 1: 140 screenshot goldens run by the accessibility check, 1 Firefly test needing a live server) |
| `flutter test test/money_audit/` | **52 passed, 0 failed, 0 skipped** (37 + 15 in `consulting_october_fixture_test.dart`) |
| `tool/check --fast` | **All checks passed** (80 s): layers "13 old ones left" (unchanged), duplication "1105 duplicated lines of 154188 ... That is the budget." (unchanged), quick tests 156 passed |
| `tool/accessibility.sh` | **2041 passed, 0 failed**; "Text contrast: 880 of 880 screens pass" |

No failures. Golden expected values in `test/money_audit/` were not
changed; no existing test expectation was changed.
