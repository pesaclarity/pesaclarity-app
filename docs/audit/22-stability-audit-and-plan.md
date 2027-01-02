# 22. Stability release: audit and plan

Baseline: `dev` at `64aa05a` (26 December 2026). `main` is 0.8.1. 0.8.2 is held for SB-1 ([#654](https://github.com/pesaclarity/pesaclarity-app/pull/654)).

The brief: financial reliability, data integrity, architectural consistency and production readiness, with no feature expansion and no redesign.

## 0. Method

- Five read-only reviews of the code at `64aa05a`, one per area: Safe to spend and budgets; net worth and Fuliza; FX and withholding; single source of truth; data safety and security.
- Every P0 was then checked again by hand at the line cited.
- `test_audit/` was run on `64aa05a`: 9 passed and 9 failed (§5).
- Doc 21's statuses were not taken on trust: each item cited here was re-read in the code.

**Status**
- **Open**: not fixed.
- **Partly**: part is fixed, and the row says what is missing.
- **Resolved**: fixed in code with a proving test (§6).

**Priority**
- **P0**: a user sees a wrong money figure today, or data can be lost.
- **P1**: an inconsistency, a missing safeguard or a figure that is wrong only in some cases.
- **P2**: hardening.

**Schema**
- **none**: no schema change.
- **additive**: a new column, index or trigger.
- **rebuild**: a table is rebuilt. Additive and rebuild changes need owner approval (AGENTS.md).

## 1. P0

| ID | Defect | Root cause | Components | Acceptance (worked by hand) | Schema |
|---|---|---|---|---|---|
| SB-1 | Safe to spend sets nothing aside for unpaid bills, except on the Until next money path | The bill reserve lives only in `UntilNextMoney` | `safe_to_spend.dart:100`, `usual_spending_safe.dart`, Home, daily amount, notification, Ask | Usual spending: usual day 1,500, On hand 19,000, Rent 18,000 due shows **1,000** (fixed in #654). Monthly: 14 Dec, On hand 20,000, Rent 18,000 due 28 Dec, budget left 18,000, 18 days shows **111.11**, not 1,000 | none |
| SB-2 | The monthly figure is shown when On hand is unknown | `safe_to_spend.dart:100`: "the budget alone sets the limits"; encoded by `safe_to_spend_cash_cap_test.dart:25` | Home, notification, Ask | Bank with no anchor, budget 31,000: **no figure** anywhere | none |
| SB-3 | The monthly caption ignores the On hand cap | `personal_home.dart:391` divides the budget only; `monthlyLines` has no cap line | Home card | Budget 30,000, On hand 6,000, 30 days: figure and caption **200**, with a cap line | none |
| SB-4 | The notification and Ask always use the monthly figure | `reminders_controller.dart:286`, `app_ask_data_source.dart:62` read `safeToSpendTodayProvider` | Notification, Ask | Irregular income, On hand 4,500 (4,050 spendable), 9 days: Home, notification and Ask all show **450** | none |
| SB-5 | Cash never counted is spendable in full | Every agent withdrawal adds Cash in hand; cash is never "unknown" (`bank_balances.dart:38`) | On hand, Safe to spend | 3 withdrawals of 5,000, nothing counted, M-Pesa 2,000: starts from **2,000**, cash flagged unverified (**decision D-2**) | none |
| SB-6 | A guessed category alone pays an unmarked bill | `MonthReview.of` (`month_plan.dart:355`) adds every entry to its category and never checks `categoryIsAuto` | Plan Done, Coming up, reminders, bill reserve, forecast | Rent 32,000 unmarked plus a 32,000 send guessed as Rent: Rent stays **32,000 unpaid** and reserved, with a "Same payment?" question | none |
| NW-1 | Net worth takes the larger of two debt totals | `net_worth.dart:154`: `max(debts, outside)`, "never their sum"; encoded by `net_worth_borrowed_audit_test` | Goals net worth, `LedgerQueries.debt()` | Bank loan 50,000 in Debts plus an unrelated 30,000 not in Debts: liabilities **80,000** (today 50,000), with an open "Is this one of your debts?" item | rebuild: `reconciliation_items.subject_kind` CHECK |
| FZ-1 | Fuliza owed disappears after 3 months without a Fuliza message | `journal_repository.dart:1772`: `counted: seen`, a display rule deciding what is owed | Net worth, Debts, Balances | 2,020 owed since 1 Aug, then only bank records to 2 Nov: **2,020** still owed, plus a "still owed?" item (**decision D-1**) | none |
| FX-1 (C7) | Rates kept in micros drift | Rate kept KES→USD at 6 decimals (4 significant digits), then inverted as a double | Card twins, payment rate card, journal, transfers | USD 1,000.00 that took KES 130,000.00 moves the account by exactly **130,000.00** (today 130,005.20). `test_audit` C7a/C7b pass | additive: `fx_rate_num`, `fx_rate_den` |
| WH-2 | A foreign withholding with no rate is dropped on the older path | `invoice_payments.dart:365`: `if (rate == null) return;` | Tax, receivables | USD 50.00 withheld with no rate: one pending item of **USD 50.00**, tax credit 0 | none |
| SS-1 | A statement import overwrites a verified opening and keeps nothing | `statement_imports_repository.dart:85` ignores `openingBalanceSource` | Balances, On hand, net worth | Typed 50,000 on 1 Dec, November statement 30,000 → 48,000: opening **30,000** on 1 Nov, the 50,000 kept as an observation, one open item of **2,000** | none (kinds exist) |
| DS-1 | Restore deletes the working database before the backup is migrated | `local_database_backup.dart:229` deletes `.before-restore`; migration runs on the next open | Restore | A v86 file with a failure injected at a later step: live file **byte-identical**, error shown. After a good restore the old file is kept for undo | none |

## 2. P1

| ID | Defect | Fix (acceptance) | Schema |
|---|---|---|---|
| D15 | Unfiled money in counts as income in a business space | **Owner decision, 26 Dec:** it waits for review, as in Personal. `test_audit` D15 passes: unfiled KES 200,000 bank inflow is not turnover | none |
| SB-7 | Undated and overdue obligations are put on the month's last day, then dropped | November arrear 5,000, payday 25 Dec, today 10 Dec: 5,000 reserved | none |
| SB-8 | Debts' instalments and tracked subscriptions are not reserved | KCB minimum 5,000 due 15 Dec: reserved, or "amount missing" shown | none |
| SB-9 | Early and outside payments land in the wrong period | Rent paid 29 Nov: December's Rent paid; Insights November cash out 32,000 | additive: bill payment `period` |
| SB-10 | A Make it last pin can exceed what the money allows | Start 3,200, 10% buffer, 9 days, pin 800: **320** | none |
| SB-11 | Some failed reads become 0 (`balances_providers.dart:456,485`) | A failed read means On hand unknown, so no figure | none |
| SB-12 | A waiting mark naming an in-app account touches no balance | Reserve it until matched | none |
| SB-13 | The invoice auto-settler matches on the first word of a name (`invoice_providers.dart:338`) | "John Kamau" invoice and "JOHN OTIENO" receipt: suggestion only | none |
| NW-2 | Fuliza typed into Debts is de-duplicated by amount | Line 1 owes 1,000 in the journal, a Debts "Fuliza" of 1,000 is for line 2: **2,000** | additive: debt → account |
| NW-3 | An overdraft counts twice | Bank −20,000 plus Debts "Overdraft" 20,000: net worth **−20,000** (today −40,000) | additive (same link) |
| NW-4 | "How much do I owe?" differs between Ask, Debts and net worth | Fuliza 1,010, Debts 50,000, outside 30,000: all three show **81,010** | none |
| FZ-2 | Typing a positive M-Pesa balance clears Fuliza without proof | Track off, 1,010 owed, wallet 0, typed 500: correction 500, 1,010 stays owed, a question opens | none |
| FZ-3 | Debts shows one line's Fuliza (`debts_overview_provider.dart:170`) | Line 1 owes 1,010 and line 2 owes 505: **1,515**, two cards | none |
| LN-1 | "Lender says more than records" has no question | SACCO 12,000, records 10,500: a card asks about 1,500 | none |
| FX-2 | `CurrencyConverter` works in doubles | Own rate stored as 1292025/10000; USD 1,000.00 gives exactly KES 129,202.50 | none |
| FX-3 | Consulting functional values drift in the stored postings | Journal Owed to you equals `InvoiceBooks`: KES 1,421,468.29 | additive: `postings.functional_minor` |
| FX-4 | Each journal line is converted alone; the leftover goes to the largest line | USD −0.06, 0.03 and 0.03 at 129.2025: exactly −775, 388 and 387 | none |
| FX-5 | Tax income uses the day's rate, not the statutory rate | USD 1,000.00, tax rate 129.2025, day rate 130.00: Tax income **129,202.50** | none |
| WH-1 | Foreign withholding awaiting its certificate is invisible on Tax | "Awaiting certificate: USD x" per currency | none |
| WH-3 | Older foreign invoices never settle to zero | Owed to you 0 in USD and KES after full settlement (**decision D-6**) | none |
| SS-2 | An import rewrites SMS balances and fees, and is not one transaction | SMS 10,000 and statement 9,970: both observations kept; a crash leaves no writes | none |
| SS-3 | A second claim on money is skipped silently, not refused | KES 500 already claimed then claimed again: aborts. Editing it to 400 is refused | additive: triggers and index |
| SS-4 | Snapshots are not one transaction | With a write injected between reads, every Home card shows one generation | additive (counter) |
| SS-5 | Legacy calculation paths: Ask model facts, non-business space summaries, priority buckets, forecast and daily amount fees, bill reminders | Income 4,000 plus 13,000 awaiting: Ask money in **17,000**, as Home | none |
| SS-6 | Only ledger jobs are protected from a closed connection | Space switch during an import: done or rolled back; 50 switches give 0 "locked" | none |
| SS-7 | Shared spaces replicate only accounts, categories, transactions and budgets | Merged 500 → 400 under a 500 allocation: one open item (**decision D-5**) | none |
| DS-2 | A kill between the restore renames can leave an empty database | Kill at each step: old or new data, never empty | none |
| DS-3 | Restore tests skip versions 87–102 | Every version from 1 to latest−1 restores and migrates | none |
| DS-4 | Connections to spaces other than the open one are not serialised | Two catch-ups on one closed space plus a restore: no SQLITE_BUSY, no lost rows | none |
| DS-5 | The delete trail is purged after 30 days and has no actor | After 31 days and `forgetOld`, the trail keeps reason, amount and actor | additive: `actor` |
| SEC-1 | The dependency scan never runs in CI | CI log shows osv-scanner ran; a seeded vulnerable version fails | none |
| T-1 | `test_audit` is outside CI | Valid repros move into `test/` and run in mandatory CI (§5) | none |

## 3. P2

| ID | Defect | Fix |
|---|---|---|
| SB-14 | A bill is linked to a debt by amount alone (`debt_cascade.dart:126`) | Suggest only |
| SB-15 | Partly known On hand passes as known | Status: known, estimated or incomplete |
| SB-16 | A one-off ticked paid counts nowhere | Post an outside payment, as marked bills do |
| NW-5 | An overpaid debt drops out | Open item for the overpayment |
| FZ-4 | Fuliza time windows decide when no code links messages | Printed total or code decides; otherwise a question |
| FZ-5 | A statement repair writes a payment nobody recorded (`fuliza_split_repair.dart:178`) | Evidence item, not a transaction |
| FZ-6 | Principal before charges is an assumption | Label the split estimated |
| FX-6 | Older invoice reference rate from doubles; a duplicate rate column | Read the snapshot only |
| FX-7 | An inverse-typed rate is rounded to 6 decimals | Keep the typed ratio |
| SS-8 | Nothing in the database stops a source being posted twice | Trigger: one unreversed entry per source |
| SS-9 | Dual-written records not retired | Staged stops, each with a no-reader test |
| DS-6 | Restoring the pre-update copy skips `-journal`/`-wal` | Copy the side files |
| DS-7 | Restore stages in the cache and does not check free space | Stage in app support; refuse early when short |
| SEC-2 | Backup secrets and the fingerprint key copy are unwrapped | Keystore key that requires authentication |
| SEC-3 | About 25 `debugPrint('…$error')` calls run in release | Release logger that prints only the type, plus a check rule |
| SEC-4 | Plaintext exports linger in the cache | Delete after sharing; sweep at start |
| SEC-5 | Certificate pinning depends on CI variables | Release gate fails when they are empty |

## 4. Decisions

Answered by the owner on 26 December 2026:

- **D-1:** the 3-month Fuliza rule is for display only. Owed always counts, and after 90 days without evidence a question asks "still owed?".
- **D-2:** Cash in hand never counted is left out of Safe to spend until it is counted. It is shown as unverified.
- **D-3:** Fuliza owed always comes off Safe to spend. Track Fuliza only hides rows.
- **D-4:** all the schema changes in this document are approved, including the `reconciliation_items` rebuild.
- **D15:** money in that nobody filed waits for review in business spaces too.

Answered by the owner on 27 December 2026 ("Go ahead"), as recommended:

- **D-5:** shared spaces, phase 1: merged changes that break an invariant raise open items. Replicating claims and allocations comes later.
- **D-6:** older foreign invoices settle through the consulting engine.
- **D-7:** T3-L3 and T3-W3 expect doc 21's behaviour: 0 payments and still owed; nothing relieved without a named debt.
- **D-8:** Fuliza price-list readings stay estimated until confirmed.
- **D-9:** property tests: fix the app where it is wrong; where a test asks the app to invent facts, it expects an open item instead. Both then run in CI.

The questions as asked:

| # | Question | Recommendation |
|---|---|---|
| D-1 | FZ-1 conflicts with the 3-month Fuliza rule kept on 23 Dec | Keep the rule for **display only**. Owed always counts; after 90 days without evidence ask "still owed?" |
| D-2 | SB-5: Cash in hand never counted | Leave uncounted cash out of Safe to spend until counted, and say so |
| D-3 | D12: with Track Fuliza off, Safe to spend ignores Fuliza owed | Always take Fuliza owed off. Track Fuliza only hides the rows |
| D-4 | Schema changes: FX-1, FX-3, NW-1, NW-2/3, SB-9, DS-5, SS-3, SS-4 | Approve the additive ones. NW-1 rebuilds `reconciliation_items` transactionally, with a migration test from every version |
| D-5 | SS-7: what shared spaces replicate | Phase 1: merged changes that break an invariant raise open items. Replicating claims and allocations comes later |
| D-6 | WH-3: older foreign invoices | Route them through the consulting engine's settlement |
| D-7 | `test_audit` T3-L3 and T3-W3 still expect the old behaviour | Set them to the behaviours chosen in doc 21 (0 payments, still owed; nothing relieved without a named debt) |
| D-8 | Fuliza price-list readings (doc 21 §4a) | Still unconfirmed. Until confirmed, charges from them are marked estimated |
| D-9 | Property tests P4/P5 (Fuliza) and P3b/P4 (journal) | Fix where the app is wrong; where a test asks the app to invent facts, change it to expect an open item. Then both go into CI |

## 5. Tests

`test_audit/` on `64aa05a`:

| Test | Result | Plan |
|---|---|---|
| C7a, C7b | fail | FX-1; then move to `test/` |
| D15 | fail | Decided; move to `test/` |
| T3-L3, T3-W3 | fail | D-7; done in Phase 1 batch G (doc 23 §7) |
| Fuliza P4, P5 | fail | D-9; done in Phase 1 batch G (doc 23 §7) |
| Journal P3b, P4 | fail | D-9; done in Phase 1 batch G (doc 23 §7) |
| 9 others | pass | Move to `test/` now |

Rules for this release:
- Every invariant test checks a value worked out by hand, not two screens agreeing.
- Cross-feature tests add multiple currencies, accounts, spaces, periods and missing history.
- Lifecycle tests cover reversals, refunds, loans, transfers, fees, credit payments and late messages.
- Physical-device integration tests run on the `integration_test/` suite before release.

## 6. Resolved (re-checked in code)

- DB-19 and DB-20 for marked bills and business sales.
- C4, money on its way.
- Unknown bank in Until next money and usual spending.
- Fuliza charges from evidence only (D1/D2/D7/D8).
- Repayment pairing by code (D3/D5).
- Exact later draws (D4).
- Wallet money never clears Fuliza (D9).
- Fuliza views agree (D6).
- Loans open in the journal (D14).
- Lender-proven interest (D15 interest).
- DB-9 through DB-17.
- DB-26 and DB-27 with nothing named.
- DB-10, DB-36, DB-37, DB-38 for new writes.
- Consulting-engine foreign settlement and withholding.
- DB-31, DB-32.
- Backup encryption, SQLCipher fail-closed, `allowBackup=false`, FLAG_SECURE, crash-report scrubbing, transactional migrations and the pre-update copy.

## 7. Order of work

One branch from `dev`: `fix/stability-release`. Each batch ends green: analyze, tests, `tool/check`, accessibility.

1. **Batch 1, P0 without schema:** SB-1 monthly, SB-2, SB-3, SB-4, SB-6, WH-2, SS-1, DS-1, D15. Plus SB-5 and FZ-1 once D-1 and D-2 are answered.
2. **Batch 2, P0 with schema** (after D-4): FX-1, NW-1.
3. **Batch 3, P1 safety:** DS-2, DS-3, DS-4, SS-6, SS-2, SEC-1, T-1.
4. **Batch 4, P1 consistency:** SS-5, NW-4, FZ-2, FZ-3, LN-1, SB-7 to SB-13, FX-2 to FX-5, WH-1, WH-3.
5. **Batch 5, P1 schema** (after D-4): SB-9, NW-2/3, FX-3, DS-5, SS-3, SS-4.
6. **Batch 6:** P2.
7. **UI** (mockups first, in chat):
   - Verified, estimated and unreconciled markers.
   - Finding reconciliation questions.
   - Budget creation entry points.
   - Billing models for service businesses (hourly, fixed fee, retainer, milestone).
   - Classic stays the default (already true: `look_settings.dart:42`).

Evidence for each resolved finding goes into this document: the commit, the test, and the old and new figures.

## 8. Evidence: batch 1

Every expected value was worked out by hand. "Before" is what the base gave.

| Finding | Commit | Test | Before | After | Open |
|---|---|---|---|---|---|
| D15 | 50bfb2d | `ledger_role_test`, `income_reclassification_test`, `d_loans_audit_test` | Unfiled bank credit in a business space: income | Waits for review (Not yet sorted) | none |
| SB-1 | 6d2705e | `test/domain/budget/safe_to_spend_bills_test.dart`, `test/features/home/safe_to_spend_bills_test.dart` | 14 Dec, On hand 20,000, Rent 18,000 due, budget left 18,000: 1,000 a day | 111.11 a day; overdue rent still set aside, paid rent not | none |
| SB-2 | 6d2705e | `test/features/home/safe_to_spend_bills_test.dart` | Unanchored bank: monthly figure from the budget alone | No figure | none |
| SB-3 | 6d2705e | `safe_to_spend_bills_test`, `safe_calculation_test` | Caption divided the budget only | Caption and figure held to On hand less bills, with a "Capped at" line | none |
| SB-4 | 44a5939 | `test/features/home/home_safe_today_test.dart` | Notification and Ask read the monthly figure | No budget, 10,000, 500 spent: Home, notification and Ask all left 0, over 200 | none |
| SB-6 | 2af8ef5 | `test/domain/plan/guessed_bill_payment_test.dart` | Rent 32,000 paid by a guessed 32,000 send | Rent stays 32,000 unpaid and reserved | none: question built (below) |
| D-3 | 32f9a7e | `fuliza_tracking_test`, `fuliza_visibility_lineage_test` | Track Fuliza off: On hand 150 (owed ignored) | -1,150 either way; the switch hides rows only | none |
| FZ-1 | d71df3b | `test/features/balances/fuliza_owed_still_counts_test.dart` | 2,020 owed since 1 Aug, 3 Nov: owed 0 | Owed 2,020; On hand and net worth 6,980 | none: all three answers built (below) |
| SB-5 | 56bdbfb | `test/features/balances/uncounted_cash_test.dart` | 3 × 5,000 withdrawn, nothing counted: spendable 17,000 | Spendable 2,000; On hand 17,000 with "KES 15,000 cash not counted"; counted 12,000: spendable 14,000 | none |
| WH-2 | f15a6f0 | `test/features/invoices/withholding_no_rate_test.dart` | USD 50.00 withheld, no rate: nothing kept | One withheld row of USD 50.00, posted in USD; KES credit 0 | KES amount entry: with D-6 |
| DS-1 | 7092796 | `local_database_backup_test` (`restoreDatabaseFile`) | Swap first, upgrade on next open; old file deleted | Upgrade first: an injected failure leaves the live file byte-identical; the old file is kept as `.before-restore` | none |
| SS-1 | 70aa149 | `test/features/statements/typed_opening_kept_test.dart` | Typed 50,000 replaced, nothing kept | Opening 30,000 on 1 Nov, `typed` observation 50,000, one open item of 2,000, no correction | none: listed and answerable (below) |

### Questions (mockups approved 27 Dec 2026)

Each question changes no figure until it is answered, and no answer invents a transaction.

| Finding | Commit | Test | Where | Answers |
|---|---|---|---|---|
| SB-6 | ed25be2 | `test/features/plan/guess_paid_question_test.dart` | "Same payment?" on the Plan bill; Things to sort | Yes confirms the category, which pays the bill; No opens the category picker; Not now |
| FZ-1 | e0cc6ca | `test/features/balances/fuliza_still_owed_test.dart` | Things to sort, after three months with no Fuliza message (one printing what is owed counts) | "Yes, still owed" quiets it for 90 days or until owed changes; "I paid it" opens Activity from the last message |
| SS-1 | 5402a2c | `typed_opening_kept_test` (third test) | "KES 2,000 to explain" on the account in Balances; Things to sort | "The statement is right" resolves the item as the person's correction, nothing posted; "Find what's missing" opens the account's Activity; "Leave it open" |
| All | af0fb72 | `test/features/balances/open_question_cards_test.dart`, `hot_paths_benchmark_test` | Things to sort cards; Home cost within noise | — |

FZ-1's "I owe a different amount" (schema change approved 27 Dec 2026) is in version 104. `reconciliation_items` gains a `fuliza` subject and a `stated_minor` column, rebuilt in one transaction with every row kept (`test/data/fuliza_items_schema_test.dart`: rows identical, index kept, idempotent, a failed run leaves version 103 untouched). Saying 0 is owed where the records count 2,020 keeps an open item of 2,020 and what the person said. Owed, On hand and the transactions do not change. The item shows as "Fuliza: KES 2,020 to explain"; "The records are right" closes it as the person's correction, and the question stays quiet as for "Yes, still owed". Saying the records' own amount is "Yes, still owed" and adds no item (`fuliza_still_owed_test`, `open_question_cards_test`).
