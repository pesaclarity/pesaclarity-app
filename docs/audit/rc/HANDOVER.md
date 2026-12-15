# Release-candidate handover (owner brief §6–§8)

> **Superseded RC.** The owner review at `827a676` asked for four
> corrections. They are on the branch (see "Owner review corrections"
> below), and the new RC commit is **`8e17a71e0e67b39e404b2d557ff78a7909783ac4`**. The sections from "Local
> verification on 54fb30f" down to "CI on 54fb30f" record the earlier RC
> and are kept as history. The corrections section, the Doc 12
> reconciliation and the release verification status below apply to the
> new RC.

## Owner review corrections (new RC `8e17a71e0e67b39e404b2d557ff78a7909783ac4`)

| # | Correction | Commit | Tests |
|---|---|---|---|
| 1 | `TaxObligationsRepository._unfit` no longer accepts any live KES outflow. A payment counts only when it is classified as a tax payment: its category (the person's choice, otherwise the suggestion) is a Tax category or sits under one, or it is paid to KRA by name (payee or counterparty "KRA", "iTax" or "Kenya Revenue Authority", matched as a whole word) or to M-Pesa paybill 572572. The paybill number is KRA's published iTax paybill, and it is not verified from this environment. The schema has no "confirmed tax payment" flag, and a schema change was not allowed, so an allocation by itself is not accepted as the link. Existing allocations are kept. When a payment loses its classification, its allocations stop counting, and the Tax screen lists them under "Allocations to check" with the reason (`tax-allocation-problem-<id>`). They are not dropped silently. The Tax screen only offers Tax-category payments for allocation, so allocations made in the app were already classified. | `9b909a7` | `test/data/tax_obligations_test.dart`: "a KES outflow with no tax classification is refused" (no name, a shop, "Okrabuy" containing "kra", a Food category), "a KES outflow under a Tax category, or paid to KRA, is allocated" (category, name, payee), "to KRA paybill 572572 is allocated; another paybill is not", "loses its tax classification stops counting and is reported". `test/features/tax/tax_test.dart`: the obligations flow then re-files the payment as shopping, and the problem is shown. `tax_obligation_amendments_test.dart`: the fixture payment is now made to KRA. No expected value changed. |
| 2 | `ConsultingJournal.signature()` fingerprinted only billing tables, but `supplierBooks()` reads each linked transaction's date, amount, currency, rate and whether it still exists. The fingerprint now also covers every transaction that a reimbursable expense links to (`linkedTransactionsQuery`). It does not fingerprint the whole transactions table, so each sync does not hash every transaction. In `supplierBooks()`, a deleted payment and a payment edited below the expense amount (same currency) are now posting gaps. Before, they were skipped silently or still posted. | `af89b16` | `test/money_audit/consulting_supplier_transaction_changes_test.dart`. It goes through `JournalRepository.sync`. A changed date moves the entry, and a changed rate changes the KES value in Books and the journal. An amount edited below the expense becomes a gap and its entry is reversed. A deletion through `TransactionEdits.delete` becomes a gap and its entry is reversed. Each change alters the fingerprint. With the fingerprint change reverted, 5 of these tests fail. |
| 3 | The supplier-side conversion used to compute `(1e12 / fxRateMicros).round()` in floating point. It now uses `convertMinorByInverse` (`fx_choice.dart`), which applies one exact BigInt `ratioRound` and minds each currency's minor digits. A zero or negative rate (`InvalidRateError`), an unknown pair (`InvalidCurrencyError`) or a result past 64 bits becomes a posting gap with its reason. It never divides by zero, and it never posts a guessed figure. | `af89b16` | `test/domain/consulting/convert_by_inverse_test.dart` (exact results, half away from zero, JPY/KWD, a case where a float inverse drifts, and zero, negative and overflow refused). The supplier test covers rates of 0, -8000 and 1 millionths (overflow), each a gap, and an extreme valid rate of 7 millionths, converted exactly. The existing USD 263.35 at 7,752 millionths case in `release_gate_books_test.dart` gives the same KES 33,971.88 as before. |
| 4 | Doc 12's original 16 criteria are reconciled against the RC matrix below. | docs | – |

`8e17a71` only sorts an import (`directives_ordering`) in `tax_test.dart`.

## Doc 12 original criteria (1–16) against the RC matrix

The RC matrix (§1–§5 below) answers the owner brief. Doc 12's 16
criteria are older and broader. Some are not met, and they are deferred
here, not marked complete.

| # | Criterion | Status at the new RC | Evidence or reason |
|---|---|---|---|
| 1 | All posted journal entries balance | **Met on synthetic data**; production files deferred | `flush` refuses unbalanced entries. `unbalanced()` is empty after upgrade in `data/journal_guard_migration_test.dart`, `ledger_controls_migration_test.dart` and `loan_interest_space_kind_migration_test.dart`, and in every money_audit Books test. Legacy entries in real user files have not been checked: that needs an anonymised production database (not available here). |
| 2 | Financial totals reconcile across screens | **Partly, deferred** | `money_audit/cross_screen_month_test.dart` and `month_totals_test.dart`. Doc 12 notes that role-only consumers remain, and this was not re-audited for the RC. |
| 3 | Transfers do not inflate income or expenses | **Met** | `money_audit/golden_scenario_test.dart`, `case_totals_test.dart` |
| 4 | Loans, repayments, interest classified | **Partly, deferred** | Golden assertions pass (money_audit). The historical interest reconciliation (N02, doc 15 §A) is approved but not built. |
| 5 | Spending recommendations respect liquidity | **Met** | PF-05/PF-08 tests (doc 12 row 5) |
| 6 | Unknown balances communicated | **Partly, deferred** | On hand shows "incomplete" (`BalanceState.incomplete`). Net worth and available do not yet show "incomplete", and no test asserts it. Not built: a UI change outside this release's scope. |
| 7 | Tax obligations reconcile with payments and credits | **Partly** | Met for TOT and instalment obligations: oldest-first allocation, now limited to classified KRA payments (correction 1); old unpaid stays owed; credit carried; amendments (`data/tax_obligations_test.dart`, `tax_obligation_amendments_test.dart`, `domain/tax/tax_obligation_rules_test.dart`). Deferred: WHT receivable against obligations is not built. VAT and income return dates stay "Verify with KRA" by owner decision. |
| 8 | User data survives migrations | **Met on synthetic data**; production files deferred | `data/upgrade_every_version_test.dart` (every schema 1–86 → 87), `upgrade_balances_test.dart`, `upgrade_safety_test.dart`, `migration_verification_test.dart`. No anonymised production database was available. |
| 9 | Every financial metric traceable | **Not met, deferred** | Reversals carry a reason, and closed periods reproduce (`data/period_close_journal_test.dart`, `money_audit/closed_period_paths_test.dart`). There is no mapping from every metric to one formula and its posted entries, and no test of one. |
| 10 | Engagements managed from client workspaces | **Partly, deferred** | Client workspace, engagements (mockup 20) and projects (schema 87): `features/consulting/client_workspace_test.dart`. The contracts list is not built. |
| 11 | Billable work flows into invoices | **Partly, deferred** | Hours, milestones and reimbursable expenses reach the invoice (`october_acceptance_flow_test.dart`, `features/consulting/expenses_test.dart`). Doc 12's CW-05 and CW-07 remain open. |
| 12 | Payments reconciled without duplicate entry | **Met** | Exact auto-match; one receipt pays several invoices of a client (`release_gate_books_test.dart`); unapply is a reversal with a reason; WHT without a KES certificate amount is shown as a gap (mockup 23, `features/consulting/posting_gaps_test.dart`), and the certificate amount clears it (schema 87). |
| 13 | Client profitability consistent | **Not met, deferred** | Client P&L (invoiced − rebilled − attributed costs, equal on report and client page) is not built. It needs a design and approval. |
| 14 | Common workflows simpler | **Partly, deferred** | The invoice and payment targets are met (doc 12). The new client, expense and free time-entry targets were missed, and no timing study was run for the RC. |
| 15 | Regression tests pass | **Met** | Full `tool/check` on the new RC (below) |
| 16 | Limitations documented | **Met** | This handover ("Known limitations", "Release verification status"), docs 11 and 12 |

## Release verification status (new RC)

| Item | Status | Detail |
|---|---|---|
| Affected suites (`test/money_audit`, `test/data`, `test/features/consulting`, `test/features/tax`, `test/domain/consulting`) | **Done** | 1,035 passed, 0 failed, at `af89b16` |
| `tool/check --fast`, then full `tool/check` | **Done at 8e17a71**: `--fast` all checks passed (73 s, 157 quick tests). Full `tool/check`: **All checks passed (2,401 s)**. Format, analyse, layers, duplication, Shorebird guard, all tests **5,140 passed, 0 failed, 213 skipped** (the same skips as before), accessibility 2,421 passed, and the Pub dependency scan (no issues; Gradle part skipped: no Android SDK). UI flows were not run, because nothing under their paths changed. | |
| CI Check | **Check `tool/check` succeeded** on 8e17a71: https://github.com/pesaclarity/pesaclarity-app/actions/runs/49565426944. On "iOS model test" (https://github.com/pesaclarity/pesaclarity-app/actions/runs/49565426948), "Light for rayo" succeeded, but the job "Models on rayo (iPhone simulator)" was cancelled after 15 minutes with no runner assigned and no step run. It is a runner-queue failure, not a test failure, and the job was re-run. This change touches no iOS or model code. | |
| APK (`test-apk.yml`, dispatched with `force=true` on this branch) | **Success**: https://github.com/pesaclarity/pesaclarity-app/actions/runs/49565448231. Play artifact: https://github.com/pesaclarity/pesaclarity-app/actions/runs/49565448231/artifacts/16892594573. foss artifact: https://github.com/pesaclarity/pesaclarity-app/actions/runs/49565448231/artifacts/16891739669. The APKs are signed with the dev key and are not installed (no device here). | Builds the play and foss flavours and uploads them as artifacts only. Its Releases steps run only for `refs/heads/dev` and release pushes on `main`. It never publishes to Play. Its `website` job asks pesaclarity.github.io to rebuild, with this branch as the ref. |
| Pub OSV scan | **Done against a cached DB; live query blocked** | `osv-scanner scan --lockfile pubspec.lock`: the live query to api.osv.dev is refused by this environment's proxy (HTTP 403). With `--offline-vulnerabilities --download-offline-databases` it found no issues in 190 packages. The local Pub DB is still dated 2026-11-26, so the refresh did not take effect. Re-run with network access before release. |
| Android Gradle dependency scan | **Not done** | `gradle :app:dependencies --configuration playReleaseRuntimeClasspath` failed: Maven Central returned HTTP 429 (Too Many Requests) for the Kotlin Gradle plugin artifacts. There is no Android SDK, and the project has no Gradle lockfiles for OSV-Scanner to read. Needed: a machine with the Android SDK and network to generate the lockfiles (`--write-locks`), then run `osv-scanner --lockfile android/app/gradle.lockfile`. |
| Physical-device acceptance and migration, Maestro flows | **Not done** | No device or emulator here. Needed: install the RC APK over the current Play build on a test phone and run `maestro test` on the flows. |
| Encrypted backup restore with an anonymised production DB | **Not done** | No production data here, and none may be brought in. What exists is synthetic only: `migration_verification_test.dart` (encrypted backup restore, wrong key fails safely) passes in the suite. **It is not a production-database test.** |
| Statutory tax rules | **Unverified** | See Known limitations: the owner's values, not checked against KRA or Kenya Law. KRA paybill 572572, used as payment evidence, is unverified too. |

### Test APK and production data

The test APK and the production app share **the same applicationId,
`com.pesaclarity.app`**. There is no test flavour or `applicationIdSuffix`
(`android/app/build.gradle.kts`: flavours `play` and `foss`, one
`applicationId`). The test APK is signed with the dev keystore
(`DEV_KEYSTORE_*`), and Play builds are signed by Play app signing.
Because the signatures differ, Android refuses to install the test APK
over the Play install. The risk is the workaround: uninstalling the Play
app to install the test APK deletes that phone's encrypted database.
Safe procedure: use a separate test phone or work profile with no
production data, or make an encrypted backup to external storage before
any uninstall. Never test on a phone whose only copy of real data is the
Play install. Build config was not changed. Adding a `.test` suffix would
need an owner decision (Google sign-in client ids are tied to the package
name).


**RC commit (code verified): `54fb30f165fb9a81c4773f940c1d162bbda9931d`**
on `feat/financial-and-consulting-rehabilitation`, PR #618 (into `dev`).
Every result below is from that commit, with Flutter 3.50.1, on 2026-12-15.
Results from earlier commits are not counted. Later commits on the branch
change only `docs/` (this handover and docs 12 and 13). The code verified is
the RC SHA.

Two defects were found on the first pass at `51388b9`. Each was fixed in its
own commit, and every check was then run again from the start on `54fb30f`.

| Commit | Fix |
|---|---|
| `4e2239d` | `perf(ledger): keep the journal duplicate guard on the source index`. The v85 guard trigger's `account_id IS` term made SQLite search `journal_entries` by account, so every posting read every entry of its account. The first sync of the benchmark ledger (20,003 entries) took 33.6 s against a ceiling of 8 s (`test/perf/hot_paths_benchmark_test.dart`). A unary `+` keeps the planner on the source index. The trigger's key and its result are unchanged, and the first sync now takes about 1.5 s. Schema v85 is not released (`dev` is at v70), so there is no file in the field with the slow trigger. |
| `54fb30f` | `test(onboarding): expect no plan items from About you answers`. Commit 06875b6 (owner feedback, doc 13 run 46) stopped About you from saving recurring plan items, but `test/widget/about_you_test.dart` still expected `('Groceries', 20000)` and then hung for its 10-minute timeout. This change does not affect any financial computation or `money_audit` value. |

## Local verification on 54fb30f

All logs are in [`logs/`](logs/). [`logs/commit.txt`](logs/commit.txt) gives the
commit. `tree_status.txt` and `tree_status_after.txt` are empty: no tracked
file was modified before or after the runs.

| Check | Result | Log |
|---|---|---|
| `flutter analyze --fatal-infos --fatal-warnings` | No issues found | [analyze.log](logs/analyze.log) |
| Full `flutter test`, 14 shards by top-level directory, 1200 s each | **5,122 passed, 0 failed, 213 skipped**. android 6, config 9, core 148, data 724, domain 1,625, features 1,575 (+1 skip), money_audit 211, perf 6, routing 144, screenshots 1 (+212 skips), shared 70, theme 51, tool 73, widget 479. `test/fixtures` and `test/helpers` hold no tests. | `logs/test_<dir>.log` |
| `money_audit` on its own | 211 passed, 0 skipped | [money_audit.log](logs/money_audit.log) |
| Full `tool/check` (not `--fast`) | **All checks passed (2,520 s)**: format, analyse, layers, duplication, shorebird guard, all tests (5,122 passed, 213 skipped), accessibility, dependency scan. UI flows were not run, because nothing under the UI flow paths changed. | [tool_check.log](logs/tool_check.log) |
| `tool/accessibility.sh` (screenshot tests at 1, 1.3, 1.5 and 2× text, light, dark and high contrast) | 2,421 passed. **Text contrast 1,060 of 1,060 screens pass** | [accessibility.log](logs/accessibility.log) |
| Screenshot tests (`test/screenshots`, normal run) | 1 passed, 212 skipped by design (see Skips) | [screenshots.log](logs/screenshots.log) |
| Every migration test: `test/data/*migration*`, `upgrade_every_version`, `upgrade_safety`, `upgrade_balances`, `migration_verification` | 170 passed | [migrations.log](logs/migrations.log) |
| End-to-end financial acceptance: `features/consulting/october_acceptance_flow_test`, `money_audit/consulting_october_{acceptance,fixture,repository}_test`, `statement_balances_test`, `closed_period_paths_test`, `adjustments_journal_equivalence_test` | 77 passed | [acceptance.log](logs/acceptance.log) |
| `tool/acceptance_package.sh` (October package regenerated) | 11 passed. The summary JSON and the reconciliation report are byte-identical to the committed files. The PDF differs only in its random document ID, so the committed PDF was kept. | [acceptance_package.log](logs/acceptance_package.log) |
| `flutter build apk --release --flavor play` | **Not possible here**: "No Android SDK found". The signed release APK comes from CI (below). Install is also impossible: there is no device or emulator in this environment. | [build_apk.log](logs/build_apk.log) |
| `flutter pub outdated` | 35 upgradable dependencies are locked to older versions, and 41 have newer versions outside the constraints. None are discontinued or retracted. Direct dependencies behind: cupertino_ui, drift, flutter_local_notifications, flutter_zxing, go_router, http, local_auth(_android), material_ui, pdfrx_engine, sqlite3. These are informational and need no release action. | [pub_outdated.log](logs/pub_outdated.log) |
| Dependency scan (OSV) | Inside `tool/check`: 190 pub packages, **no issues found**, against the local OSV Pub database (cached 2026-11-26). A live query to api.osv.dev is blocked by this environment's network, and the Gradle part was skipped because there is no Android SDK. | [tool_check.log](logs/tool_check.log), [osv.log](logs/osv.log) |
| `dart pub audit` | Not available in this Dart SDK (no `audit` subcommand) | – |
| Secrets grep of the diff since `dev` (merge-base `51d09ec`) | Clean. The only matches are the docs naming the `FIREFLY_URL`/`FIREFLY_TOKEN` variables. No key, keystore, `.env` or credential files were added. | [secrets_grep.log](logs/secrets_grep.log) |

### Skips (213)

| Test | Count | Reason |
|---|---|---|
| `test/features/firefly/firefly_integration_test.dart` "a month arrives, adds up, and sending again changes nothing" | 1 | It needs a real Firefly III server: "Set FIREFLY_URL and FIREFLY_TOKEN to run against a real Firefly III". It is an external service with no credentials here. The Firefly mapping is covered by the unit tests in the same directory. |
| `test/screenshots/*` marketing screenshot tests | 212 | `skip: !generateScreenshots` (`test/screenshots/harness.dart`): they run only from `tool/screenshots.sh` or `tool/accessibility.sh`. All of them ran in the accessibility run above (2,421 passed). |

Steps that were not run, and why:

- the local APK build and install (no Android SDK or device);
- the Gradle dependency scan (no Android SDK);
- the live OSV query (network policy);
- the Maestro UI flows (no device, and no UI flow paths changed).

## CI on 54fb30f

PR #618 was marked ready for review, so `check.yml` runs (it skips drafts).

| Workflow | Run | Result |
|---|---|---|
| Check (`tool/check`, pull_request) | https://github.com/pesaclarity/pesaclarity-app/actions/runs/49544835166 | **success** (tool/check job) |
| APK (`test-apk.yml`, dispatched on the branch) | https://github.com/pesaclarity/pesaclarity-app/actions/runs/49544867375 | **success** (play and foss APKs, dev-key signed; Releases steps skipped) |
| iOS build (`ios-build.yml`, dispatched with `publish=false`, `force=true`) | https://github.com/pesaclarity/pesaclarity-app/actions/runs/49544871116 | **success** (unsigned build; "Put on the test-build release" skipped) |
| iOS model test (pull_request) | https://github.com/pesaclarity/pesaclarity-app/actions/runs/49528860619 | success |

Why the dispatches are safe:

- `test-apk.yml` puts APKs on Releases only for `refs/heads/dev` (the
  test-build release) or a release push on `main`. On this branch it only
  uploads artifacts.
- Its `website` job still asks pesaclarity.github.io to rebuild, with this
  branch as the ref. That publishes nothing to Play and does not touch the
  test-build release.
- `ios-build.yml` uploads to the test-build release only when
  `inputs.publish` is true, and it was dispatched with false.
- `release-play` and `release-please` were not run.

**RC APK:** the signed (dev key) play APK, artifact `pesaclarity-0.5.25-feat-financial-and-consulting-rehabilitation.244-54fb30f-play` (46 MB, 30-day retention), https://github.com/pesaclarity/pesaclarity-app/actions/runs/49544867375/artifacts/16881908756. foss: https://github.com/pesaclarity/pesaclarity-app/actions/runs/49544867375/artifacts/16881828630. It is linked, not downloaded: too large for the repository. Not installed: no device here; install with `tool/install_app.sh <apk>` per RELEASING.md.

## Acceptance matrix (owner brief §1–§5)

All evidence is at commit `54fb30f`. The logs are in [`logs/`](logs/).

### §1 Financial correctness

| Criterion | Evidence (test) | Log | Status |
|---|---|---|---|
| Minor units throughout Books, incl. JPY, KWD, third-currency settlements | `money_audit/consulting_minor_units_test.dart`; `domain/books/consulting_minor_units_test.dart`; `money_audit/release_gate_books_test.dart` "JPY invoice settled in KWD: Books and settlement agree" | test_money_audit, test_domain | Met |
| Complete accounting dependency tracking instead of journal fingerprints | `money_audit/consulting_journal_dependencies_test.dart` (payment amount, write-off, base currency and space kind are dependencies; unchanged gives the same signature) | test_money_audit | Met |
| Consistent carrying-value allocation for mixed-rate invoices | `money_audit/consulting_fx_precision_test.dart`, `consulting_books_journal_test.dart`, `release_gate_books_test.dart` "EUR credit applied to a EUR invoice at another rate" | test_money_audit | Met |
| Same-currency foreign invoice settlement valuation | `money_audit/consulting_october_acceptance_test.dart` "Paid in EUR", realised FX 0.00; `consulting_books_posting_test.dart` | acceptance | Met |
| Posting gaps surfaced in Books and on affected invoices | `release_gate_books_test.dart` "posting gaps collected"; `features/consulting/posting_gaps_test.dart` (mockup 23 A/B/C) | test_money_audit, test_features | Met |
| Historical classification after matching, unlinking and reversal | `release_gate_books_test.dart` "classification after matching, unlinking and reversal" | test_money_audit | Met |
| Tax payment allocations validated against canonical transactions | `data/tax_obligations_test.dart`, `domain/tax/tax_obligation_rules_test.dart` | test_data, test_domain | Met |
| Reimbursement from supplier payment through issue and settlement | `release_gate_books_test.dart` "reimbursement end to end" and "across currencies" (USD 263.35 paid, EUR 249.39 recovered) | test_money_audit | Met |
| Auditable tax obligation amendments | `data/tax_obligation_amendments_test.dart`; schema 86 in migrations | test_data, migrations | Met |
| Complete multi-invoice payment allocation | `release_gate_books_test.dart` "one receipt pays two invoices…, atomically", "beyond the receipt: refused", "another client cannot share the receipt" | test_money_audit | Met |
| Foreign-currency client credits, refunds, monetary asset valuation | `release_gate_books_test.dart` (EUR credit), `domain/ledger/exchange_cost_test.dart`, `domain/books/journal_exchange_test.dart` | test_money_audit, test_domain | Met |

### §2 Ledger integrity

| Criterion | Evidence | Log | Status |
|---|---|---|---|
| Event-level duplicate posting protection | `data/journal_guard_migration_test.dart`, `data/journal_sync_test.dart`, guard in `lib/src/data/repositories/journal_guard.dart` (v82 and v85). Performance: `perf/hot_paths_benchmark_test.dart` | migrations, test_data, test_perf | Met |
| Entries with null memos are covered | `data/null_memo_guard_migration_test.dart` (v85) | migrations | Met |
| Visible remediation where duplicates block the guard | `migration_verification_test.dart` "journal duplicates…"; `features/balances/data_health_test.dart` | migrations, test_features | Met |
| Closed-period integrity on every mutation path | `money_audit/closed_period_paths_test.dart` (15 paths); `data/period_close_journal_test.dart` | acceptance, test_data | Met |
| Actual statement balances asserted | `money_audit/statement_balances_test.dart`; `adjustments_journal_equivalence_test.dart` | acceptance | Met |

### §3 Fiscal

| Criterion | Evidence | Log | Status |
|---|---|---|---|
| Owner values: TOT 1.5%, KES 1M–25M, professional fees excluded; resident professional WHT 5%, none at KES 24,000 or below; VAT 16%, registration at KES 5M | `domain/tax/kenyan_rules_test.dart` ("pack holds the owner-verified values", "TOT: above KES 1M up to KES 25M, never professional fees", "resident professional WHT: 5%…", "VAT: 16%…") | test_domain | Met (owner-supplied, see Limitations) |
| Effective dates, exceptions, classifications | `kenyan_rules_test.dart` "every rule is dated, versioned, sourced and unverified", "a rule does not reach back before its date", "consultancy and professional income are not under TOT" | test_domain | Met |
| TOT eligibility, VAT, instalment, ordinary income tax obligations | `domain/tax/tax_obligation_rules_test.dart` "instalments: pack dates, shares sum to the year tax"; `data/tax_obligations_test.dart` | test_domain, test_data | Met |
| Statutory currency conversion | `domain/tax/tax_kes_conversion_test.dart`; `data/tax_kes_columns_migration_test.dart` | test_domain, migrations | Met |

### §4 Product acceptance (October fixture)

| Criterion | Evidence | Log | Status |
|---|---|---|---|
| 176 h, 22 days, three projects, EUR 60/day, EUR 1,320 fees, USD 263.35 expenses, EUR 249.39 reimbursement, EUR 1,569.39 total, EUR/KES 147.34, KES 231,233.92 | `money_audit/consulting_october_fixture_test.dart`, `consulting_october_acceptance_test.dart`; [reconciliation report](../acceptance/october-reconciliation.md) | acceptance, acceptance_package | Met |
| Through UI, persistence, PDF, Books, settlement and reporting | `features/consulting/october_acceptance_flow_test.dart`; `consulting_october_repository_test.dart`; `money_audit/consulting_package_test.dart`; [invoice package](../acceptance/october-invoice-package.pdf), [summary](../acceptance/october-invoice-summary.json) | acceptance | Met |
| Consultant controls rates; online rates optional | `consulting_october_acceptance_test.dart` "online rates are optional; the consultant rate wins"; `money_audit/consulting_fx_rates_test.dart` | acceptance_package, test_money_audit | Met |
| Remaining approved Personal and Consulting workflows | Mockups 01–25 built (doc 12); screen tests in `test/features/consulting`, `test/features/plan`, `test/features/tax`; [screenshots](../screenshots/) | test_features, accessibility | Met |

### §5 Migration

| Criterion | Evidence | Log | Status |
|---|---|---|---|
| Every shipped schema 1–86 → 87 (final) | `data/upgrade_every_version_test.dart` | migrations | Met |
| Upgrade failure, interruption, encrypted backup restore, insufficient storage, existing duplicates, legacy invoices, newer file | `data/migration_verification_test.dart`, `upgrade_safety_test.dart`; [migration report](../migration-verification.md) | migrations | Met |
| Historical balance preservation | `data/upgrade_balances_test.dart`, `upgrade_every_version_test.dart` | migrations | Met |
| Rollback documented; no promise of in-place downgrade | RELEASING.md §7 | – | Met |

## Deliverables

- Migration report: [docs/audit/migration-verification.md](../migration-verification.md)
- Sample invoice package: [october-invoice-package.pdf](../acceptance/october-invoice-package.pdf), [october-invoice-summary.json](../acceptance/october-invoice-summary.json)
- Reconciliation report: [october-reconciliation.md](../acceptance/october-reconciliation.md)
- Screenshots: [docs/audit/screenshots/](../screenshots/) (40 screens), approved mockups in [docs/audit/mockups/](../mockups/)
- RC APK: see CI above
- Acceptance criteria: [doc 12](../12-acceptance-criteria.md). Run log: [doc 13](../13-test-execution-results.md), run RC.

## Security review

| Item | Result |
|---|---|
| Secrets in the diff since `dev` | none ([secrets_grep.log](logs/secrets_grep.log)) |
| Pub advisories (OSV, local DB) | none of 190 packages |
| Gradle advisories | not scanned here (no Android SDK); CI builds with the pinned Gradle dependencies |
| Android permissions | `test/android/manifest_permissions_test.dart` passed (only the allowed permissions; flavour manifests add none) |
| Screen capture block | `test/android/screen_capture_channel_test.dart` passed |
| Encrypted backup: wrong key fails safely, no file changed | `migration_verification_test.dart` "the wrong key fails safely" |
| Test data | synthetic only (AGENTS.md) |

## Known limitations

- **The KRA pages were not fetched.** The fiscal values (TOT, WHT, VAT and
  thresholds) are the owner's values from the brief, held in the rule pack
  as owner-verified. They have not been checked against kra.go.ke or
  kenyalaw.org from this environment.
- **Dates for VAT and income tax show "Verify with KRA"** in the app (Tax
  centre, obligations and invoices). Filing dates and instalment dates come
  from the pack and are not authoritative.
- **The `tax.filed.<id>` app settings are still written** next to the schema
  87 `kra_acknowledgement` and `filed_at` columns. They are kept until the
  migration is verified on real files. Removing them is a later change.
- These were skipped or not run here: one Firefly integration test (needs
  a server); the local APK build and install, the Gradle dependency scan,
  the live OSV query and the Maestro UI flows (environment). See the
  sections above.
- Existing databases get Begging only through the v83 step. Recurring items
  that About you saved before 06875b6 are kept (doc 13 run 46).

## Release and rollback

The release steps are in [RELEASING.md](../../../RELEASING.md) §1–§6. Rollback
is in **RELEASING.md §7**: halt the rollout, ship a fix forward, or restore a
pre-upgrade encrypted backup. In-place schema downgrade is not supported.
Nothing here has been merged or released. PR #618 waits for the owner's
explicit approval.
