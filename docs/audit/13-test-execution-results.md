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

## Run 3 — consulting schema, repository and exchange rates

Branch working tree before commit, 2026-12-14, same environment.

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test --reporter json` | **4623 passed, 1 failed, 141 skipped**; the failure was the version-55 migration test, whose downgrade left the new `hour_entries.contract_id` pointing at the dropped `contracts` table (test set-up, not behaviour). The set-up now drops that column too; `test/data/app_database_test.dart` then **78 passed, 0 failed**. No expected values changed apart from the schema version number (70 → 79) |
| `flutter test test/money_audit/ test/data/consulting_billing_migration_test.dart` | **77 passed, 0 failed** (October fixture end to end against the database: 7; exchange rates and receiving currencies: 15; migration from v70 and v60, rerun, guards: 4) |
| `tool/check --fast` | **All checks passed** (63 s): layers "13 old ones left" (unchanged), duplication "1105 duplicated lines ... 40 repeated blocks" (at budget, unchanged) |
| `tool/accessibility.sh` | Not run: no screen changed in this checkpoint |

## Run 4 — checkpoint 3, invoice PDF and package

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/money_audit test/features/invoices test/features/documents` | **111 passed, 0 failed** (new: `consulting_package_test.dart`, 4) |
| `tool/check --fast` | **All checks passed** (72 s); layers 13, duplication 1105 (budget) |
| `tool/accessibility.sh` | Not run: no screen changed |

## Run 5 — upgrade safety

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/data/` | **533 passed, 0 failed** (upgrade inside one transaction) |
| `flutter test test/data/upgrade_safety_test.dart test/features/app_status/` | **16 passed, 0 failed** (copy rules, rollback, retry, raw export, post-upgrade checks, failure screen) |
| `flutter test test/data/upgrade_every_version_test.dart` | **78 passed, 0 failed** (every shipped version 1–78 upgrades to 79 with balances, counts and journal unchanged) |
| `tool/check --fast` | **All checks passed** (147 s); layers 13, duplication 1105 (budget) |
| `tool/accessibility.sh` | **2051 passed; text contrast 884 of 884 screens pass** (includes the new upgrade-failed screen) |

## Run 6 — Profile › Storage

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/domain/storage test/features/storage test/features/profile test/routing test/features/ask` | **341 passed, 0 failed** |
| `flutter test test/features/backup` | **64 passed, 0 failed** (free-space lookup that fails never blocks a backup) |
| `tool/check --fast` | **All checks passed** (91 s); layers 13, duplication 1105 (budget) |
| `tool/accessibility.sh` | **2061 passed; text contrast 892 of 892 screens pass** (includes storage, clear sheet) |

## Run 7 — independent review fixes (items 1–7) at 4857b15

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test` (full suite) | **4761 passed, 141 skipped, 0 failed**. The previous full run (before 2dbd8dc) had 5 failures in app-lock / setup-after-unlock / look tests: the automatic cache clear opened the database before unlock; fixed in 2dbd8dc |
| `flutter test test/money_audit` | **102 passed, 0 failed** (new: `consulting_as_at_test.dart` 8, `consulting_rate_parsing_test.dart`, `consulting_fx_precision_test.dart`) |
| `flutter test test/domain/money` | **3 passed** (run-time money checks) |
| `tool/check --fast` | **All checks passed** (86 s); layers 13, duplication 1105 (budget; one new repeat removed in 4857b15) |
| `tool/accessibility.sh` | Not run: no screen changed |

Expected values changed, both authorised by the review: "collected"
EUR 1,569.39 → cash received EUR 1,503.39 (WHT EUR 66.00 reported
apart; settled still EUR 1,569.39); and a write-off reversal dated
12 January no longer rewrites the 10 January status (forfeited on
10 January, overdue from 12 January). No fixture input changed.

CI note: `.github/workflows/check.yml` skips the Check job on draft PRs
(`if: github.event.pull_request.draft != true`), so PR #618 runs no
Check; the same checks run locally as recorded here.

## Run 8 — second owner review (findings 1–7) and screen-support repository, at a7dd82e

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test` (full suite) | **4787 passed, 141 skipped, 0 failed** |
| `flutter test test/data test/domain test/features/invoices test/money_audit` | **2360 passed, 0 failed** |
| `tool/check --fast` | **All checks passed** (221 s); layers 13, duplication 1105 (budget) |
| `tool/accessibility.sh` | Not run: no screen changed |

New tests: `test/data/consulting_screen_support_test.dart` (timer, entry
edits, copy last week, rate on a day, expenses, invoice reads, discard
draft, input checks), back-dated events and position as at a date in
`consulting_as_at_test.dart` and `consulting_october_repository_test.dart`,
the `1,234` typed-rate regression and overflow cases in
`consulting_fx_precision_test.dart`, and money-input checks in
`test/domain/money/amount_checks_test.dart`. No expected value changed;
existing `position()` calls now pass an as-of date after every event.

## Run 9 — item 8 rate picker, timesheet and expenses screens, at bdb23fe

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/features/consulting test/data/consulting_screen_support_test.dart test/money_audit test/routing` | **278 passed, 0 failed** |
| `tool/check --fast` | **All checks passed** (77 s); layers 13, duplication 1105 (budget) |
| `tool/accessibility.sh` (at 7fa9bde) | **2071 passed**; text contrast **900 of 900** screens |
| `flutter test test/screenshots/consulting_expenses_screens_test.dart` in accessibility mode | **10 passed**; contrast 8 of 8 |

New screens: invoice rates and rate picker (mockup 18 A/B), timesheet
week/month with timer, bulk edit, copy last week and "Bill <month>"
(mockup 10), new time entry with the read-only dated rate (mockup 11),
reimbursable expenses with approval and duplicate warning (mockup 13).
Widget tests: `test/features/consulting/{invoice_rates,timesheet,expenses}_test.dart`.
The online rate is fetched only on "Check an online rate" (tests assert
zero fetches otherwise). Screenshots: `docs/audit/screenshots/consulting-*.png`.
No expected value changed. Full `flutter test` not rerun for this
checkpoint; the last full run is run 8.

## Run 10 — payment status screens (mockup 16 A/B), at the commit after ecbc74d

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/features/consulting test/routing` | **151 passed, 0 failed** |
| `flutter test test/data/consulting_screen_support_test.dart` | **14 passed** (incl. atomic `recordPayment`) |
| `tool/check --fast` | **All checks passed** (80 s); layers 13, duplication 1105 (budget) |
| Accessibility mode: `consulting_{invoices,timesheet,rates}_screens_test.dart` | **60 passed**; contrast 12 of 12 for the new screens |

Invoices by status with derived overdue (12 and 43 days late on the
fixture), partial payment with withholding (EUR 1,000.00 cash + EUR 66.00
WHT leaves EUR 254.00), over-payment refused in the sheet, forfeit with a
reason. Full `tool/accessibility.sh` last run at 7fa9bde (run 9).

## Run 11 — monthly billing draft (mockup 12 A/B), at 2d9ae94 and after

| Command | Result |
|---|---|
| `tool/accessibility.sh` (full) | **6 failed**: `consulting-rates`, `consulting-invoices-pay` and `consulting-invoices-forfeit` at 2.0× text (light, dark). The draft lines added at 2d9ae94 pushed the tapped buttons below the first screen, so the finders missed them. Fixed in the tests by scrolling to the button first; no expected value changed |
| Accessibility mode: `consulting_{rates,invoices,billing}_screens_test.dart` after the fix | **60 passed** |
| `flutter test test/features/consulting test/routing test/data/consulting_screen_support_test.dart test/money_audit` | **286 passed, 0 failed** |
| `tool/check --fast` | **All checks passed** (68 s); layers 13, duplication 1105 (budget) |
| Full `flutter test` | stopped before it finished (run interrupted); last complete full run is run 8 |

## Run 12 — consulting UI corrections (owner review at f92c20a, item 2)

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/features/consulting test/data/consulting_screen_support_test.dart test/money_audit test/routing` | **292 passed, 0 failed** |
| Accessibility mode: `consulting_{invoices,rates}_screens_test.dart` | **40 passed**; contrast 0 failures |
| `tool/check --fast` | **All checks passed** (84 s); layers 13, duplication 1105 (budget) |

New tests: payment linked to its transaction takes that day and shows
"Matched"; the same receipt saved twice is recorded once and leaves the
candidate list; a payment (cash + withholding) is reversed on a chosen day
with a reason and the full amount is owed again; a write-off is reversed
and bad debt returns to zero; a failed online rate check is treated as
offline; a failed issue shows why, unticks the confirmation, and issuing
works after confirming again. Existing expected values unchanged.

## Run 13 — schema version 80 (doc 18 §13, approved 2026-12-14)

| Command | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test test/data test/money_audit test/features/consulting` | **780 passed, 0 failed** (incl. every-version upgrade 1→80 and `books_links_migration_test.dart`) |
| Shards `test/android`, `config`, `core`, `data`, `domain` | **6, 9, 147, 636, 1592 passed** |
| `tool/check --fast` | **All checks passed** (56 s); layers 13, duplication 1105 |

Version 80 is additive: `client_credits` (append-only; a `release` needs
approval and a reason, checked by the database); invoice
`accounting_fx_snapshot_id` (set at issue to the commercial snapshot unless
a separate one is confirmed; a trigger refuses any change after issue),
`legacy_source`, `duplicate_of_id`/`duplicate_resolution`, the client's
unverified "paid" note; `invoice_payments.request_id` (unique, idempotent
saves) and indexes on transaction and reversal; reimbursable-expense
`basis`, `transaction_id` and `statutory_treatment` (default
`included_verify`). From 79 every existing value reads the same, invoices
issued earlier get no made-up accounting snapshot, and the step runs twice
without harm. The schema-version assertions in `app_database_test.dart`
and the consulting migration test move from 79 to 80, the version marker
only; no financial expected value changed.

## Run 14 — Books posting per doc 18 (derived per invoice)

| Command | Result |
|---|---|
| `flutter test test/money_audit/consulting_books_posting_test.dart` | **10 passed** |
| `flutter test test/money_audit test/data/consulting_screen_support_test.dart` | **142 passed, 0 failed** |
| `tool/check --fast` | **All checks passed** (78 s); layers 13, duplication 1105 |

Balances asserted, not only balanced journals: golden EUR 1,000.00 at
147.34 settled by KES 150,000.00 (receivable EUR 0.00 / KES 0.00, fees
KES 147,340.00, bank KES 150,000.00, FX gain KES 2,660.00, transit 0.00 in
EUR and KES, nothing in Payments to match); partials at 148.00 and 146.00
(gain 264.00, loss 804.00, bank 146,800.00, no residue); confirmed but
unlinked receipt in Payments to match; client-reported payment posts
nothing; withholding at certificate KES 9,695.40 with FX loss 29.04, and
with no certificate a gap, still owed; bank charge at carrying value;
write-off KES 29,468.00 and its dated reversal (as-at before it still
shows it); payment reversal posts the exact opposite; same-currency KES
settlement with no FX.

Not yet: posting into the space journal (`JournalRepository`) and
replacing a linked transaction's own income line (doc 18 §7.3); client
credit postings (the `client_credits` table exists, nothing writes it
yet); third-currency receipts (reported as a gap).

## Run 15 — Books into the space journal, client credits, third currency

| Command | Result |
|---|---|
| `flutter test test/money_audit/consulting_books_journal_test.dart` | **8 passed** |
| `flutter test test/money_audit test/data/journal_repository_test.dart test/data/journal_sync_test.dart test/data/journal_fixes_test.dart test/domain/books` | **243 passed, 0 failed** |
| `tool/check --fast` | **All checks passed** (76 s); layers 13, duplication 1105 |

Asserted as stored journal balances per currency and, through
`JournalRepository.entries(converter:)`, in KES at the rates posted:

- Golden: EUR 1,000.00 at 147.34, KES 150,000.00 linked → Owed to you EUR
  0.00 / KES 0.00; bank KES 150,000.00; Professional fees EUR 1,000.00 =
  KES 147,340.00; the transaction's income category 0.00 (was KES
  150,000.00 before the link: revenue not counted twice); Realised FX gain
  KES 2,660.00; loss 0.00; Money in transit and Payments to match 0.00 in
  EUR and KES; no unbalanced entry.
- Idempotence: `sync` again and a full `rebuild` add no entry; identities
  are `consulting/<invoice>/<event>:<row>/<currency>`.
- Same currency KES 100,000.00, categorised as income: revenue once.
- Reversal of a linked payment: new reversing entries (nothing deleted),
  receivable back to KES 100,000.00, income back, Payments to match 0.00.
- Overpayment KES 155,000.00: client credit KES 5,000.00 (liability), no
  income, FX gain still 2,660.00; refund larger than the credit refused;
  release without a reason refused; refund 4,000.00 and an approved,
  reasoned release 1,000.00 → credit 0.00, released KES 1,000.00.
- Unapplied receipt applied to an invoice: credit 0.00, receivable 0.00;
  applying more than the credit refused.
- Third currency: USD 1,020.00 for EUR 1,000.00 at a confirmed USD→KES
  145.00 → FX gain KES 560.00, transit 0.00 in EUR and USD.
- Personal space: no consulting entry, no receivable, no fees.

Conversion legs that do not net in one currency close against Currency
exchange at the functional value posted (each posting row keeps its rate),
so every stored entry balances in its currency and in KES.

## Run 16 — Over-allocation check and legacy duplicate report

| Command | Result |
|---|---|
| `flutter test test/money_audit test/data/consulting_screen_support_test.dart test/domain/consulting` | **155 passed, 0 failed** |
| `tool/check --fast` | **All checks passed** (161 s); layers 13, duplication 1105 |

- §7.3 rule 1: one KES 100,000.00 transaction settles a KES 60,000.00
  invoice and gives KES 40,000.00 of unapplied credit; KES 40,000.01
  is refused (`AllocationExceedsTransaction`); bank 100,000.00, fees
  60,000.00, credit 40,000.00, income category 0.00, no clearing residue.
  A receipt whose currency differs from its transaction's is refused.
- §11: the read-only report pairs a legacy invoice with a consulting one
  only on exact facts (same client and number, or same client, amount and
  day), never merges, and shows a recorded resolution
  (`kept_both`/`void_this`/`merged`) as resolved. Not yet: skipping the
  legacy credit sale in the Books once resolved, and the report screen.

## Run 17 — Payment reconciliation screen (mockup 08) and client credits UI

| Command | Result |
|---|---|
| `flutter test test/features/consulting` | **28 passed** (reconciliation 2 new) |
| `flutter test test/money_audit test/domain/consulting test/data/consulting_screen_support_test.dart` | **all passed** (Books journal now 10) |
| accessibility on `test/screenshots/consulting_reconciliation_screens_test.dart` (1, 1.3, 1.5, 2× text, light/dark, high contrast) | **10 passed** |
| `tool/check --fast` | **All checks passed** (82 s); layers 13, duplication 1105 |

- Screen: Invoices › Match payments. Sections: client says paid
  (unverified, still owed), received waiting to be matched (Match), money
  in not matched (keep as client credit), matched (Undo this match, with a
  dated reason), client credit (refund; release to income only with a
  reason, recorded as the approval).
- Matching a confirmed payment reverses the unmatched row with a reason
  and records a linked row the same day: the rows stay (3 after a match, 4
  after undo). The Books are unchanged by the match (golden figures hold;
  bank once, income category 0).
- Fixed on the way: a payment and its reversal on one day now replay in
  the order recorded (receivable and Books), so a match on the payment's
  own day no longer reads as more than outstanding. No expected value
  changed.
- Screenshot: `docs/audit/screenshots/consulting-reconciliation.png`.

## Run 18 — Invoice package screen (mockup 14)

| Command | Result |
|---|---|
| `flutter test test/features/consulting` | all passed (package 2 new) |
| accessibility on `test/screenshots/consulting_package_screens_test.dart` | **10 passed** |
| `tool/check --fast` | **All checks passed** (161 s); layers 13, duplication 1105 |

- Invoice detail › Package: documents in order with move up/down and
  include switches; save, optionally as the client's default order.
- eTIMS check: fees in KES (EUR 1,320.00 × 147.34 = KES 194,488.80); an
  eTIMS invoice typed as issued (number, date, amount) shows "Matches
  fees. Same revenue, not counted twice"; the receivable is unchanged
  (EUR 1,320.00 outstanding). No eTIMS number, QR or KRA authorisation is
  ever generated.
- Export and share the package as one PDF through the existing sender.
- Not yet: attaching the eTIMS PDF file itself and adding files, photos
  or expense receipts from this screen (mockup 14 C); drag handles
  (buttons used for accessibility).
- Screenshot: `docs/audit/screenshots/consulting-package.png`.

## Run 19 — Invoice template (mockup 15)

| Command | Result |
|---|---|
| `flutter test test/features/consulting test/features/invoices test/features/documents test/domain/documents` | **86 passed** |
| accessibility on `test/screenshots/consulting_template_screens_test.dart` | **10 passed** (labels shortened so they are not cut at 2× text) |
| `tool/check --fast` | **All checks passed** (77 s); layers 13, duplication 1105 |

- Invoices › Invoice template: supplier name and KRA PIN, payment
  instructions (bank, M-Pesa) shown from the business's document settings,
  with a link to edit logo, colour and details there; days to pay (used
  as the due date when a consulting draft is issued), an invoice note
  printed on invoices without their own, timesheet layout summary or
  detailed, and repeat table header. "Page n of N" was already in every
  page footer.
- Settings are stored with the existing document settings (JSON, no
  schema change); older saved settings read with the defaults (15 days,
  header repeated).
- Not yet: a live A4 preview on the screen (the PDF itself is the
  preview through Package › Export).
- Screenshot: `docs/audit/screenshots/consulting-template.png`.

## Run 20 — Monthly billing, the rest of mockup 12 C

| Command | Result |
|---|---|
| `flutter test test/features/consulting` | **33 passed** |
| accessibility on `consulting_rates_screens_test.dart`, `consulting_billing_screens_test.dart` | **30 passed** |
| `tool/check --fast` | **All checks passed** (154 s); layers 13, duplication 1105 |

- The draft's reference card splits fees and reimbursement in KES when
  there is a reimbursement, above the total (October fixture: KES
  194,488.80 + 36,745.12 = 231,233.92 at 147.34, from the existing
  figures, unchanged).
- The issue button names the number it will give ("Issue
  INV-2026-001"), read from the series without reserving it, with the
  note that issuing assigns the number, locks the rate and marks time and
  expenses billed. A draft is saved as it is built (no separate Save
  draft step).
- 12 A (client, period, found) and 12 B (fees by project, reimbursement
  line with supplier originals) were built earlier (run 11).
- Not yet: a tax line ("export of service · 0%") on the draft.

## Run 21 — Consulting Home (mockup 04)

| Command | Result |
|---|---|
| `flutter test test/features/consulting/consulting_home_test.dart test/features/consulting/timesheet_test.dart` | **9 passed** |
| accessibility on `consulting_home_screens_test.dart` | **10 passed** |
| `tool/check --fast` | **All checks passed** (92 s); layers 13, duplication 1105 |

- Reached from the consulting timesheet's app bar ("Consulting
  overview"); no navigation redesign. Screenshot
  `screenshots/consulting-home.png`.
- Owed is shown per currency in four age buckets (not due, 1–30, 31–60,
  over 60 days late); currencies are never added together.
- Not yet: the WHT certificate rows of 04 A and C.

## Run 22 — Client workspace, merge and undo, engagement, time to invoice (mockups 05–07)

| Command | Result |
|---|---|
| `flutter test test/features/consulting test/data/consulting_clients_test.dart` | **44 passed** |
| accessibility on `consulting_client_screens_test.dart` (client, merge, engagement, to-invoice) | **40 passed**; contrast 0 failures |
| `tool/check --fast` | **All checks passed** (83 s); layers 13, duplication 1105 |

- Reached from Consulting Home ("Clients" list, and "Undo" for merges
  still within 30 days) and from the timesheet: selecting unbilled,
  billable entries of one client shows "Invoice selected". No
  navigation redesign.
- KRA PIN: shape only (A or P, nine digits, a letter), shown masked
  (`P05•••••7T`), one client per PIN, "Verify the PIN with KRA".
- Merge (decision D4, tables from v71): suggested only (similar name
  ignoring case, punctuation and Ltd/Limited; same email domain; same
  phone; two different PINs never suggested). On confirm, `client_id`
  moves on contracts, engagements, projects, hours, invoices, withheld
  taxes, expenses, client receipts and client credits; every moved row
  is recorded. Names written on rows, invoice numbers and amounts are
  unchanged. Rates, preferred FX rates and package defaults stay with
  each client, so the kept client's prices never change. Undo within 30
  days restores exactly the moved rows (rows added since stay), the
  merge row is kept and marked undone; after 30 days it is refused.
- Engagement: only invoices in the engagement's currency count.
- Time to invoice: `draftForPeriod` takes the picked entries and
  expenses; the draft has no number; the existing draft screen previews
  and issues atomically.
- Not yet: "Not the same" kept beyond the screen, the retainer schedule
  (06 C) and "at current pace" — each needs a table beyond v80.

## Run 23 — WHT chip and certificate (mockup 08 A/B), certificate rows (mockup 04 A/C)

| Command | Result |
|---|---|
| `flutter test test/features/consulting test/data/consulting_clients_test.dart test/data/consulting_screen_support_test.dart test/money_audit` | **198 passed** |
| `flutter test test/features/tax test/data/*tax*` | **5 passed** |
| accessibility on `consulting_home_screens_test.dart`, `consulting_invoices_screens_test.dart` | **40 passed**; contrast 0 failures |
| `tool/check --fast` | **All checks passed** (153 s); layers 13, duplication 1105 |

- Record payment: when the part payment leaves exactly 5% of the invoice
  total, "Tax withheld (WHT 5%)" fills the withholding; the rate is
  labelled "verify with KRA". With withholding, an optional certificate
  number is asked for ("Add later").
- Withholding now also writes a `withheld_taxes` row linked to its
  allocation (`invoice_payment_id`, existing v79 column) in the invoice's
  currency, with the certificate when given. The older tax screen's
  credits skip these rows until the tax work (doc 15 §D) counts them per
  currency, so tax totals are unchanged by this commit.
- Consulting Home lists withholding with its certificate or "Add
  number"; reversed withholding is not listed.

## Run 24 — Draft tax line (12), package attachments (14 C), A4 preview (15), legacy report screen and Books skip (doc 18 §11)

| Command | Result |
|---|---|
| `flutter test test/features/consulting test/data/consulting_clients_test.dart test/data/legacy_credit_sale_skip_test.dart test/money_audit test/features/books` | **197 passed** |
| accessibility on `consulting_client_screens_test.dart` (now with Older invoices), `consulting_package_screens_test.dart`, `consulting_template_screens_test.dart`, `consulting_billing_screens_test.dart`, `consulting_home_screens_test.dart` | **100 passed**; contrast 0 failures |
| `tool/check --fast` | **All checks passed** (61 s); layers 13, duplication 1105 |

- Draft tax line: "Tax · 0% — No VAT charged. Verify the treatment with
  KRA", EUR 0.00; totals unchanged (October fixture still EUR 1,569.39).
- Package: "Add files, photos or receipts" opens Add document with
  Files or PDF and Photo or scan; files are kept with the invoice and
  appended to the saved package order. eTIMS keeps its own sheet.
- Template: "Preview on A4" draws the latest issued invoice with the
  current template (the same renderer as Share); with none issued it
  says so.
- Older invoices (doc 18 §11): status, consulting match, why, and the
  Books effect; possible duplicates are resolved only by the person.
  `creditSales` now skips a credit sale whose invoice is a consulting
  invoice or a legacy invoice resolved as voided or merged; "both are
  real" still posts. No row is deleted.

## Run 25 — Tax §D rules (no schema), ledger §A stopped at v80

| Command | Result |
|---|---|
| `flutter test test/features/tax test/domain/tax` | **17 passed** |
| accessibility on `business_screens_test.dart` (includes Tax) | **90 passed**; contrast 0 failures |
| `tool/check --fast` | **All checks passed** (81 s); layers 13, duplication 1105 |

- `kenyanRules(pack, day)`: TOT (with consultancy and professional
  income excluded), VAT, WHT 5% on professional fees and its KES 24,000
  threshold, WHT 15% on interest, 5% on SACCO dividends, instalments,
  KES rule. Each is named, dated (`effectiveFrom`), versioned, sourced,
  `verified == false` and shown "Verify with KRA"; a rule never applies
  before its date. Figures come from the shipped pack and the named
  savings constants; nothing new is invented. No eTIMS id, QR or KRA
  authorisation is produced anywhere.
- Tax screen: "Rules used" and "Withheld on your invoices" (KES counts;
  other currencies "needs a KES rate; not counted yet").
- Ledger §A (`debt_interest_adjustments`, reconciliation exceptions,
  period close, journal reason/uniqueness), mockup 17 plan payments and
  the §D obligation tables need schema beyond v80: not built; proposal in
  doc 15 §A.6.

## Run 26 — Final pass for this session (at the commit after 424b7aa)

Directory shards, each `flutter test test/<dir>` with `timeout 590`:

| Shard | Result |
|---|---|
| android, config, core, perf, routing, shared, theme, tool | 6, 9, 147, 6, 143, 70, 51, 73 passed |
| domain | first run **1 failed**: `interest_estimate_review_test` (the new tax rules read `interest_estimate.dart`, which that guard forbids). Fixed in code, not in the test: the savings withholding rates moved to `domain/tax/savings_withholding.dart` and are re-exported. Re-run **1600 passed** |
| money_audit | **138 passed**, 0 skipped |
| data | 642 passed |
| widget | 479 passed |
| features (3 shards of 17/17/17 directories) | 681, 262 (1 skipped), 584 passed |
| screenshots (marketing; skipped without the flag) | 1 passed, 176 skipped |

| Command | Result |
|---|---|
| full `tool/check` (2451 s) | **All checks passed**: format, analyse, layers 13 (no new breaks), duplication 1105, tests **4892 passed, 177 skipped, 0 failed**, accessibility step (`tool/accessibility.sh`) passed with **text contrast 976 of 976 screens**, dependency scan ok |

Skips are the marketing screenshots and the Firefly III live test (needs
`FIREFLY_URL`/`FIREFLY_TOKEN`), as in run 1.

## Run 27 — Reimbursement basis UI (doc 18 §8, column since v80)

| Command | Result |
|---|---|
| `flutter test test/data/expense_basis_test.dart test/features/consulting/expenses_test.dart` | **6 passed** |
| `flutter test test/money_audit test/features/consulting` | **184 passed** |
| accessibility on `consulting_expenses_screens_test.dart` | **10 passed**; contrast 168 of 168 |
| `tool/check --fast` | **All checks passed** (162 s); layers 13, duplication 1105 |

- Approve sheet asks "How is it recovered?": paid on the client's behalf
  (a disbursement, never income) or charged on as income. Nothing is
  defaulted; each expense shows its basis or "Basis not set".
- `setExpenseBasis` accepts only `on_behalf`/`principal`, and is refused
  once the expense is on an issued invoice (its Books posting is fixed;
  history is not rewritten). An expense issued with no basis stays
  "to classify" in the Books, as before.
- Screenshots: `docs/audit/screenshots/consulting-expenses.png`,
  `consulting-expense-approve.png`.

## Run 28 — Settlement panel (mockup 18 C)

| Command | Result |
|---|---|
| `flutter test test/features/consulting/settlement_test.dart` | **2 passed** |
| `flutter test test/money_audit test/features/consulting test/data/expense_basis_test.dart test/features/books` | **196 passed** |
| accessibility on `consulting_settlement_screens_test.dart`, `consulting_invoices_screens_test.dart` | **40 passed**; contrast 16 of 16 |
| `tool/check --fast` | **All checks passed** (68 s); layers 13, duplication within 1105 |

- Each payment that landed in another currency (not reversed) shows a
  Settlement card on the invoice: invoice amount, received, the settlement
  rate (derived from the amounts; "yours" when typed), the value at the
  invoice's saved rate, the home-currency amount received and the
  realised FX gain or loss. With no rate to value a third currency, it
  says no FX is counted.
- `realisedFx` now sums the same per-payment `Settlement` the panel reads
  (refactor; all money_audit figures unchanged).
- Statutory rate shown apart, "Verify with KRA", or "Not recorded for this
  payment"; it never changes the gain. Read-only: nothing stored.
- Screenshot: `docs/audit/screenshots/consulting-settlement.png`.

## Run 29 — Personal Home "Needs you" (mockup 01)

| Command | Result |
|---|---|
| `flutter test test/features/home/needs_you_test.dart` | **2 passed** |
| `flutter test test/features/home test/features/balances test/features/plan test/features/income` | **130 passed** |
| `flutter test test/widget` | **479 passed** |
| accessibility on `personal_review_screens_test.dart`, `personal_screens_test.dart`, `currency_screens_test.dart`, `profile_photo_screens_test.dart`, `business_screens_test.dart`, `consulting_home_screens_test.dart` | **280 passed**; contrast 116 of 116 after one fix (the action words first used the brand red, 2.9:1 in dark; now the link colour) |
| `tool/check --fast` | **All checks passed** (81 s); layers 13, duplication within 1105 |

- Gap check against mockup 01: Home already had safe to spend capped by
  what is on hand (PF-05) and Due soon; it lacked the "Needs you" card
  first, the salary question and "All sorted". Built those within Home
  (no new route or tab).
- "Is this your salary?" appears only for a `PaydayBasis.candidate`
  payday (N01). Yes files the transaction under Salary (the existing
  category override); No opens "What was this?". Nothing is filed until
  the person answers; a "No" is not remembered (no table for it).
- Screenshot: `docs/audit/screenshots/personal-needs-you.png`.

## Run 30 — Balance check: data health and what is not available yet (mockup 03)

| Command | Result |
|---|---|
| `flutter test test/features/balances test/features/home` | **88 passed** (first run: 1 failure in `balances_screens_test` because the new rows pushed "Fix it" off screen and repeated "Counted twice"; fixed in code by placing the new sections after "Fix it" and naming the row "Duplicate records"; the test is unchanged) |
| `flutter test test/widget/narrow_phone_text_test.dart` | **6 passed** |
| accessibility on `personal_review_screens_test.dart` | **20 passed**; contrast 8 of 8 |
| `tool/check --fast` | **All checks passed** (79 s); layers 13, duplication within 1105 |

- Gap check against mockup 03: the balance check (Profile › Balances ›
  Check) already lists each account's gaps item by item with a cause and
  a fix, and the accounts that match. Added within that screen: Data
  health and "Not available yet".
- Not built, needs v81 (doc 15 §A.6): the loan check with a lender
  balance and one dated interest adjustment, ignore / still waiting kept
  per item, and period close. The screen says so; nothing is offered
  that would not be kept.
- Screenshot: `docs/audit/screenshots/personal-balance-check.png`.

## Run 31 — Accounts with open items (mockup 02 A)

| Command | Result |
|---|---|
| `flutter test test/features/balances test/widget/narrow_phone_text_test.dart` | **60 passed** (a first version with a button inside the row took the row's tap in 2 existing tests; replaced by a tag in the row and a button in the account sheet; tests unchanged) |
| `flutter test test/features/balances/data_health_test.dart` | **2 passed** |
| accessibility on `personal_review_screens_test.dart`, `bank_balances_screens_test.dart`, `money_between_spaces_screens_test.dart` | **190 passed**; contrast 80 of 80 |
| `tool/check --fast` | **All checks passed** (82 s); layers 13, duplication within 1105 |

- Balances rows: "N to sort" and "Old balance" tags; the account sheet
  has "Sort N with no category", which opens Activity on that account's
  uncategorised entries. Same predicate as Activity's filter.
- Pre-existing finding (not from this change): on the balances test
  scenario at 1.3x and 1.5x text the Balances row cuts "Said KES 50 ·
  Yesterday" (it fails with the new tags switched off too). The new
  `personal-accounts-to-sort` screenshot is therefore kept out of the
  accessibility sweep; Balances stays covered by its existing screens.
- Not built: inline category chips, personal/business split and "make a
  rule" per row (02 B/C) and re-ordering accounts by open items; these
  are new interactions on a new list and the existing Activity, Split
  and Payees screens already do them.
- Screenshot: `docs/audit/screenshots/personal-accounts-to-sort.png`.

## Run 32 — Full check at the end of this session (at aa02fd3)

| Command | Result |
|---|---|
| full `tool/check` (2454 s) | **All checks passed**: format, analyse, layers 13 (no new breaks), duplication within 1105, tests **4901 passed, 185 skipped, 0 failed**, accessibility step 2271 passed with **text contrast 988 of 988 screens**, dependency scan ok |

Skips: the marketing screenshots (now including the new docs screenshots
outside the accessibility flag) and the Firefly III live test, as in run 26.

## Run 33 — Schema v81 `_addLedgerControls` (owner approval 2026-12-14)

| Command | Result |
|---|---|
| `flutter test test/data/ledger_controls_migration_test.dart` | **5 passed**: from 80 (new tables empty, journal entries, postings and transactions identical, `unbalanced()` empty, bank balance 3,800.00 as seeded, no income class guessed); duplicate-live check reported with nothing deleted; rerun no-op; a failure mid-step leaves v80 with no new table or column; new CHECKs refuse bad rows |
| `flutter test` on upgrade_every_version (1…80 → 81), books_links, consulting_billing migration, upgrade_safety, app_database, ledger_controls | **184 passed** |

- Schema-version expectations changed from 80 to 81 only.
- Held back and reported: the partial unique index on live journal
  sources (doc 15 §A.6 "As built"); `reverses` already links reversals.

## Run 34 — Ledger §A on the balance check (mockup 03)

| Command | Result |
|---|---|
| `flutter test test/data/loan_check_test.dart` | **3 passed**: app balance KES 198,900.00, lender KES 212,400.00, one adjustment of KES 13,500.00 with a reason brings the debt to exactly KES 212,400.00; repayments unchanged; books post Dr loan interest 13,500.00 / Cr Borrowed 13,500.00; a lower lender balance is refused as interest; a later confirmed balance holds the adjustment |
| `flutter test test/features/balances/data_health_test.dart` | **4 passed**: "Not available yet" gone; still waiting kept per gap with a reason (gap = actual − expected, not netted); loan check saves only with a reason; closing last month keeps a snapshot |
| `flutter test test/features/balances test/features/books test/widget/narrow_phone_text_test.dart test/data/loan_check_test.dart` | **74 passed** |
| accessibility on `personal_review_screens_test.dart` | **20 passed**; contrast 88 of 88 |
| `tool/check --fast` | **All checks passed** (84 s); layers 13, duplication within 1105 |

- Built: loan check (03 C), Still waiting / Ignore per gap (03 B, kept in
  `reconciliation_exceptions`, never netted), Close a month with a
  journal snapshot (`period_closes`), `ClosedPeriods.postingDay` (the
  post-forward rule: a change dated in a closed month posts today, or on
  the first day of the next open month, with a reference to the
  original).
- Not yet: the journal does not yet route reposts of a closed month
  through `postingDay` (it still reposts at the original date); the
  journal `reason` column is not yet written; transfer FX on own
  cross-currency transfers is not yet posted under these controls.

## Run 35 — Remembered "Not the same" for clients (mockup 05)

| Command | Result |
|---|---|
| `flutter test test/data/consulting_clients_test.dart test/features/consulting` | **54 passed** (new: "Not the same" kept in `client_merge_dismissals`, said twice keeps one row, nothing merged) |
| `flutter test test/domain/ledger/period_close_test.dart` | **4 passed** (post-forward posting day and correction reason) |
| accessibility on `consulting_client_screens_test.dart` | **50 passed**; contrast 20 of 20 |
| `tool/check --fast` | **All checks passed**; layers 13, duplication within 1105 |

## Run 36 — Balances row at larger text (fix of the run 31 finding)

| Command | Result |
|---|---|
| accessibility on `personal_review_screens_test.dart`, `bank_balances_screens_test.dart`, `money_between_spaces_screens_test.dart`, with `personal-accounts-to-sort` back in the sweep | **200 passed** (before the fix: "Said KES 50 · Yesterday" cut at 1.3x, 81.4 of 82.9 wide) |
| `flutter test test/features/balances test/widget/narrow_phone_text_test.dart test/features/home` | **97 passed** |
| `tool/check --fast` | **All checks passed**; layers 13, duplication within 1105 |

- Cause: the amount column took up to 55% of the row beside a name
  column too narrow for its longest word. The row now uses
  `BesideOrUnder`: the amount moves under the name when the words would
  not fit whole.

Screenshots refreshed (light, 1.0x): `docs/audit/screenshots/personal-balance-check.png`
(loan and close-month sections), `docs/audit/screenshots/personal-accounts-to-sort.png`.

## Run 37 — Salary "No" remembered on Home (mockup 01 B)

| Command | Result |
|---|---|
| `flutter test test/features/home` | **35 passed** (new: "No" keeps the id under `home.notSalary`, files nothing) |
| accessibility on `personal_review_screens_test.dart` | **30 passed** |
| `tool/check --fast` | **All checks passed** (73 s); layers 13, duplication within 1105 |

## Run 38 — Post-forward journal corrections and journal reason

| Command | Result |
|---|---|
| `flutter test test/data/period_close_journal_test.dart` | **1 passed**: October closed at bank KES 7,500.00; an October spending changed from 2,500.00 to 3,000.00; October's balances read exactly as closed; today's bank balance 7,000.00; the reversal and the new posting are dated today with reason "Correction to 2026-10 (closed): …" (the reversal names the entry it reverses); a further rebuild adds nothing |
| `flutter test test/money_audit test/data test/domain/books test/features/books` | **866 passed** (no expected value changed) |
| `tool/check --fast` | **All checks passed**; layers 13, duplication within 1105 |

- `journal_entries.reason` is written for every forwarded correction; it
  keeps the original date, so an unchanged entry is compared as it was
  and not reposted again. Reversals keep linking through `reverses`.

Note on run 38: commit 47f84f7 was pushed before `tool/check --fast` had
passed (an analyser info in the new test, and the two posting paths
repeated, putting duplication at 1129 over the budget of 1105). Fixed in
the next commit: the posting paths share one helper. `tool/check --fast`
then passed (181 s) with duplication at 1105, money_audit and the post-forward
test green.

## Run 39 — Transfer FX from the rate kept on the transaction

| Command | Result |
|---|---|
| `flutter test test/domain/ledger/transfer_fx_test.dart` | **3 passed**: USD 100.00 out, KES 13,000.00 in at a kept 128 per dollar is worth USD 101.56 (USD 1.56 gained); the rate kept on the money out works the other way; with no rate kept and no day rate nothing is guessed |
| `flutter test test/money_audit test/domain/ledger test/domain/books test/data/journal_repository_test.dart test/features/balances` | **571 passed** (no expected value changed) |
| `tool/check --fast` | **All checks passed** (256 s) |

- An own transfer between currencies now values what arrived with
  `transactions.fx_rate_micros` / `fx_rate_currency` when either side
  has one, before the day's rate. The exchange gain or loss posts in the
  stored journal, so it follows the post-forward rule and carries a
  reason when it lands in a closed month.

## Run 40 — Add it / Delete on balance-check items (mockup 03 B)

| Command | Result |
|---|---|
| `flutter test test/features/balances/gap_delete_test.dart` | **1 passed**: M-Pesa said 200, a KES 60 kiosk payment came by message and was also typed in; M-Pesa then said 290 after 150 in. Delete with no reason does nothing; with "typed in twice" the hand copy goes, `deleted_transactions` keeps it with "Balance check: typed in twice", and the check reads "Everything adds up" (200 − 60 + 150 = 290) |
| `flutter test test/features/balances test/features/activity test/data/transaction_edits_test.dart` | **87 passed** (one UI text expectation changed: the gap sheet's button now reads "Add it"; it opens the same "Add what's missing" sheet) |
| accessibility on `personal_review_screens_test.dart` (new screen `personal-gap-items`) | **40 passed**; contrast 32 of 32 |
| `tool/check --fast` | **All checks passed** (83 s); layers 13, duplication within 1105 |

- Delete is the existing Recently deleted path (`TransactionEdits.delete`)
  with an optional reason now kept in the snapshot and shown there
  ("Why: …"). Like every Recently deleted row it goes for good after 30
  days; a message-read entry that is deleted is not set aside, so a
  re-read of the same message could bring it back (noted, not changed).

Screenshot (light, 1.0x): `docs/audit/screenshots/personal-gap-items.png`.

## Run 41 — Mark a plan item paid without a transaction (mockup 17)

| Command | Result |
|---|---|
| `flutter test test/features/plan/mark_paid_test.dart` | **7 passed**: rent KES 32,000 due 1 Dec marked paid from an account not in the app counts 32,000.00 in Plan with no transaction made; the bank message on 2 Dec is matched (status `matched`, its id kept) and the rent category still reads 32,000.00, not 64,000.00; a payment 4 days away is not matched, the one carrying the reference is; a second mark for the same due date is refused; Undo keeps the row with `undone_at` and the category reads 0, and the bill can be marked again (two rows); "Confirm as final" then a message: reported as a possible duplicate, counted once; a pasted confirmation fills KES 32,000.00, 1 Dec 2026 and TLA4XZ91QK |
| `flutter test test/features/plan/plan_screen_test.dart` (new widget test) | Mark paid sheet → pasted message → saved: one `plan_payments` row (32,000.00, reference read from the message, no account), "Manual, waiting for a message", "marked by you · proof attached"; Undo brings "Mark paid" back and keeps the row |
| `flutter test test/features/plan test/features/home test/features/reminders test/money_audit test/data/ledger_controls_migration_test.dart` | **229 passed** (no expected value changed) |
| accessibility on `personal_review_screens_test.dart` (new screens `plan-mark-paid-sheet`, `plan-marked-paid`) | **60 passed**; contrast 24 of 24 |
| `tool/check --fast` | **All checks passed** (78 s); layers 13, duplication within 1105 |

- What is built: `PlanPaymentsRepository` (mark, undo as `undone_at`,
  confirm final, match by amount within ±3 days on the chosen account or
  by reference = receipt number, never one transaction to two marks);
  Plan adds unmatched marks to their bill's category
  (`MonthReview.of(markedPaidMinor:)`). A pasted confirmation is kept as
  a `document_files` row (`planProof`, text) linked by
  `proof_document_id`. No file or photo picker yet.
- Deviation from the mockup, reported: marking paid from an account in
  the app does **not** create a transaction or lower that balance now;
  the balance moves when the message or statement line arrives and is
  matched. Creating a manual transaction would need a link column
  `plan_payments` does not have (schema beyond v81). Month close and
  carried arrears still read Plan without the marks, so an unmatched
  mark does not yet stop an arrear being carried; open.

Screenshots (light, 1.0x): `docs/audit/screenshots/plan-mark-paid-sheet.png`,
`docs/audit/screenshots/plan-marked-paid.png`.

## Run 42 — Tax obligations, allocation and income class (doc 15 §D.2)

| Command | Result |
|---|---|
| `flutter test test/data/tax_obligations_test.dart` | **5 passed**: TOT 2026-09 KES 3,000.00 kept with pack "3"; recording it again with pack "4" and 9,999.99 changes nothing; a KES 9,000.00 payment made 18 Nov is suggested 3,000.00 to September then 4,500.00 to October with 1,500.00 left as a credit; an October-only allocation leaves September owed 3,000.00; over-allocation (more than the obligation, or than the payment has left) refused with nothing kept; income class asked, saved only when answered |
| `flutter test test/features/tax` | **6 passed** (new widget test: Sales classed by the person; October TOT kept with the pack version; KES 80,000.00 KRA payment allocated oldest first to the TOT and the rest shown as "Credit carried"; "Verify with KRA" on the figures). The settings test's viewport was made taller (900×3600) so its footer stays built below the new section; no expected value changed |
| `flutter test test/features/tax test/data/tax_obligations_test.dart test/money_audit` | **149 passed** |
| accessibility on `business_screens_test.dart` `tax` | **10 passed**; contrast 4 of 4 |
| `tool/check --fast` | **All checks passed** (80 s); layers 13, duplication within 1105 |

- Built: `TaxObligationsRepository` (record once with pack version,
  never rewritten; explicit allocation, all or nothing; unallocated is a
  credit, derived from the payment less its allocations, since
  `tax_payment_allocations.obligation_id` is required); `suggestAllocation`
  (oldest due first); Tax screen "Obligations" section with the
  income-class prompt for income categories money came in under, "Keep
  <month> Turnover Tax as an obligation", payments to KRA with Allocate
  (suggestion shown, person confirms), credit carried, every line marked
  "Verify with KRA", and a line saying eTIMS numbers, QR codes and KRA
  authorisation are never made up (none are generated anywhere).
- Not yet: VAT, instalment and income-tax obligations (only TOT is kept
  from the screen); `income_class` is stored but TOT eligibility still
  uses the business "sells services" setting (TX-01); KES conversion
  columns of §D.2.4 are not in v81; marking filed has a repository method
  but no button.

Screenshot (light, 1.0x): `docs/audit/screenshots/tax-obligations.png`.

## Run 43 — Retainer schedule and "at current pace" (mockup 06 C)

| Command | Result |
|---|---|
| `flutter test test/domain/consulting/retainer_test.dart` | **3 passed**: budget KES 1,200,000.00 with 600,000.00 billed in 30 days runs out 31 Dec (30 days more); part days round up (667 left at 333 a day → 3 days); nothing billed gives no pace; a used budget is used today; status Planned / Sent / Paid from the invoice |
| `flutter test test/domain/consulting test/features/consulting test/data/consulting_clients_test.dart` | **62 passed** (new widget test: three months of EUR 1,500.00 planned from the engagement screen, all "Planned"; planning a kept month again with another amount leaves 1,500.00; a month links to its invoice once) |
| accessibility on `consulting_client_screens_test.dart` (engagement with a retainer, one month sent) | **50 passed**; contrast 20 of 20 |
| `tool/check --fast` | **All checks passed** (70 s); layers 13, duplication within 1105 |

- Built: `RetainerSchedulesRepository` (plan months insert-or-ignore,
  never overwritten; link an invoice once), status derived from the
  invoice (never stored), "At current pace" on the Hours card from billed
  so far since the engagement was created, in its own currency only.
- Not yet: drafting the retainer invoice 3 days before (the mockup's
  note); the person drafts from New invoice and the month must be linked
  (`linkInvoice`) — there is no button for that link on screen yet.

Screenshot (light, 1.0x, full length): `docs/audit/screenshots/consulting-engagement-retainer.png`.

## Run 44 — Final pass at f6be8b7 (mockups 03 B, 17, §D.2, 06 C)

| Command | Result |
|---|---|
| full `tool/check` (2404 s) | **All checks passed**: format, analyse, layers 13, duplication within 1105, Shorebird guard, tests **4941 passed, 0 failed, 193 skipped** (screenshot goldens run by the accessibility step, and the Firefly live test), accessibility **2321 passed**, text contrast **1008 of 1008**, dependency scan |
| `flutter test` sharded by directory (each under `timeout 1200`) | android 6 · config 9 · core 147 · data 660 · domain 1610 · features 1548 (1 skipped) · fixtures/helpers none · money_audit **138** · perf 6 · routing 143 · screenshots 1 (192 skipped, run by accessibility) · shared 70 · theme 51 · tool 73 · widget 479: **4941 passed, 0 failed**, same as the full run |

No expected financial value changed in this pass. The journal's unique
live-entry index stays held back for the owner (doc 15 §A.6).

## Run 45 — Journal duplicate-posting guard (schema v82, doc 15 §A.6)

| Command | Result |
|---|---|
| `flutter test test/data/journal_guard_migration_test.dart test/data/ledger_controls_migration_test.dart test/data/upgrade_every_version_test.dart` | **93 passed**: every version 1 … 81 → 82; a new file has the guard; from 81 without conflicts the guard is made and rows are kept; from 81 with an exact live duplicate every journal and posting row is unchanged, no guard, `conflictingEntryIds` lists both entries, rerun the same; one source and id in USD and KES, another event, and the same memo in EUR all post; an exact duplicate is refused with nothing half written; a reversed entry posts again; rebuilding the journal twice adds nothing |
| `flutter test test/data test/money_audit test/domain/books test/domain/ledger test/domain/consulting` | **1176 passed, 5 failed** before a fix; 1 was this change (a new file wrote a setting; it no longer does, rerun passes). The other 4 (category counts in `app_database_test.dart` v3/v4 and `payees_categories_tags_test.dart`) come from uncommitted category work in the working tree that is not part of this change |
| `tool/check --fast` | **All checks passed** (211 s); layers 13, duplication 1105 (the budget) |

No expected financial value changed. Not yet: the conflicting ids are
only in the app setting, not shown in Data health.

## Run 46 — Categories are not plan items; Begging is a leakage (owner feedback)

| Command | Result |
|---|---|
| `flutter test test/features/plan test/domain test/money_audit test/features/insights test/widget/app_smoke_test.dart test/widget/my_plan_test.dart test/widget/insights_test.dart test/data/app_database_test.dart test/data/payees_categories_tags_test.dart` | **all passed** after the fixes below; new: `plan_rows_test.dart` (no rows before the person plans; a made plan stays as it is; frozen rows nobody planned hidden, snapshot unchanged), Begging tests in `leakage_test.dart` and `payees_categories_tags_test.dart` |
| `tool/check --fast` | **All checks passed**; layers 13, duplication 1105 (the budget) |

Plan's by-category list shows only categories with a line the person made;
About you no longer saves plan items. Begging is a Personal spending
category, always a leak, its own leakage group, and never in Protect first.
No expected financial value changed; four seeded category counts grow by
one for the Begging seed. Existing databases only get Begging at their next
schema upgrade (no migration was added), and recurring items About you
saved before are kept, since nothing marks them as auto-made.

## Run 47 — Begging on existing Personal spaces (schema v83, owner approved)

| Command | Result |
|---|---|
| `flutter test test/data/begging_seed_migration_test.dart test/data/upgrade_every_version_test.dart test/data/app_database_test.dart test/data/payees_categories_tags_test.dart test/domain/insights` | **223 passed**: every version 1 … 82 → 83; a new Personal file has Begging; from 82 without it exactly one is added and other categories are unchanged; from 82 with the person's own "begging" there is no duplicate, it takes the begging key, transactions and plan rows are unchanged and its spending reads as a Begging leakage; a Business space is untouched; running the step twice changes nothing |
| `flutter analyze` | **No issues found** |
| `tool/check --fast` | **All checks passed** (163 s); layer baseline and duplication budget not grown |

No expected financial value changed. The full `flutter test` and
`tool/accessibility.sh` were deferred by the coordinator to the single
release-candidate run, since other work is landing in the same tree. A
person's own Begging category of a non-spending type is left as it is
(no duplicate is added, but it does not become a leakage).

## Run 48 — Fiscal values from the owner brief (§3)

Sources: kra.go.ke and kenyalaw.org (Cap 470 @2026-07-01) were **not
reachable** (agent proxy 403); the owner's verified values of 2026-12-15
are encoded in `assets/tax/tax_pack.json` from `rulesAsOf` 2026-07-01 with
a source note, each still "Verify with KRA".

| Item | Result |
|---|---|
| TOT eligibility + income class | Done: `totEligibility` (above KES 1M, up to and incl. KES 25M; professional and rent excluded; unclassed asked). `taxKindFor` fixed: exactly KES 1M was TOT, now below the band. Keeping last month's TOT needs every income class money came in under to be TOT-eligible and none unclassed |
| VAT 16%, KES 5M line | Done as rules (`vatMustRegister`, `vatOnSupplies`). VAT obligation not kept: the VAT due date is in no source here |
| Instalments | Schedule computed from the pack's sourced dates and line (`instalmentSchedule`); not kept: no approved control in mockup 09 to create them |
| Ordinary income tax | Amount from the pack's sourced bands (existing `incomeTax`); return due date in no source; not kept |
| KES conversion | Blocked: needs columns; proposal in doc 15 §A.6 |
| Resident WHT 5%, KES 24,000 monthly exemption | Done: `residentProfessionalWht`, pack field `residentFeesExemptMonthlyUpToMinor` |
| Mark filed | Not built: mockup 09 shows "Filed" but no mark-filed control |

| Command | Result |
|---|---|
| `flutter test test/domain test/features/tax test/data/tax_obligations_test.dart` | **1633 passed** (new `test/domain/tax/tax_obligation_rules_test.dart`) |
| `flutter analyze --fatal-infos --fatal-warnings` | **No issues found** |
| `dart tool/layers.dart` / `dart tool/duplication.dart` | 13 baseline breaks; 1105 lines (budget) |
| `flutter test test/core test/config` | **156 passed** |
| `tool/check --fast` | Format step failed only on another agent's uncommitted `test/money_audit/consulting_october_acceptance_test.dart`; my files format clean, the remaining steps were run one by one above |

No expected value changed.

## Run 47 — Release gate §1/§2: minor units, carrying value, fingerprints

| Item | Result | Evidence |
|---|---|---|
| Minor units per currency in Books and settlement (JPY 0, KWD 3) | **Fixed.** `postInvoice` valued invoice amounts as if both currencies had two decimals; a third-currency receipt (`_thirdCurrencyValue`) did too (KWD receipt 10× too large). Both now use `convertMinor`. Journal rates checked to turn JPY lines back into their KES value | `test/domain/books/consulting_minor_units_test.dart` (JPY, KWD, journal rates), `test/money_audit/consulting_minor_units_test.dart` (JPY invoice settled in KWD: Books, Payments to match and `realisedFx` agree). Commit 80d8fa2 (landed inside a concurrent tax commit through the shared index; the change is only `books_posting.dart`, one line of `consulting_billing_repository.dart` and these two tests) |
| Carrying value for invoices with two rates | **Fixed.** A part payment relieved applied × fees rate even when reimbursements were booked at another rate, so the last part took the difference. With two rates a part now relieves its share of the carrying value; one rate keeps doc 18 §6.4 | `two rates on one invoice: a part relieves its share of carrying`; commit 80d8fa2 |
| Same-currency foreign settlement | **Verified.** EUR paid on a EUR invoice keeps the carrying value as its cost, no FX until conversion (doc 16 §5.1); the line-rate journal cannot hold a revaluation without an amount | `EUR received for a EUR invoice: cash at carrying value, no FX yet` |
| Journal fingerprints | **Fixed.** `ConsultingJournal.signature` counted rows and largest ids; an edited payment, write-off, base currency or space kind left stale postings. Now a SHA-256 of every column of every source row, space kind and base currency | `test/money_audit/consulting_journal_dependencies_test.dart`; commit f6814e0 |
| Null-memo entries outside the duplicate guard | **Blocked: schema.** Proposed v84 in doc 15 §A.6 | — |

`flutter test test/money_audit test/domain/books test/domain/consulting test/data/journal_sync_test.dart test/data/journal_repository_test.dart`: 243 passed. No expected financial value changed.

## Run 47 — October invoice acceptance end to end (release gate §4)

| Command | Result |
|---|---|
| `flutter test test/money_audit/consulting_october_acceptance_test.dart` | **10 passed, 1 skipped**: figures add up (22 weekdays, 176 h, USD 263.35 × 0.947 = EUR 249.39, also per supplier 109.85 + 139.54); issued INV-2026-001 with fees 1,320.00, reimbursement 249.39, KES 194,488.80 + 36,745.12 = 231,233.92, hours on three engagements; same after closing and reopening the file; package PDF (through `InvoiceSender.packageFile`) shows the totals, reference line and the three projects, says "This is not an eTIMS tax invoice", no other eTIMS or QR text and no image; Books: owed to you EUR 1,569.39, professional fees -1,320.00, recoverable -249.39, nothing as revenue, rebuild adds nothing; EUR payment: paid, FX 0, no residue; KES 230,000.00: paid, realised FX loss KES 1,233.92, no residue in transit or payments to match; P&L EUR income is professional fees only, KES costs hold the FX loss, billing position as at 30 Nov and 1 Nov; online EUR/KES 151.2 offered but 147.34 typed is kept, rates frozen after issue. Skipped: recoverable clearing (needs an unapproved column, doc 15 §A.6) |
| `flutter test test/features/consulting/october_acceptance_flow_test.dart` | **1 passed**: Fri 30 Oct logged on the timesheet on the Advisory project (new project picker, mockup 11 A), both costs approved on Expenses at the typed basis as paid on the client's behalf, Advisory engagement 32.0 h → Bill unbilled time → Preview · 176.0 h + 2 expenses → draft EUR 1,569.39 → manual 147.34 → confirm → issued; online fetches 0 |
| `tool/acceptance_package.sh` | wrote `docs/audit/acceptance/october-invoice-package.pdf`, `october-invoice-summary.json`, `october-reconciliation.md` |
| `flutter test test/money_audit test/features/consulting test/domain/hours test/features/invoices` | **260 passed, 1 skipped** |
| `flutter test test/features/hours test/features/review/review_draft_time_test.dart test/data/consulting_clients_test.dart test/data/consulting_billing_migration_test.dart test/data/consulting_screen_support_test.dart` | all passed |

Defects found and fixed: the package timesheet showed EUR 0 for every
consulting day (day-rate entries have no hourly rate); `HourEntry` now
bills days × the kept day rate. The time entry sheet had no project
picker (approved mockup 11 A); added, with `logTime(engagementId:)`.
Not fixed (needs schema approval): Recoverable from clients keeps
EUR -249.39 after settlement (doc 15 §A.6). Noted: whole amounts print
without cents on the PDF ("1,320"). No expected financial value changed.


## Run 49 — Release gate §1/§2: remaining Books, payments, tax and ledger items

Each item: a test written first to reproduce, then the fix (or the test
kept as verification when it passed as written). Run in the foreground in
a copy of the tree at HEAD plus these changes only, because another
agent's uncommitted schema v84 work did not compile in the shared tree.

| Item | Result | Evidence |
|---|---|---|
| Overpayment in the invoice's own foreign currency | **Fixed.** EUR overpaid on a EUR invoice was a posting gap ("no confirmed value"); it is now held at the invoice's accounting rate, as its cash is (doc 16 §5.1) | `release_gate_books_test.dart` "EUR overpayment of a EUR invoice"; commit 41970ed |
| Foreign client credit: refunds, releases, credit applied | **Fixed.** A EUR refund was a gap; credit applied to another invoice debited Client credit at the new invoice's rate, leaving KES on Client credit with no EUR. Each use now takes its share of the credit as held (a monetary item at historical cost); applied at another rate, the difference is realised FX (KES 133.00 loss in the test) | "EUR credit refunded", "EUR credit applied … at another rate"; 41970ed |
| Monetary asset valuation (cash, receivable, credit) | **Verified** with the above and the statement test: receivable at 147.34 until settled, cash at its received KES, credit at its historical value, no residue on the bridge in KES | `statement_balances_test.dart`; 899c2ab |
| Multi-invoice payment allocation | **Fixed / completed.** `recordPayment` and `matchPayment` refused a receipt already paying another invoice. `payInvoices` pays several invoices of one client from one receipt, all or none, within its amount; the receipt is offered again for what it has left; another client is refused. CW-09: suggestions never set KES and USD invoices together | "multi-invoice payment allocation" group (4 tests); `invoice_payment_test.dart` CW-09; commits 55a7158, 1760a04 |
| Classification after matching, unlinking, reversal | **Verified.** Income-filed receipt: income until linked; matched later and split over two invoices, income replaced once; one part reversed with a reason, that part is income again and the invoice owed again; originals kept | "classification after matching, unlinking and reversal"; 55a7158 |
| Tax-payment allocations | **Fixed.** `allocate` trusted the caller's amount. Now checked against the transaction: live KES outflow, not deleted, the recorded amount, never past it. Allocations a later edit no longer covers are kept, counted only up to the payment and listed (`allocationProblems`) | `tax_obligations_test.dart` group (5 tests, 4 failed before); dcfb350 |
| Reimbursement end to end | **Fixed.** Nothing wrote `reimbursable_expenses.transaction_id` (shipped in v80), so an on-behalf cost stayed an expense and Recoverable went below zero at issue. `linkExpensePayment` + supplier posting (spending replaced by Recoverable); invoice issue clears it; settlement once. Paid in USD and recovered in EUR: each currency clears, the KES difference stays on Recoverable as a posting gap (not guessed as FX) | "on behalf: supplier paid, invoiced, settled", "USD 263.35 paid, EUR 249.39 recovered"; 2db0be7, 0aefe30 |
| Posting gaps in Books and on invoices | **Data built, UI blocked.** `ConsultingJournal.gaps()` lists every gap (invoice, credit, supplier) with its invoice. No approved mockup has a posting-gap row on Books or the invoice screen (mockup 03's Data health is the balance check, mockup 16 has no such line), so nothing is shown yet | "posting gaps collected" group; 0aefe30 |
| Tax obligation amendments | **Blocked: schema.** Proposed in doc 15 §A.6 (amendments table; originals never rewritten) | — |
| Existing duplicates (v82) | **Fixed.** Data health "Duplicate records" names the journal entries that keep the guard out. Found: a repost reverses such a pair, so the ids show only until the journal is rebuilt | `data_health_test.dart` "journal entries that keep the v82 guard out"; 13739c7 |
| Closed periods | **Verified for every journal path** (one funnel, `_JournalWrites`): transaction added, edited, deleted; invoice payment; payment reversal; write-off; client credit; October invoice; supplier link. October's balances stay as closed, nothing dated October recorded after, changes post forward. **Open finding:** Books also adds, live and outside the journal, credit sales and purchases, stock, withheld tax, hand-payment interest and debt interest adjustments (`Books.of`); a change dated in a closed month there changes that month's report. Routing them through the journal is design work, not done | `closed_period_paths_test.dart` (9 paths); 350f6de |
| Statements | **Added.** P&L by month, balance sheet, receivables and cash at each month end, net assets = profit, nothing left on Currency exchange, transit or Payments to match in KES | `statement_balances_test.dart`; 899c2ab |
| Exchange bridge per currency (acceptance agent's question) | **Intended.** Currency exchange keeps EUR +x and KES −(x at the rate) per currency: a trading account whose KES value is zero, asserted in the statement test | 899c2ab |

| Command | Result |
|---|---|
| `flutter test test/money_audit test/domain/consulting test/domain/books test/data/journal_sync_test.dart test/data/journal_repository_test.dart test/data/expense_basis_test.dart test/data/period_close_journal_test.dart` | **267 passed**, 1 skipped (acceptance agent's on-behalf test) |
| `flutter test test/features/balances` | **59 passed** |
| `flutter test test/features/tax test/data/tax_obligations_test.dart` | **16 passed** |
| `flutter test test/domain/documents test/features/consulting` | passed (with the above, 232) |
| `flutter analyze` on every changed file | **No issues found** |

Pre-existing failure, not from this run: `test/data/journal_guard_migration_test.dart`
"from 81 without conflicts" expects `user_version` 82 and gets 83 (the
v83 step landed after it). No expected financial value changed.

## Run 49 — Schema v84: statutory KES conversion (owner approved 2026-12-15)

| Item | Result | Evidence |
|---|---|---|
| `transactions.tax_kes_amount_minor`, `tax_kes_rate_micros`, `tax_kes_rate_source` | **Built** as `_addTaxKesColumns` (v83 → v84), nullable, additive, no backfill: existing rows stay NULL ("needs rate") and every other column reads the same | `test/data/tax_kes_columns_migration_test.dart`; every version 1–83 → 84 with balances, row counts and journal totals unchanged in `test/data/upgrade_every_version_test.dart` |
| Rate control | `TaxRepository.setTaxKesRate`: rate typed by the person or taken from an optional suggestion, KES amount by `convertMinor` (BigInt, minor digits: USD 263.35 at 129.123456 = KES 34,004.66; JPY 1,234,567 at 0.861234 = KES 1,063,251.08); a set rate is refused unless `replace: true`; `fx_rate_micros` never touched | same file |
| Tax figures | Non-KES income counts at its stored rate; otherwise listed per currency as "needs a KES rate; not counted yet" on the Tax screen (EUR 1,569.39 at 147.34 = KES 231,233.92) | `test/domain/tax/tax_kes_conversion_test.dart` |
| VAT and income return due dates | Owner decision: stay unsourced. `TaxObligationsRepository.record` refuses `vat` and `income`; the rules list says "verify with KRA" instead of a date | `VAT and income return obligations are not kept` |

Commands (foreground, ≤ 10 min each): `flutter test test/domain/tax test/features/tax test/data/tax_kes_columns_migration_test.dart test/data/tax_obligations_test.dart test/data/upgrade_every_version_test.dart test/data/upgrade_safety_test.dart test/data/app_database_test.dart` and the v80–v83 migration tests: all passed (the v82 and v83 tests now expect the latest version instead of a fixed number). `dart tool/layers.dart`: 13 old breaks, none new; `dart tool/duplication.dart`: 1091 lines (budget 1105; the rules list now builds each rule through one helper). `tool/check --fast` stops at Analyse on another agent's uncommitted `test/features/balances/balances_harness.dart`; my files analyse clean (`flutter analyze --fatal-infos lib test/data test/domain/tax`). No expected financial value changed.

## Run 50 — Schema v85: null-memo duplicate guard (owner approved 2026-12-15); mockups for approval

| Item | Result | Evidence |
|---|---|---|
| Guard on (source kind, source id, account, memo or empty, posting currency) for live entries | **Built** as `_guardNullMemoEntries` (v84 → v85); a new file gets it directly | `test/data/null_memo_guard_migration_test.dart`: from 84 without conflicts the guard is made; from 84 with two live null-memo entries every row is unchanged, the v82 trigger stays and `v85.conflictingEntryIds` = both ids; legitimate multi-entry postings pass (a transaction's own, account-side exchange and transfer exchange entries; same source on another account; consulting memos and currencies); an exact null-memo or exchange duplicate is refused with nothing half written; a reversal frees the key; rebuild twice adds nothing and an edit reposts. Every version 1–84 → 85 in `upgrade_every_version_test.dart` |
| Two live exchange entries per transaction | **Found legitimate** (moved-currency transaction that is also a cross-currency transfer leg); exchange entries also compare the posting account except Currency exchange (doc 15 §A.6) | `legitimate multi-entry postings still pass` |
| Data health | `journalGuardConflicts` (read by the Data health provider) now reports against the v85 key | — |
| v86 | Superseded: `reimbursable_expenses.transaction_id` exists since v80 and is linked by the Books work | — |
| Mockups | `09-tax-centre.png` revised (D Mark filed, E Create instalments); new `20-create-engagement.png`, `21-retainer-invoice-link.png`, `22-mark-paid-proof.png`, awaiting approval; no app UI | `docs/audit/gen09.js`, `gen20.js`–`gen22.js`, `mockkit.js` |

Commands (foreground, ≤ 10 min each): `flutter test test/data` 691 passed; `flutter test test/money_audit test/domain/books test/features/consulting test/features/balances test/features/tax` 361 passed, 1 skipped (the on-behalf test, left to the owner). `tool/check --fast`: all checks passed (layers 13 old breaks, duplication 1091 of budget 1105). No expected financial value changed.

## Run 51 — Schema v86 amendments, tax applicability, mockup 23, October on-behalf

| Item | Result | Evidence |
|---|---|---|
| `tax_obligation_amendments` | **Built** as `_addTaxObligationAmendments` (v85 → v86): additive, no backfill, CHECKs on non-blank reason and actor and amount ≥ 0, `supersedes_id` chain. `TaxObligationsRepository.amend`, `history`, `effectiveByObligation`, `excessByObligation`; `open()`, `allocate()` and the Tax screen's obligation rows use the amended figure | `test/data/tax_obligation_amendments_test.dart` (v85 file upgrades with balances and the obligation row unchanged; chain of two amendments, original untouched, newer pack never rewrites; reason required, filed needs amended return; KES 1,000.00 over-allocated after amending 3,000 → 2,000 is credit); every version 1–85 → 86 in `upgrade_every_version_test.dart` |
| Tax applicability | Audit: Tax centre link (Manage space), Insights tax card and report section, WHT certificates (Home "Needs you", consulting home) were already Business-only; the tax reminder now goes through `taxApplies` (Business, or `TaxSettings.optedIn`). New `taxAppliesProvider`, false while loading. No new UI: opting in has no control without an approved mockup, so Personal-only stays tax-free | `test/features/tax/tax_applicability_test.dart`: rule per space kind; student/Personal-only: none; consultant: shown; turned on: shown and kept |
| Mockup 23 | Drafted for approval | `docs/audit/mockups/23-posting-gaps.png`, `docs/audit/gen23.js` |
| October on-behalf test | **Unskipped, passes**: both supplier payments (USD 116.00, 147.35) from a USD account at KES 129.00 per USD, linked with `linkExpensePayment`; Recoverable from clients EUR = 0 after the EUR settlement. Without a rate on the payment the supplier side is a posting gap and the test fails at -24939 | `test/money_audit/consulting_october_acceptance_test.dart` 11 passed |

No expected financial value changed.

## Run 52 — Books adjustments in the journal, closed periods, invoice PDF amounts (owner approved 2026-12-15)

| Item | Result | Evidence |
|---|---|---|
| Credit sales, credit purchases, stock, withheld tax, interest adjustments | **Journal entries** (`adjustmentEntries`, `BooksAdjustmentsJournal`) with identities `<kind>/<id>/<event>/<currency>`, posted by memo through `_JournalWrites` (`JournalRepository._postKeyed`, shared with consulting) and reposted when the fingerprint of their tables changes (`tablesFingerprint`, shared with consulting). `Books.of` no longer adds them; `booksProvider` reads only the journal. They keep their own currency when read, as before, and stay out of `JournalBalances` (balances, Plan, tax parts) as before. No schema change | `lib/src/domain/books/adjustment_postings.dart`, `lib/src/data/repositories/books_adjustments_journal.dart` |
| Equivalence on existing data | **Equal**: old way (stored journal + the old read-time additions, copied verbatim into the test) and new way (journal only) give the same statement lines (every account's balance and movement, P&L lines, balance summary) for every month August–December, KES and USD, on 37 records of all five kinds plus transactions (over 100 lines compared) | `test/money_audit/adjustments_journal_equivalence_test.dart` |
| Rebuild twice | adds nothing (`rebuild`, a fresh repository's `rebuild`, `sync`: no change; one live entry per identity) | same file |
| Closed October, five kinds × add/edit/delete | October's Books unchanged, nothing dated October written after the close, the delta in the open period on its account, every forwarded entry's `reason` = "Correction to 2026-10 (closed): … [at 2026-10-14T09:00:00.000Z]", trial balance zero, another rebuild adds nothing (15 tests). The books now read a reversal posted forward out of a closed month together with the entry it reverses (`_currentOf`), so the closed month keeps its figures | `test/money_audit/closed_period_paths_test.dart` (group "books adjustments") |
| Invoice PDF amounts | every amount with the currency's minor digits ("1,320.00"; JPY 0, KWD 3), reference line included; October acceptance assertions updated to "1,320.00" and the package regenerated with `tool/acceptance_package.sh` | `test/core/money_format_test.dart`, `test/money_audit/consulting_october_acceptance_test.dart`, `docs/audit/acceptance/october-invoice-package.pdf` |

Test setup changes, no expected value changed: `sales_summary_test` and `loan_check_test` pass the entries through `journal:`; `tax_test` and `invoices_test` mark their database as the Business space their overrides open (withheld tax posts in a Business space by the database's own kind, as consulting does).

Commands (foreground, ≤ 10 min each): `flutter test test/money_audit test/domain/books test/features/books test/domain/ledger test/domain/sales test/core/money_format_test.dart` 595 passed; `flutter test test/data` 696 passed; `flutter test test/features/sales test/features/tax test/features/invoices test/domain/tax test/features/debts test/features/books test/features/consulting` all passed except the other agent's uncommitted `engagement_create_link_test.dart`. `tool/check --fast`: all checks passed (layers 13 old breaks, duplication 1091 of budget 1105). No expected financial value changed.

Future-dated adjustments now follow the books' "up to today" cut like every journal entry.

## Run 53 — Mockups 09 D/E, 20, 21, 22 built (owner approved 2026-12-15)

| Item | Result | Evidence |
|---|---|---|
| 09 D Mark filed, Undo with history | **Built**: `TaxFilingRepository` (`lib/src/data/repositories/tax_filing_repository.dart`), `FiledControl` | `test/features/tax/tax_filing_test.dart` (filed date set, amount unchanged, acknowledgement kept, undo kept in history) |
| 09 E Create instalments | **Built**: `instalmentOfferProvider`, `TaxFilingActions.createInstalments`, `InstalmentOfferCard` | same file: 2027-04/06/09/12 at KES 71,650 each (total 286,600), offered once, a later different offer rewrites nothing; at 2x text |
| 09 gating | `taxAppliesProvider` hides both controls when tax is off | `lib/src/features/tax/presentation/tax_filing_controls.dart` |
| 20 Create engagement | **Built**: `NewEngagementScreen`, `ConsultingClientsRepository.createEngagement`, route `consulting/client/:id/new-engagement` | `test/features/consulting/engagement_create_link_test.dart` (engagement row, day rate 60.00 EUR 480 min from 27 Nov, six retainer months; name required); at 2x text |
| 21 Link draft to a retainer month | **Built**: `RetainerMonthRow`, link sheet, `linkableDraftsProvider`, `RetainerSchedulesRepository.linkedInvoiceIds`/`unlinkDraft` | same file (draft offered, issued not; amount differs; linked stays draft; second month offers nothing; unlink); `client_workspace_test` now expects "Link invoice" on unlinked months |
| 22 Proof on mark paid | **Built**: `ProofFileField`, viewer, remove confirmation; `PlanPaymentsRepository.attachProof`/`removeProof`/`proof` | `test/features/plan/mark_paid_proof_test.dart` (one file per payment, replace deletes the old, remove keeps the payment paid; sheet flow at 2x text) |
| Accessibility | `test/screenshots/approved_mockups_screens_test.dart` with `ACCESSIBILITY=true` (the tool/accessibility.sh run, limited to these screens): 48 checks pass at 1, 1.3, 1.5 and 2x, light, dark and high contrast; text contrast 20 of 20 screens pass. Labels shortened where a floating label was cut at 2x | — |
| Screenshots | `docs/audit/screenshots/tax-mark-filed.png`, `tax-create-instalments.png`, `consulting-new-engagement.png`, `consulting-retainer-link.png`, `plan-mark-paid-proof.png` | — |

Found, not fixed (not these screens): the Plan screen itself overflows a row by 49 px at 2x text on a 432-point-wide phone; the proof widget test takes that one exception and fails on anything else.

Open: 20's projects with their own rate (needs a contract or a schema change; owner decision). Closed in run 55 (schema 87).

Commands (foreground, ≤ 10 min each): `flutter test test/features/consulting/engagement_create_link_test.dart test/features/consulting/client_workspace_test.dart test/features/plan/mark_paid_test.dart test/features/plan/plan_screen_test.dart test/features/tax/tax_test.dart test/features/tax/tax_filing_test.dart test/features/plan/mark_paid_proof_test.dart` 33 passed. `tool/check --fast`: all checks passed (layers 13 old breaks, duplication 1091 of budget 1105). No schema change; no expected financial value changed.

## Run 53 — Withheld-tax gate; stock bought to sell, interest paid by hand and owed before in the journal (owner approved 2026-12-15)

| Item | Result | Evidence |
|---|---|---|
| Withheld-tax gate (regression from run 52) | **Fixed**: the Books note the open space's kind on the database (`BooksAdjustmentsJournal.noteActiveSpace`, an app setting, no schema change); withheld tax and owed-before post when the database **or** the open space is a Business, as before. The `tax_test`/`invoices_test` setup workaround of run 52 is removed, so they run on unmarked databases again | `an unmarked old database open as a Business space still posts withheld tax`; `test/features/tax`, `test/features/invoices` |
| Stock bought to sell, interest paid by hand, owed before the records | **Journal entries** like the five (`restock/<tx>/restock/<cur>`, `handPayment/<payment>/interest/<cur>`, `owedBefore/<id>/owedToYou|owedToSuppliers/<cur>`), through `_JournalWrites`; fingerprint extended with `loan_payments`, `lent_loans`, `accounts` and the restock transactions' own entries. `Books.of` now takes only the journal; `booksProvider` passes nothing else | `lib/src/domain/books/adjustment_postings.dart` |
| Equivalence | **Equal** on every open month and statement line (August–December, KES and USD), now with 53 records of all eight kinds | `test/money_audit/adjustments_journal_equivalence_test.dart` |
| Closed October | add/edit/delete for stock bought to sell, interest paid by hand and a customer owed before (9 more tests, 24 in the group): October unchanged, delta forward with its reason, trial balance zero, rebuild adds nothing. A supplier owed before is dated at the books' start (an account opening), so not tested in a closed month. Deleting a credit sale now also deletes its credit in the test, as otherwise the customer's debt correctly stays as owed before | `test/money_audit/closed_period_paths_test.dart` |

Commands (foreground, ≤ 10 min each): money_audit, books, ledger, sales, tax, invoices, debts 689 passed; `test/data` 696 passed; `tool/check --fast` all passed (layers 13, duplication 1091 of 1105). No expected financial value changed.

## Run 54 — Mockup 23 built; mockups 24 and 25 drafted (2026-12-15)

- `test/features/consulting/posting_gaps_test.dart` (3): a supplier payment without a rate is listed with Partial at 2× text; with a rate there is no gap; the difference sheet shows "KES 1,552.67 more recovered than paid" and "Needs a decision", with no posting action.
- `flutter test test/features/consulting test/features/business_insights test/screenshots/approved_mockups_screens_test.dart --dart-define=ACCESSIBILITY=true`: 126 passed, no accessibility failures (new screen `books-posting-gaps`).
- Screenshot: docs/audit/screenshots/books-posting-gaps.png.
- Mockups 24 (turn on tax) and 25 (amendment history) drafted with gen24.js / gen25.js; no UI built.
- Plan screen 2× text overflow (49 px, group legend row) fixed: the legend text wraps inside its Wrap. mark_paid_proof_test no longer absorbs it; `test/features/plan` 43 passed.

## Run 55 — Mockups 24 and 25 built; schema 87 (owner approved 2026-12-15)

| Item | Result | Evidence |
|---|---|---|
| Upgrade every version → 87 | 1–86 each upgrade with both account balances unchanged, integrity ok, version 87 | `test/data/upgrade_every_version_test.dart` (86 passed) |
| `tax.filed` migration | v86 file: every obligation column unchanged, `kra_acknowledgement` filled only from a non-blank readable setting (trimmed), blank and unreadable settings skipped, all app settings kept, a second run changes nothing; Mark filed writes the column | `test/data/schema_v87_migration_test.dart` (3) |
| Project-rate billing | Reporting at EUR 70/day and Advisory on the engagement's EUR 60/day: October fees EUR 100.00; hourly engagement EUR 37.50; project rate 0 refused; the September invoice (EUR 165.00) and its lines identical before and after, and after a v86 → v87 upgrade | `test/money_audit/engagement_project_rates_test.dart` (4) |
| Certificate amount | Golden EUR 1,000 at 147.34, EUR 66.00 withheld: one gap; certificate KES 9,695.40 clears it, WHT credit KES 9,695.40, realised FX loss KES 29.04, receivable EUR 934.00 (as doc 18 §6.5); a recorded amount is never overwritten; entering it on the invoice card at 2× text resolves the card | `test/money_audit/wht_certificate_amount_test.dart` (3) |
| 24 and 25 widgets, 2× text, contrast | Turn on (Not now keeps it off; confirm turns it on with the date and the Tax centre link; off again), `textContrastGuideline` and `labeledTapTargetGuideline` met; amend unfiled (reason required, From/To row, obligation row untouched), amend filed (amended return required and listed), hidden with tax off | `test/features/tax/turn_on_and_amend_test.dart` (5) |
| Accessibility harness | `tax-turn-on` (+ confirm, on), `tax-amendment-history` (+ amend sheet), `consulting-engagement-projects`, `invoice-certificate-amount` at 1, 1.3, 1.5, 2× light/dark and high contrast: 40 passed. A file name with hyphens breaks across lines at 2×, so the amended return sits on its own line | `test/screenshots/tax_and_rates_screens_test.dart --dart-define=ACCESSIBILITY=true` |
| Screenshots | docs/audit/screenshots/tax-turn-on.png, tax-turn-on-confirm.png, tax-turn-on-on.png, tax-amendment-history.png, tax-amend-sheet.png, consulting-engagement-projects.png, invoice-certificate-amount.png | — |

Commands (foreground, ≤ 10 min each): `flutter test test/money_audit test/features/tax test/features/consulting` 285 passed; `flutter test test/data` 700 passed; profile, look, backup, device warning and close screens 38 passed; `tool/check --fast` all passed (layers 13 old breaks, duplication 1091 of budget 1105). No expected financial value changed; one test's expected schema version now reads `AppDatabase.latestSchemaVersion` as the others do.

## Run RC — release candidate at 54fb30f (owner brief §6)

On the first pass at `51388b9`, two tests failed. Each was fixed in its own
commit, then every check was run again on `54fb30f`.

- `perf/hot_paths_benchmark_test.dart` "journal": the first sync took 33.6 s
  against an 8 s ceiling. The v85 guard trigger searched by account, and
  `4e2239d` keeps it on the source index.
- `widget/about_you_test.dart`: the test still expected the plan item that
  06875b6 removed. `54fb30f` fixes it.

Logs are in `docs/audit/rc/logs/`.

| Command | Result |
|---|---|
| `flutter analyze --fatal-infos --fatal-warnings` | No issues found |
| `flutter test`, by top-level directory | **5,122 passed, 0 failed, 213 skipped** (1 Firefly integration, needs a server; 212 screenshot tests, run only by the screenshot and accessibility scripts) |
| `flutter test test/money_audit` | 211 passed |
| `tool/check` (full) | **All checks passed** (2,520 s); dependency scan: no issues (local OSV DB); Gradle scan skipped (no Android SDK) |
| `tool/accessibility.sh` | 2,421 passed; text contrast 1,060 of 1,060 |
| Migration tests (all `test/data/*migration*`, upgrade_every_version, upgrade_safety, upgrade_balances) | 170 passed |
| End-to-end acceptance (October, statement_balances, closed_period_paths, equivalence) | 77 passed |
| `tool/acceptance_package.sh` | 11 passed; JSON and reconciliation identical, PDF differs only by document ID |
| `flutter build apk --release` | not possible locally (no Android SDK); signed APK from CI test-apk.yml |

No expected financial value was changed. CI links and results are in
[rc/HANDOVER.md](rc/HANDOVER.md).

## Run RC2 — owner review corrections (2026-12-15)

| Item | Value |
|---|---|
| Commits | `9b909a7` fix(tax), `af89b16` fix(consulting), `8e17a71` test import order |
| Affected suites (money_audit, data, features/consulting, features/tax, domain/consulting) at `af89b16` | 1,035 passed, 0 failed |
| `tool/check --fast` / full at `8e17a71` | `--fast`: all checks passed (73 s). Full: all checks passed (2,401 s), 5,140 passed, 0 failed, 213 skipped; accessibility 2,421 passed |
| CI / APK | see [rc/HANDOVER.md](rc/HANDOVER.md), "Release verification status" |

New tests: `test/money_audit/consulting_supplier_transaction_changes_test.dart`
(10), `test/domain/consulting/convert_by_inverse_test.dart` (4), 4 new in
`test/data/tax_obligations_test.dart`, and the problem shown in
`test/features/tax/tax_test.dart`. No expected value was changed.

## Run XP — Personal and Consulting experience (2026-12-16)

Branch `feat/personal-and-consulting-experience`, draft PR #628. Run on a
clean checkout of `96586a4`.

| Item | Value |
|---|---|
| Phases | A (current gap vs earlier differences), B (Safe to spend first, Financial health, Calculation, reported issues per mockups 08/09), C (consulting tabs and Add menu), D (Clients list), F (invoice filters), V1 vendors (v88), V2 imports (v89), V3 work times and calendar (v90). E (KCB M-PESA rule) waits for a redacted sample |
| `tool/check` (full) | **All checks passed** (3,339 s): 5,238 passed, 0 failed, 213 skipped |
| Accessibility (in `tool/check`, same as `tool/accessibility.sh`) | 2,421 passed; text contrast 1,060 of 1,060 |
| `tool/check --fast` after each schema phase | passed (V1 211 s, V2 79 s, V3 286 s) |
| Migrations | v88, v89, v90 each tested from the previous version, run twice, and in the every-version upgrade and step-failure paths |

The RCA characterisation test (`test/domain/ledger/mpesa_reconciliation_rca_test.dart`)
now asserts the corrected behaviour (M1, M2): a historical gap is an earlier
difference, only the latest reported balance is a current gap. No expected
financial value was changed.

Fixed during the run: the Layers rule (Clients screen imported a
repository), the duplication budget (shared list screen, form sheet parts
and contact field rules), and invoice totals cut at 2x text.

## Run ID — Intelligence design implemented (owner approved 2026-12-16)

Branch `feat/personal-and-consulting-experience`, draft PR #628, from
`c6af5f1` to `af12fa8`. Decisions D-1, D-2, D-4, D-5, D-7, D-N, D-L,
D-T (Begging kept), schema SC-1, SC-2, SC-3, SC-5 to SC-9 (v91, v92),
and the system-category visibility rule. SC-4 and SC-10 not built.

| Item | Value |
|---|---|
| `tool/check` (full) at `121298b` | every step ok except Tests: 5,289 passed, 235 skipped, 3 failed, all in `test/widget/narrow_phone_text_test.dart` (Financial health pushed below the first screen by the new Insights sections). Fixed in `af12fa8`; that file then passed 6 of 6 and the Insights tests 23 of 23 |
| `tool/check` (full) at `e3f50eb` | every step ok except Accessibility: tests 5,265 passed |
| `tool/accessibility.sh` at `af12fa8` | 2,523 passed, 8 failed, all in `test/screenshots/experience_screens_test.dart` (the consulting work, `91f99e6`): `exp-home-open-issue` at 1.3x, 1.5x and 2.0x (the issue-report button sits off screen in its sheet), `exp-import-preview` at 2.0x; light and dark each. None is in a screen this run changed |
| `tool/check --fast` before each push | passed every time (79 s to 268 s) |
| `tool/check` (full) at `53cc136` | every step ok except Tests: 5,290 passed, 235 skipped, 2 failed, both `test/routing/iphone_list_end_test.dart` at 2.0x (a Financial costs or Priorities line squeezed its label beside a wide amount). Fixed in `9bdeda2` (the shared label and value row); that file then passed, with the Insights tests (19 of 19) |
| `tool/accessibility.sh` at `9bdeda2` | 2,531 passed, 0 failed; text contrast 1,124 of 1,124 screens. The 8 earlier failures fixed in `29332c4` (import column choices wrap and its buttons grow at large text) and `53cc136` (the test scrolls the sheet's button into view) |
| Migrations | v91 (category controls, system backfill) and v92 (merges, priorities, leakage assessments and events, budget revisions, cost type) each from the previous version, twice, and in the every-version upgrade and step-failure paths (`test/data/intelligence_schema_test.dart`, `migration_verification_test.dart`) |
| Reconciliation (§16) | the priority breakdown and Financial costs add up to the month's spending, no double counting (`test/domain/priorities/spending_priorities_test.dart`); the restructure leaves the month total unchanged (`test/data/category_template_test.dart`); a hidden system category changes no total (`test/features/payees/system_category_visibility_test.dart`) |

Expected values changed by an approved metric change, not to pass a test:
leakage (D-L) no longer counts fees or whole leak-type payee amounts, so
the leakage tests assert the fee figures as financial costs instead, the
Health Index leakage share reads confirmed leakage, and the zero-budget
alert has no share (B-3). Begging is confirmed leakage by the category,
restoring the 20,000 in `begging_seed_migration_test.dart`. One picker test
now chooses Family support, since Tax hides while Tax computation is off.
No other expected financial value changed.

## Run ID — Wrapped financial integrity (owner's brief, 30 Dec 2026)

Branch `fix/wrapped-financial-integrity`, from `b66b28b` (`dev`). Your year
now reads every figure through the shared query layer (`LedgerQueries`),
so for the same space, currency and days it agrees with Home, Ledger and
Insights (DB-24, L1).

| Item | Value |
|---|---|
| `flutter analyze --no-pub` | no issues |
| `dart run tool/layers.dart` | no new breaks; 13 old ones in the baseline |
| `tool/check --fast` | all checks passed (94 s) |
| `flutter test --no-pub -j 8` at `8b8360a` | 6,635 passed, 365 skipped, 0 failed |
| `tool/accessibility.sh` at `8b8360a` | 3,191 passed; text contrast 1,384 of 1,392: the 8 short were `your-year-quiz-revealed` and `your-year-business-quiz-revealed` in four themes (a wrong answer's words faded to 60%) |
| `tool/accessibility.sh` at `86c1274` | 3,191 passed, 0 failed; text contrast 1,392 of 1,392 (fixed in `86c1274`: the frame fades, the words stay white) |
| Agreement (`test/features/wrapped/wrapped_agreement_test.dart`) | Personal, two businesses and a business-only person over in-memory databases: Your year's money received 50,000, money out 12,850, savings 5,000 and debt repaid 300 equal Home's month, Insights' totals and the query layer's; each business's profit is its own Profit and Loss (11,980 and 38,000), none counted in Personal |
| Integrity (`test/domain/wrapped/year_integrity_test.dart`) | a currency with no rate is in no total and is disclosed; Fuliza borrowing (1,500) and principal kept back (1,000) are neither money in nor out, access fees (15) are financial costs; savings and investments (26,000) are saved, returns (1,500) income; days before the records are never no-spend days; partial and leap years compare the same days |

Expected values changed by the owner's brief, not to pass a test: the
23 Dec decision to keep the #588 ledger-level rule in Your year is
superseded, so `year_ledger_level_test.dart` now asserts that Your year
equals the Home months (its control values, 50,000 in and 4,010 out, are
unchanged), `year_kept_test.dart` asserts net cash flow and the savings
rate worked out apart (worked by hand in its comments), and
`year_review_test.dart` asserts the steady-payday rule, financial costs
in place of small leaks and invoice timing in place of a 30-day default. No expected value in `test/money_audit/` changed.
